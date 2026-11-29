import sqlite from 'node:sqlite';

import { InternalServerError } from '@tcg/http/exceptions';
import {
  SCRYDEX_CATALOG_COLLECTION_MAP,
  ScrydexExpansionRecordSchema,
  type ScrydexClient,
  type ScrydexCatalogCollection,
  type ScrydexRawCard,
} from '@tcg/scrydex';
import { desc, eq } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-sqlite';
import { z } from 'zod';

import { catalogPages } from './catalog-pages.ts';
import { catalogSetExpansion, catalogSetPrinting } from './set-catalog-refresh.ts';
import { catalogExpansions, catalogPrintings } from '../src/card-pricing/catalog-metadata.ts';
import type { CatalogPrinting } from '../src/card-pricing/catalog.ts';
import { buildScrydexIdBatches } from '../src/card-pricing/scrydex/query.ts';
import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame } from '../src/card-pricing/types.ts';
import { SQLiteCardCatalog, catalogPrintingTable } from '../src/persistence/sqlite/card-catalog.ts';
import type { SetExpansion, SetPrinting } from '../src/sets/catalog.ts';

const ScopedIdSchema = z
  .string()
  .max(200)
  .regex(/^[A-Za-z0-9][A-Za-z0-9_-]*$/);

const ExistingSetSchema = z.object({
  setKey: z.string(),
  setName: z.string().nullable(),
  setIds: z.string(),
  setTokens: z.string(),
});

const ListSchema = z.array(z.string());

const ProviderIdSchema = z.string();

interface CatalogRefreshOptions {
  parent: string;
  game: CardGame;
  cards: readonly string[];
  expansions: readonly string[];
  budget: number;
  local: readonly CatalogPrinting[];
  client: ScrydexClient;
}

export async function fetchCatalogDelta({
  parent,
  game,
  cards,
  expansions,
  budget,
  local,
  client,
}: CatalogRefreshOptions) {
  using catalog = new SQLiteCardCatalog(parent);
  using db = new sqlite.DatabaseSync(parent, { readOnly: true });
  const requestedExpansions = new Set(expansions.map(id => ScopedIdSchema.parse(id)));
  const pages = catalogPages(budget);

  const fetchScope = (collection: ScrydexCatalogCollection, query: string) => {
    return pages.fetchScope(page => client.listCatalog(game, collection, query, page));
  };

  const rows: CatalogPrinting[] = [];
  const known = new Map<string, Pick<CatalogPrinting, 'setKey' | 'setName' | 'setIds' | 'setTokens'>>();

  const { game: printingGame, setKey, setName, setIds, setTokens, primarySet } = catalogPrintingTable;

  const sets = drizzle({ client: db })
    .selectDistinct({ setKey, setName, setIds, setTokens })
    .from(catalogPrintingTable)
    .where(eq(printingGame, game))
    .orderBy(desc(primarySet), setKey)
    .all();

  for (const raw of sets) {
    const row = ExistingSetSchema.parse(raw);

    const set = {
      ...row,
      setIds: ListSchema.parse(JSON.parse(row.setIds)),
      setTokens: row.setTokens.split(' ').filter(Boolean),
    };

    for (const id of [set.setKey, ...set.setIds]) {
      if (!known.has(id)) {
        known.set(id, set);
      }
    }
  }

  for (const row of local) {
    if (row.game === game) {
      for (const id of [row.setKey, ...row.setIds]) {
        known.set(id, row);
      }
    }
  }

  const addRows = (record: ScrydexRawCard, expansions: ReturnType<typeof catalogExpansions>) => {
    const normalized = catalogPrintings(game, PRICING_SOURCES.SCRYDEX_REAL, record, expansions);

    return normalized.map(row => {
      const set = known.get(row.setKey);

      return set == null
        ? row
        : { ...row, setKey: set.setKey, setName: set.setName, setIds: set.setIds, setTokens: set.setTokens };
    });
  };

  const requestedCards = new Set(cards)
    .values()
    .map(id => ScopedIdSchema.parse(id))
    .filter(id => !local.some(row => row.game === game && row.providerId === id))
    .toArray();

  const batches = buildScrydexIdBatches(requestedCards);

  if (batches == null) {
    throw new InternalServerError(undefined, { diagnosticMessage: 'Scoped card ID exceeds provider query limit' });
  }

  for (const { ids, query } of batches) {
    const records = await fetchScope(SCRYDEX_CATALOG_COLLECTION_MAP.CARDS, query);

    if (records.length !== ids.size || records.some(record => !ids.has(ProviderIdSchema.parse(record.id)))) {
      throw new InternalServerError(undefined, {
        diagnosticMessage: 'Scoped card response does not match the requested IDs',
      });
    }

    for (const record of records) {
      const matches = addRows(record, new Map());

      if (matches.length === 0) {
        throw new InternalServerError(undefined, { diagnosticMessage: 'Scoped card had no usable printing' });
      }

      rows.push(...matches);
    }
  }

  const savedSets = new Map(catalog.setInventory(game)?.expansions.map(set => [set.id, set.providerRecord]));
  const expansionRows: SetExpansion[] = [];
  const checklistRows: SetPrinting[] = [];

  for (const id of requestedExpansions) {
    const key = id.toLowerCase();
    const filter = game === CARD_GAME_MAP.ONE_PIECE ? `printings:${id}` : `!expansion.id:${id}`;

    const records = await pages.fetchScope(page => {
      return client.listSetCatalog(game, SCRYDEX_CATALOG_COLLECTION_MAP.CARDS, page, filter);
    });

    const saved = savedSets.get(key);

    const expansionRecords =
      saved != null
        ? [saved]
        : await pages.fetchScope(page => {
            return client.listSetCatalog(game, SCRYDEX_CATALOG_COLLECTION_MAP.EXPANSIONS, page, `!id:${id}`);
          });

    const metadata = ScrydexExpansionRecordSchema.parse(expansionRecords[0]);

    if (expansionRecords.length !== 1 || ProviderIdSchema.parse(metadata.id).toLowerCase() !== key) {
      throw new InternalServerError(undefined, {
        diagnosticMessage: 'Scoped expansion metadata does not match the requested ID',
      });
    }

    const setIndex = catalogExpansions([metadata]);

    const before = checklistRows.length;

    for (const record of records) {
      for (const row of catalogPrintings(game, PRICING_SOURCES.SCRYDEX_REAL, record, setIndex)) {
        if (row.setKey === key) {
          rows.push(row);
          checklistRows.push(catalogSetPrinting(record, row));
        }
      }
    }

    if (checklistRows.length === before) {
      throw new InternalServerError(undefined, { diagnosticMessage: 'Scoped expansion had no usable printings' });
    }

    expansionRows.push(catalogSetExpansion(game, metadata));
  }

  return {
    rows,
    requests: pages.requests,
    scopedInventory: expansionRows.length > 0 ? { expansions: expansionRows, printings: checklistRows } : undefined,
  };
}
