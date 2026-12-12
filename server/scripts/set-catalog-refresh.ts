import { InternalServerError } from '@tcg/http/exceptions';
import {
  SCRYDEX_CATALOG_COLLECTION_MAP,
  SCRYDEX_FIRST_PAGE,
  ScrydexExpansionRecordSchema,
  type ScrydexClient,
  type ScrydexExpansionRecord,
  type ScrydexRawCard,
} from '@tcg/scrydex';
import { z } from 'zod';

import { setCatalogRequest, type CatalogArchive } from './catalog-archive.ts';
import { catalogPages } from './catalog-pages.ts';
import type { CatalogPrinting } from '../src/card-pricing/catalog.ts';
import { catalogExpansions, catalogPrintings } from '../src/card-pricing/scrydex/catalog-metadata.ts';
import { frontCardImage } from '../src/card-pricing/scrydex/images.ts';
import { findScrydexVariant } from '../src/card-pricing/scrydex/normalize.ts';
import { splitScrydexPricingId } from '../src/card-pricing/scrydex/printing-id.ts';
import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame } from '../src/card-pricing/types.ts';
import { readEnglishSearchAlias } from '../src/card-pricing/utils/english-search-alias.ts';
import { IllustratorNameSchema } from '../src/card-pricing/utils/illustrator.ts';
import {
  SetExpansionSchema,
  SetPrintingSchema,
  SetProviderIdSchema,
  type SetExpansion,
  type SetPrinting,
} from '../src/sets/catalog.ts';

const TextSchema = z.string().trim().nonempty();

export type SetProviderRecords = ReadonlyMap<CardGame, ReadonlyMap<string, ScrydexExpansionRecord>>;

async function fetchExpansionRecords(
  client: ScrydexClient,
  pages: ReturnType<typeof catalogPages>,
  game: CardGame,
  archive: CatalogArchive | undefined,
) {
  const { request, checkpoint } = setCatalogRequest(
    client,
    game,
    SCRYDEX_CATALOG_COLLECTION_MAP.EXPANSIONS,
    undefined,
    archive,
  );

  const records = await pages.fetchScope(request, checkpoint);

  const byId = new Map<string, ScrydexExpansionRecord>();

  for (const record of records) {
    const id = SetProviderIdSchema.parse(record.id);

    if (byId.has(id)) {
      throw new InternalServerError(undefined, { diagnosticMessage: `Duplicate normalized set ID ${game}/${id}` });
    }

    byId.set(id, ScrydexExpansionRecordSchema.parse(record));
  }

  return byId;
}

export async function seedCatalogExpansions(
  archive: CatalogArchive,
  setsForGame: (game: CardGame) => readonly SetExpansion[],
) {
  for (const game of Object.values(CARD_GAME_MAP)) {
    const scope = archive.scope(game, SCRYDEX_CATALOG_COLLECTION_MAP.EXPANSIONS);

    if ((await scope.read(SCRYDEX_FIRST_PAGE)) != null) {
      continue;
    }

    const sets = setsForGame(game);

    if (sets.length === 0 || sets.some(set => set.providerRecord == null)) {
      throw new InternalServerError(undefined, {
        diagnosticMessage: `Parent catalog is missing full expansion records for ${game}`,
      });
    }

    const cards = sets.map(set => ScrydexExpansionRecordSchema.parse(set.providerRecord));

    await scope.save(SCRYDEX_FIRST_PAGE, {
      cards,
      catalogTotal: cards.length,
      providerResultCount: cards.length,
      hasMore: false,
      rejectedCount: 0,
    });
  }
}

export async function fetchSetProviderRecords(client: ScrydexClient, budget: number, archive?: CatalogArchive) {
  const pages = catalogPages(budget);
  const providerRecords = new Map<CardGame, ReadonlyMap<string, ScrydexExpansionRecord>>();

  for (const game of Object.values(CARD_GAME_MAP)) {
    providerRecords.set(game, await fetchExpansionRecords(client, pages, game, archive));
  }

  return { providerRecords, requests: pages.requests };
}

