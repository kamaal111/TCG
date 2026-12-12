import sqlite from 'node:sqlite';
import util from 'node:util';

import { InternalServerError } from '@tcg/http/exceptions';
import {
  SCRYDEX_CATALOG_COLLECTION_MAP,
  ScrydexExpansionRecordSchema,
  type ScrydexClient,
  type ScrydexCatalogCollection,
  type ScrydexExpansionRecord,
  type ScrydexRawCard,
} from '@tcg/scrydex';
import { desc, eq } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-sqlite';
import { z } from 'zod';

import { setCatalogRequest, type CatalogArchive } from './catalog-archive.ts';
import { catalogPages } from './catalog-pages.ts';
import { catalogSetExpansion, catalogSetPrinting, fetchSetProviderRecords } from './set-catalog-refresh.ts';
import type { CatalogPrinting } from '../src/card-pricing/catalog.ts';
import { catalogExpansions, catalogPrintings } from '../src/card-pricing/scrydex/catalog-metadata.ts';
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
  archive?: CatalogArchive;
  knownExpansions?: ReadonlyMap<string, ScrydexExpansionRecord>;
}

export async function fetchCatalogDelta({
  parent,
  game,
  cards,
  expansions,
  budget,
  local,
  client,
  archive,
  knownExpansions,
}: CatalogRefreshOptions) {
  using catalog = new SQLiteCardCatalog(parent);
  using db = new sqlite.DatabaseSync(parent, { readOnly: true });
  const requestedExpansions = new Set(expansions.map(id => ScopedIdSchema.parse(id)));
  const pages = catalogPages(budget);

  const fetchScope = (collection: ScrydexCatalogCollection, query: string) => {
    if (archive == null) {
      return pages.fetchScope(page => client.listCatalog(game, collection, query, page));
    }

    return fetchSetScope(collection, query);
  };

  function fetchSetScope(collection: ScrydexCatalogCollection, query: string) {
    const { request, checkpoint } = setCatalogRequest(client, game, collection, query, archive);

    return pages.fetchScope(request, checkpoint);
  }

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

  const savedSets = knownExpansions ?? new Map(catalog.setExpansions(game).map(set => [set.id, set.providerRecord]));
  const expansionRows: SetExpansion[] = [];
  const checklistRows: SetPrinting[] = [];

  for (const id of requestedExpansions) {
    const key = id.toLowerCase();
    const filter = game === CARD_GAME_MAP.ONE_PIECE ? `printings:${id}` : `!expansion.id:${id}`;

    const records = await fetchSetScope(SCRYDEX_CATALOG_COLLECTION_MAP.CARDS, filter);
    const saved = savedSets.get(key);

    const expansionRecords =
      saved != null ? [saved] : await fetchSetScope(SCRYDEX_CATALOG_COLLECTION_MAP.EXPANSIONS, `!id:${id}`);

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
      throw new InternalServerError(undefined, {
        diagnosticMessage: `Catalog expansion ${game}/${id} had no usable printings`,
      });
    }

    expansionRows.push(catalogSetExpansion(game, metadata));
  }

  return {
    rows,
    requests: pages.requests,
    scopedInventory: expansionRows.length > 0 ? { expansions: expansionRows, printings: checklistRows } : undefined,
  };
}

const ExpansionCountSchema = z.int().nonnegative().nullish().catch(undefined);

const ExpansionCountsSchema = z
  .object({
    total: ExpansionCountSchema,
    printed_total: ExpansionCountSchema,
    total_unique_variants: ExpansionCountSchema,
  })
  .transform(record => ({
    total: record.total ?? null,
    printed: record.printed_total ?? null,
    variants: record.total_unique_variants ?? null,
  }));

export async function fetchChangedCatalogSets(
  parent: string,
  client: ScrydexClient,
  budget: number,
  archive: CatalogArchive,
) {
  const discovered = await fetchSetProviderRecords(client, budget, archive);
  using catalog = new SQLiteCardCatalog(parent);
  const rows: CatalogPrinting[] = [];
  const expansions: SetExpansion[] = [];
  const printings: SetPrinting[] = [];
  let requests = discovered.requests;

  for (const [game, providerRecords] of discovered.providerRecords) {
    const saved = new Map(catalog.setExpansions(game).map(set => [set.id, set.providerRecord]));
    const changedIds: string[] = [];

    for (const [id, current] of providerRecords) {
      if (current.is_online_only === true) {
        continue;
      }

      const previous = saved.get(id);
      const currentCounts = ExpansionCountsSchema.parse(current);

      if (previous == null && currentCounts.total === 0) {
        continue;
      }

      if (previous == null || !util.isDeepStrictEqual(ExpansionCountsSchema.parse(previous), currentCounts)) {
        changedIds.push(ProviderIdSchema.parse(current.id));
      }
    }

    if (changedIds.length > 0) {
      const result = await fetchCatalogDelta({
        parent,
        game,
        cards: [],
        expansions: changedIds,
        budget,
        local: [],
        client,
        archive,
        knownExpansions: providerRecords,
      });

      requests += result.requests;
      rows.push(...result.rows);
      expansions.push(...(result.scopedInventory?.expansions ?? []));
      printings.push(...(result.scopedInventory?.printings ?? []));
    }
  }

  return { rows, inventory: { expansions, printings }, requests };
}