function frontImage(images: ScrydexRawCard['images']) {
  const front = frontCardImage(images);

  return front?.small ?? front?.medium ?? front?.large;
}

export function catalogSetExpansion(game: CardGame, raw: ScrydexExpansionRecord): SetExpansion {
  const alias = readEnglishSearchAlias({ game, pricingSource: PRICING_SOURCES.SCRYDEX_REAL, raw });

  return SetExpansionSchema.parse({
    game,
    id: SetProviderIdSchema.parse(raw.id),
    name: raw.name,
    aliases: alias != null ? [alias] : [],
    code: raw.code,
    language: TextSchema.safeParse(raw.language_code).data?.toLowerCase(),
    releaseDate: TextSchema.safeParse(raw.release_date).data?.replaceAll('/', '-'),
    logo: raw.logo,
    symbol: raw.symbol,
    providerRecord: raw,
  });
}

export function catalogSetPrinting(raw: ScrydexRawCard, row: CatalogPrinting): SetPrinting {
  const { game, pricingId, rarity, setKey, collectorNumber, printedNumber } = row;
  const { variantName } = splitScrydexPricingId(pricingId);

  const variant = variantName != null ? findScrydexVariant(raw, variantName) : undefined;

  return SetPrintingSchema.parse({
    game,
    setId: setKey,
    pricingId,
    rarity,
    illustrator: game === CARD_GAME_MAP.POKEMON ? IllustratorNameSchema.safeParse(raw.artist).data : undefined,
    number: game === CARD_GAME_MAP.ONE_PIECE ? printedNumber.toUpperCase() : collectorNumber,
    name: raw.name,
    printedNumber,
    image: frontImage(variant?.images) ?? frontImage(raw.images),
  });
}

export async function fetchSetInventory(client: ScrydexClient, budget: number, archive?: CatalogArchive) {
  const pages = catalogPages(budget);
  const expansions: SetExpansion[] = [];
  const printings: SetPrinting[] = [];
  const searchPrintings: CatalogPrinting[] = [];
  const coverage: { game: CardGame; cards: number; printings: number; rarity: number; illustrator: number }[] = [];
  let numberless = 0;

  for (const game of Object.values(CARD_GAME_MAP)) {
    const scope = { game, cards: 0, printings: 0, rarity: 0, illustrator: 0 };
    const rawExpansions = await fetchExpansionRecords(client, pages, game, archive);
    const expansionIndex = catalogExpansions([...rawExpansions.values()]);

    for (const raw of rawExpansions.values()) {
      expansions.push(catalogSetExpansion(game, raw));
    }

    const { request, checkpoint } = setCatalogRequest(
      client,
      game,
      SCRYDEX_CATALOG_COLLECTION_MAP.CARDS,
      undefined,
      archive,
    );

    await pages.forEachPage(
      request,
      rawCards => {
        scope.cards += rawCards.length;

        for (const raw of rawCards) {
          if (!TextSchema.safeParse(raw.number).success && !TextSchema.safeParse(raw.printed_number).success) {
            numberless += 1;
            continue;
          }

          const rows = catalogPrintings(game, PRICING_SOURCES.SCRYDEX_REAL, raw, expansionIndex);

          if (rows.length === 0) {
            throw new InternalServerError(undefined, {
              diagnosticMessage: `Catalog card ${game}/${TextSchema.parse(raw.id)} had no usable printing`,
            });
          }

          searchPrintings.push(...rows);

          for (const row of rows) {
            scope.printings += 1;
            scope.rarity += Number(row.rarity != null);
            scope.illustrator += Number((row.illustratorTokens?.length ?? 0) > 0);

            // Some provider cards have no expansion and cannot fill a set checklist slot.
            if (row.setKey === '') {
              continue;
            }

            printings.push(catalogSetPrinting(raw, row));
          }
        }
      },
      checkpoint,
    );
    coverage.push(scope);
  }

  return { inventory: { expansions, printings }, searchPrintings, requests: pages.requests, numberless, coverage };
}
