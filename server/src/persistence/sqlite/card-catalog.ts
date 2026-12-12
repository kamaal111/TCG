import url from 'node:url';

import { normalizeCollectorNumber } from '@tcg/card-search/identifiers';
import { InternalServerError } from '@tcg/http/exceptions';
import {
  caseWhen,
  concatWithSpace,
  containsSpaceDelimitedTerm,
  expression,
  ftsMatch,
  integer as sqlInteger,
  jsonEachHasAny,
  rowNumber,
  scalarSubquery,
  sumExpressions,
} from 'drizzle-extensions/sqlite';
import { and, desc, eq, exists, getColumns, getTableName, inArray, max, or, type SQL } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-sqlite';
import { integer, sqliteTable, text } from 'drizzle-orm/sqlite-core';
import { z } from 'zod';

import { CATALOG_IDENTIFIER_FIELD_MAP, type CatalogIdentifier } from '../../card-pricing/catalog-query.ts';
import {
  CatalogPrintingSchema,
  CatalogSearchIdentifierSchema,
  type CardCatalog,
  type CatalogSearch,
  type CatalogSearchIdentifier,
} from '../../card-pricing/catalog.ts';
import type { CardLanguage } from '../../card-pricing/languages.ts';
import { SCRYDEX_LEGACY_CATALOG } from '../../card-pricing/scrydex/catalog-compatibility.ts';
import { CARD_GAME_MAP, PRICING_SEARCH_MODE_MAP, type CardGame } from '../../card-pricing/types.ts';
import { CATALOG_PAGE_SIZE } from '../../card-pricing/utils/pagination.ts';
import { normalizeCardNumber } from '../../card-pricing/utils/query.ts';
import { VARIANT_GROUP_FIELD } from '../../card-pricing/utils/variant-identity.ts';
import { rarityChoices } from '../../schemas/rarity-filter.ts';
import {
  compareSets,
  SetExpansionSchema,
  SetPrintingSchema,
  type CatalogSetPrinting,
  type SetInventory,
} from '../../sets/catalog.ts';

export const CARD_CATALOG_PATH = url.fileURLToPath(new URL('../../../catalog.sqlite', import.meta.url));

export const CARD_CATALOG_SCHEMA_VERSION = { LEGACY: 1, CHECKLIST: 2, CURRENT: 3 } as const;

const PAGE_LOOKAHEAD = 1;
const MIN_PREFIX_LENGTH = 2;
const IDENTIFIER_BATCH_SIZE = 500;

export const catalogPrintingTable = sqliteTable('printing', {
  id: integer().primaryKey(),
  game: text().notNull(),
  pricingId: text('pricing_id').notNull(),
  providerId: text('provider_id').notNull(),
  language: text().notNull(),
  names: text().notNull(),
  nameTokens: text('name_tokens').notNull(),
  setTokens: text('set_tokens').notNull(),
  setIds: text('set_ids').notNull(),
  setKey: text('set_key').notNull(),
  setName: text('set_name'),
  primarySet: integer('primary_set').notNull(),
  collectorNumber: text('collector_number').notNull(),
  printedNumber: text('printed_number').notNull(),
});

const printingRarityTable = sqliteTable('printing_rarity', {
  game: text().notNull(),
  pricingId: text('pricing_id').notNull(),
  rarity: text().notNull(),
});

const printingIllustratorTable = sqliteTable('printing_illustrator', {
  game: text().notNull(),
  pricingId: text('pricing_id').notNull(),
  illustrator: text().notNull(),
});

const printingAliasTable = sqliteTable('printing_alias', {
  game: text('game').notNull(),
  source: text('source').notNull(),
  sourceId: text('source_id').notNull(),
  pricingId: text('pricing_id').notNull(),
});

const setPrintingVariantTable = sqliteTable('set_printing_variant', {
  game: text('game').notNull(),
  pricingId: text('pricing_id').notNull(),
  variantName: text('variant_name').notNull(),
});

const catalogProviderTable = sqliteTable('catalog_provider', { source: text('source').notNull() });

const catalogVersionTable = sqliteTable('catalog_version', { id: text().primaryKey() });
const catalogFtsTable = sqliteTable('catalog_fts', { rowId: integer('rowid').notNull() });
const illustratorFtsTable = sqliteTable('catalog_illustrator_fts', { rowId: integer('rowid').notNull() });
const catalogSchemaVersionTable = sqliteTable('pragma_user_version', { version: integer('user_version').notNull() });
const catalogQuickCheckTable = sqliteTable('pragma_quick_check', { result: text('quick_check').notNull() });
const sqliteSchemaTable = sqliteTable('sqlite_schema', { type: text().notNull(), name: text().notNull() });

const setExpansionTable = sqliteTable('expansion', {
  game: text().notNull(),
  id: text().notNull(),
  name: text().notNull(),
  aliases: text().notNull(),
  code: text(),
  language: text(),
  releaseDate: text('release_date'),
  logo: text(),
  symbol: text(),
  providerRecord: text('provider_record'),
});

const setPrintingTable = sqliteTable('set_printing', {
  game: text().notNull(),
  setId: text('set_id').notNull(),
  pricingId: text('pricing_id').notNull(),
  number: text().notNull(),
  name: text().notNull(),
  printedNumber: text('printed_number').notNull(),
  image: text(),
});

const IDENTIFIER_COLUMN = {
  [CATALOG_IDENTIFIER_FIELD_MAP.PROVIDER]: catalogPrintingTable.providerId,
  [CATALOG_IDENTIFIER_FIELD_MAP.COLLECTOR]: catalogPrintingTable.collectorNumber,
  [CATALOG_IDENTIFIER_FIELD_MAP.PRINTED]: catalogPrintingTable.printedNumber,
} as const;

const CatalogResultSchema = z.array(
  CatalogPrintingSchema.pick({ pricingId: true, providerId: true }).extend({
    setName: z.string().nullable(),
  }),
);

const PrintingCandidateSchema = CatalogPrintingSchema.pick({
  pricingId: true,
  providerId: true,
  names: true,
  setName: true,
  setIds: true,
});

const CatalogVersionSchema = z.uuid();

const ExpansionAliasesJSONSchema = z.string();
const ProviderRecordJSONSchema = z.string().nullish();

const SetMembershipRowSchema = SetExpansionSchema.pick({ id: true, name: true, releaseDate: true }).extend({
  pricingId: SetPrintingSchema.shape.pricingId,
});

function rarityPrintingIdentity() {
  return and(
    eq(printingRarityTable.game, catalogPrintingTable.game),
    eq(printingRarityTable.pricingId, catalogPrintingTable.pricingId),
  );
}

function allTerms(terms: readonly string[], nameOnly: boolean) {
  const tokens = nameOnly
    ? catalogPrintingTable.nameTokens
    : concatWithSpace(catalogPrintingTable.nameTokens, catalogPrintingTable.setTokens);

  return and(...terms.map(term => containsSpaceDelimitedTerm(tokens, term)));
}

function identifierMatch(identifier: CatalogIdentifier) {
  const sets = identifier.sets.length > 0 ? jsonEachHasAny(catalogPrintingTable.setIds, identifier.sets) : undefined;

  return and(eq(IDENTIFIER_COLUMN[identifier.field], identifier.value), sets);
}

function toFtsQuery(terms: readonly string[]) {
  return terms
    .map((term, index) => {
      const prefix = index === terms.length - 1 && Array.from(term).length >= MIN_PREFIX_LENGTH && !/^\d+$/.test(term);

      return `"${term}"${prefix ? '*' : ''}`;
    })
    .join(' AND ');
}

export class SQLiteCardCatalog implements CardCatalog, Disposable {
  readonly version: string;
  readonly supportsIllustratorSearch: boolean;
  private readonly hasSetSchema: boolean;
  private readonly hasProviderRecords: boolean;
  private readonly hasRarity: boolean;
  private readonly hasPrintingAliases: boolean;
  private readonly hasSetPrintingVariants: boolean;
  private readonly legacyCatalog: typeof SCRYDEX_LEGACY_CATALOG | undefined;
  private readonly hasIllustrator: boolean;
  private readonly raritiesByScope = new Map<string, readonly string[]>();
  private readonly setInventories = new Map<CardGame, SetInventory<CatalogSetPrinting>>();
  private readonly db: ReturnType<typeof drizzle>;

  readonly source: NonNullable<CardCatalog['source']>;

  constructor(path: string, source?: NonNullable<CardCatalog['source']>) {
    this.source = source ?? SCRYDEX_LEGACY_CATALOG.source;
    this.legacyCatalog = this.source === SCRYDEX_LEGACY_CATALOG.source ? SCRYDEX_LEGACY_CATALOG : undefined;
    this.db = drizzle({ connection: { path, readOnly: true } });

    try {
      const schema = this.db.select().from(catalogSchemaVersionTable).get()?.version;
      const version = CatalogVersionSchema.parse(this.db.select().from(catalogVersionTable).get()?.id);
      const games = this.db.selectDistinct({ game: catalogPrintingTable.game }).from(catalogPrintingTable).all();

      if (
        (schema !== CARD_CATALOG_SCHEMA_VERSION.CURRENT &&
          schema !== CARD_CATALOG_SCHEMA_VERSION.CHECKLIST &&
          schema !== CARD_CATALOG_SCHEMA_VERSION.LEGACY) ||
        games.length !== Object.keys(CARD_GAME_MAP).length ||
        this.db.select().from(catalogQuickCheckTable).get()?.result !== 'ok'
      ) {
        throw new InternalServerError(undefined, { diagnosticMessage: 'Invalid SQLite card catalog' });
      }

      this.db.select().from(catalogFtsTable).where(ftsMatch(catalogFtsTable, 'catalog')).limit(1).get();

      const catalogSource = this.hasCatalogTable(getTableName(catalogProviderTable))
        ? this.db.select().from(catalogProviderTable).get()?.source
        : SCRYDEX_LEGACY_CATALOG.source;

      if (catalogSource !== this.source) {
        throw new InternalServerError(undefined, {
          diagnosticMessage: 'Card catalog provider does not match server provider',
        });
      }

      this.version = version;
      this.hasPrintingAliases = this.hasCatalogTable(getTableName(printingAliasTable));
      this.hasSetPrintingVariants = this.hasCatalogTable(getTableName(setPrintingVariantTable));
      this.supportsIllustratorSearch =
        this.hasCatalogTable('catalog_illustrator_complete') && this.hasCatalogTable(getTableName(illustratorFtsTable));
      this.hasSetSchema = schema !== CARD_CATALOG_SCHEMA_VERSION.LEGACY;
      this.hasProviderRecords = schema === CARD_CATALOG_SCHEMA_VERSION.CURRENT;
      this.hasRarity = this.hasCatalogTable(getTableName(printingRarityTable));
      this.hasIllustrator = this.hasCatalogTable(getTableName(printingIllustratorTable));

      if (this.hasSetSchema) {
        const { id, providerRecord } = setExpansionTable;
        const expansion = this.hasProviderRecords ? this.db.select({ id, providerRecord }) : this.db.select({ id });

        expansion.from(setExpansionTable).limit(1).get();
        this.db.select({ setId: setPrintingTable.setId }).from(setPrintingTable).limit(1).get();
      }
    } catch (cause) {
      this.db.$client.close();

      throw new InternalServerError(undefined, { diagnosticMessage: 'Could not verify SQLite card catalog', cause });
    }
  }

  [Symbol.dispose](): void {
    this.db.$client.close();
  }

  resolvePrintingAlias(game: CardGame, source: string, id: string): string | undefined {
    if (!this.hasPrintingAliases) {
      return undefined;
    }

    return this.db
      .select({ id: printingAliasTable.pricingId })
      .from(printingAliasTable)
      .where(
        and(
          eq(printingAliasTable.game, game),
          eq(printingAliasTable.source, source),
          eq(printingAliasTable.sourceId, id),
        ),
      )
      .get()?.id;
  }

  savedPrintingIds(game: CardGame, ids: readonly string[]) {
    const bySource = new Map<string, string[]>([[this.source, [...ids]]]);

    if (this.hasPrintingAliases) {
      for (let offset = 0; offset < ids.length; offset += IDENTIFIER_BATCH_SIZE) {
        const batch = ids.slice(offset, offset + IDENTIFIER_BATCH_SIZE);

        const aliases = this.db
          .select()
          .from(printingAliasTable)
          .where(and(eq(printingAliasTable.game, game), inArray(printingAliasTable.pricingId, batch)))
          .all();

        for (const [source, rows] of Map.groupBy(aliases, alias => alias.source)) {
          bySource.set(source, [...(bySource.get(source) ?? []), ...rows.map(row => row.sourceId)]);
        }
      }
    }

    return bySource;
  }

  private hasCatalogTable(name: string): boolean {
    const table = this.db
      .select({ name: sqliteSchemaTable.name })
      .from(sqliteSchemaTable)
      .where(and(eq(sqliteSchemaTable.type, 'table'), eq(sqliteSchemaTable.name, name)))
      .get();

    return table != null;
  }

  setMemberships(game: CardGame, pricingIds: readonly string[]) {
    if (!this.hasSetSchema) {
      return undefined;
    }

    const rows = this.db
      .select({
        pricingId: setPrintingTable.pricingId,
        id: setExpansionTable.id,
        name: setExpansionTable.name,
        releaseDate: setExpansionTable.releaseDate,
      })
      .from(setPrintingTable)
      .innerJoin(
        setExpansionTable,
        and(eq(setExpansionTable.game, setPrintingTable.game), eq(setExpansionTable.id, setPrintingTable.setId)),
      )
      .where(and(eq(setPrintingTable.game, game), inArray(setPrintingTable.pricingId, pricingIds)))
      .all()
      .map(row => SetMembershipRowSchema.parse(row));

    if (
      rows.length === 0 &&
      this.db
        .select({ id: setExpansionTable.id })
        .from(setExpansionTable)
        .where(eq(setExpansionTable.game, game))
        .limit(1)
        .get() == null
    ) {
      return undefined;
    }

    return new Map(
      Map.groupBy(rows, row => row.pricingId)
        .entries()
        .map(([pricingId, sets]) => [pricingId, sets.sort(compareSets).map(({ id, name }) => ({ id, name }))]),
    );
  }

  setExpansions(game: CardGame) {
    if (!this.hasSetSchema) {
      return [];
    }

    const { providerRecord, ...baseColumns } = getColumns(setExpansionTable);
    const columns: typeof baseColumns & { providerRecord?: typeof providerRecord } = baseColumns;

    if (this.hasProviderRecords) {
      columns.providerRecord = providerRecord;
    }

    return this.db
      .select(columns)
      .from(setExpansionTable)
      .where(eq(setExpansionTable.game, game))
      .all()
      .map(row => {
        const aliases = JSON.parse(ExpansionAliasesJSONSchema.parse(row.aliases));

        const providerRecord = ProviderRecordJSONSchema.parse(row.providerRecord);

        return SetExpansionSchema.parse({
          ...row,
          aliases,
          providerRecord: providerRecord != null ? JSON.parse(providerRecord) : undefined,
        });
      });
  }

  setInventory(game: CardGame): SetInventory<CatalogSetPrinting> | undefined {
    if (!this.hasSetSchema) {
      return undefined;
    }

    const cached = this.setInventories.get(game);

    if (cached != null) {
      return cached;
    }

    const expansions = this.setExpansions(game);

    if (expansions.length === 0) {
      return undefined;
    }

    const rarity = this.db
      .select({ rarity: printingRarityTable.rarity })
      .from(printingRarityTable)
      .where(
        and(
          eq(printingRarityTable.game, setPrintingTable.game),
          eq(printingRarityTable.pricingId, setPrintingTable.pricingId),
        ),
      );

    const baseColumns = getColumns(setPrintingTable);

    const columns: typeof baseColumns & {
      rarity?: SQL<string | null>;
      illustrator?: SQL<string | null>;
      variantName?: SQL<string | null>;
    } = {
      ...baseColumns,
    };

    if (this.hasRarity) {
      columns.rarity = scalarSubquery<string | null>(rarity);
    }

    if (game === CARD_GAME_MAP.POKEMON && this.hasIllustrator) {
      const illustrator = this.db
        .select({ name: printingIllustratorTable.illustrator })
        .from(printingIllustratorTable)
        .where(
          and(
            eq(printingIllustratorTable.game, setPrintingTable.game),
            eq(printingIllustratorTable.pricingId, setPrintingTable.pricingId),
          ),
        );

      columns.illustrator = scalarSubquery<string | null>(illustrator);
    }

    if (this.hasSetPrintingVariants) {
      const variant = this.db
        .select({ name: setPrintingVariantTable.variantName })
        .from(setPrintingVariantTable)
        .where(
          and(
            eq(setPrintingVariantTable.game, setPrintingTable.game),
            eq(setPrintingVariantTable.pricingId, setPrintingTable.pricingId),
          ),
        );

      columns.variantName = scalarSubquery<string | null>(variant);
    }

    const printings = this.db
      .select(columns)
      .from(setPrintingTable)
      .where(eq(setPrintingTable.game, game))
      .all()
      .map(row => {
        const printing = SetPrintingSchema.parse(row);
        const legacyVariant = this.legacyCatalog?.setPrintingVariant(game, printing.pricingId);

        return {
          ...printing,
          pricingSource: this.source,
          variantGroupId: legacyVariant?.variantGroupId ?? printing.pricingId,
          variantName: printing.variantName ?? legacyVariant?.variantName,
          slotAlias: legacyVariant?.slotAlias,
        };
      });

    const inventory = { expansions, printings };
    this.setInventories.set(game, inventory);

    return inventory;
  }

  availableRarities(game: CardGame, languages: readonly CardLanguage[]): readonly string[] {
    if (!this.hasRarity) {
      return [];
    }

    const key = JSON.stringify([game, languages]);
    const cached = this.raritiesByScope.get(key);

    if (cached != null) {
      return cached;
    }

    const rows = this.db
      .selectDistinct({ rarity: printingRarityTable.rarity })
      .from(printingRarityTable)
      .innerJoin(catalogPrintingTable, rarityPrintingIdentity())
      .where(
        and(
          eq(printingRarityTable.game, game),
          languages.length ? inArray(catalogPrintingTable.language, languages) : undefined,
        ),
      )
      .all();

    const labels = rarityChoices(rows.map(row => row.rarity));
    this.raritiesByScope.set(key, labels);

    return labels;
  }

  printingLanguages(game: CardGame, pricingIds: readonly string[]) {
    const printing = catalogPrintingTable;
    const exact = new Map<string, string>();
    const byProvider = new Map<string, Set<string>>();
    const ids = [...new Set(pricingIds)];
    const selection = { pricingId: printing.pricingId, providerId: printing.providerId, language: printing.language };

    for (let start = 0; start < ids.length; start += 500) {
      const batch = ids.slice(start, start + 500);
      const providers = [...new Set(batch.map(id => this.legacyCatalog?.providerCardId(id) ?? id))];

      const rows = this.db
        .select(selection)
        .from(printing)
        .where(
          and(eq(printing.game, game), or(inArray(printing.pricingId, batch), inArray(printing.providerId, providers))),
        )
        .all();

      for (const row of rows) {
        const language = row.language.trim().toLowerCase();
        exact.set(row.pricingId, language);
        const codes = byProvider.get(row.providerId) ?? new Set<string>();
        codes.add(language);
        byProvider.set(row.providerId, codes);
      }
    }

    const result = new Map<string, string>();

    for (const id of ids) {
      const codes = byProvider.get(this.legacyCatalog?.providerCardId(id) ?? id);
      const language = exact.get(id) ?? (codes?.size === 1 ? [...codes][0] : undefined);

      if (language) {
        result.set(id, language);
      }
    }

    return result;
  }

  variantPrintings(game: CardGame, pricingIds: readonly string[]) {
    const printing = catalogPrintingTable;
    const gameMatches = eq(printing.game, game);
    const groupField = printing[VARIANT_GROUP_FIELD[game]];

    const groupValues = this.db
      .selectDistinct({ value: groupField })
      .from(printing)
      .where(and(gameMatches, inArray(printing.pricingId, pricingIds)));

    return this.db
      .selectDistinct({ pricingId: printing.pricingId, providerId: printing.providerId })
      .from(printing)
      .where(and(gameMatches, inArray(groupField, groupValues)))
      .orderBy(printing.pricingId)
      .all();
  }

  printingCandidates(game: CardGame, cardNumber: string) {
    const printing = catalogPrintingTable;
    const number = normalizeCardNumber(cardNumber);

    const collectorMatch = /^\d+$/.test(number)
      ? eq(printing.collectorNumber, normalizeCollectorNumber(number))
      : undefined;

    return this.db
      .select({
        pricingId: printing.pricingId,
        providerId: printing.providerId,
        names: printing.names,
        setName: printing.setName,
        setIds: printing.setIds,
      })
      .from(printing)
      .where(and(eq(printing.game, game), or(eq(printing.printedNumber, number), collectorMatch)))
      .all()
      .map(row => {
        return PrintingCandidateSchema.parse({ ...row, names: JSON.parse(row.names), setIds: JSON.parse(row.setIds) });
      });
  }

  matchingPricingIds(game: CardGame, identifiers: readonly CatalogIdentifier[]) {
    if (identifiers.length === 0) {
      return [];
    }

    // DISTINCT can make SQLite favor the pricing ID index over the number index.
    const matches = this.db
      .select({ pricingId: catalogPrintingTable.pricingId })
      .from(catalogPrintingTable)
      .where(and(eq(catalogPrintingTable.game, game), or(...identifiers.map(identifierMatch))))
      .all();

    return [...new Set(matches.map(row => row.pricingId))];
  }

  searchIdentifiers(game: CardGame, pricingIds: readonly string[]) {
    const printing = catalogPrintingTable;
    const matches = new Map<string, CatalogSearchIdentifier[]>();

    for (let offset = 0; offset < pricingIds.length; offset += IDENTIFIER_BATCH_SIZE) {
      const batch = pricingIds.slice(offset, offset + IDENTIFIER_BATCH_SIZE);

      const rows = this.db
        .select({
          pricingId: printing.pricingId,
          setIds: printing.setIds,
          collector_number: printing.collectorNumber,
          printed_number: printing.printedNumber,
        })
        .from(printing)
        .where(and(eq(printing.game, game), inArray(printing.pricingId, batch)))
        .orderBy(printing.pricingId, printing.setKey)
        .all();

      for (const { pricingId, setIds, ...numbers } of rows) {
        const identifier = CatalogSearchIdentifierSchema.parse({ ...numbers, set_ids: JSON.parse(setIds) });
        const group = matches.get(pricingId) ?? [];

        group.push(identifier);
        matches.set(pricingId, group);
      }
    }

    return matches;
  }

  search({ game, query, languages, offset, rarities, searchBy }: CatalogSearch) {
    if (rarities?.length && !this.hasRarity) {
      return { printings: [], nextOffset: undefined };
    }

    const matchingRarity = rarities?.length
      ? this.db
          .select({ rarity: printingRarityTable.rarity })
          .from(printingRarityTable)
          .where(and(rarityPrintingIdentity(), inArray(printingRarityTable.rarity, rarities)))
      : undefined;

    const printing = catalogPrintingTable;
    const gameMatches = eq(printing.game, game);
    const identifierTermsMatch = allTerms(query.identifierTerms, query.identifierNameOnly);

    const cardSearch = searchBy !== PRICING_SEARCH_MODE_MAP.ILLUSTRATOR;

    const exactCandidates = (cardSearch ? query.identifiers : []).map(identifier => {
      return this.db
        .select({ id: expression<number>(printing.id).as('id'), matchPriority: sqlInteger(1n).as('match_priority') })
        .from(printing)
        .where(and(gameMatches, identifierMatch(identifier), identifierTermsMatch));
    });

    const textCandidates =
      cardSearch && !query.requireIdentifier && query.terms.length > 0
        ? [
            this.db
              .select({
                id: expression<number>(catalogFtsTable.rowId).as('id'),
                matchPriority: sqlInteger(0n).as('match_priority'),
              })
              .from(catalogFtsTable)
              .where(ftsMatch(catalogFtsTable, toFtsQuery(query.terms))),
          ]
        : [];

    const illustratorCandidates =
      game === CARD_GAME_MAP.POKEMON &&
      searchBy !== PRICING_SEARCH_MODE_MAP.CARD &&
      this.supportsIllustratorSearch &&
      query.illustratorTerms.length > 0
        ? [
            this.db
              .select({
                id: expression<number>(illustratorFtsTable.rowId).as('id'),
                matchPriority: sqlInteger(-1n).as('match_priority'),
              })
              .from(illustratorFtsTable)
              .where(ftsMatch(illustratorFtsTable, toFtsQuery(query.illustratorTerms))),
          ]
        : [];

    const [first, ...rest] = [...textCandidates, ...exactCandidates, ...illustratorCandidates];

    if (!first) {
      return { printings: [], nextOffset: undefined };
    }

    for (const candidate of rest) {
      first.unionAll(candidate);
    }

    const candidates = this.db.$with('candidates').as(first);

    const found = this.db.$with('found').as(
      this.db
        .select({
          id: candidates.id,
          matchPriority: max(candidates.matchPriority).mapWith(Number).as('match_priority'),
        })
        .from(candidates)
        .groupBy(candidates.id),
    );

    const exactName = query.terms.join(' ');
    const exactText = allTerms(query.terms, false) ?? sqlInteger(1n);
    const nameHits = query.terms.map(term => containsSpaceDelimitedTerm(printing.nameTokens, term));

    const scored = this.db.$with('scored').as(
      this.db
        .select({
          pricingId: printing.pricingId,
          providerId: printing.providerId,
          setName: printing.setName,
          primarySet: printing.primarySet,
          setKey: printing.setKey,
          tier: caseWhen<number>(
            [
              { when: eq(found.matchPriority, 1), result: sqlInteger(0n) },
              { when: eq(found.matchPriority, -1), result: sqlInteger(4n) },
              { when: jsonEachHasAny(printing.names, [exactName]), result: sqlInteger(1n) },
              { when: exactText, result: sqlInteger(2n) },
            ],
            sqlInteger(3n),
          )
            .mapWith(Number)
            .as('tier'),
          nameHits: sumExpressions(nameHits).as('name_hits'),
        })
        .from(found)
        .innerJoin(printing, eq(found.id, printing.id))
        .where(
          and(
            gameMatches,
            languages.length ? inArray(printing.language, languages) : undefined,
            matchingRarity != null ? exists(matchingRarity) : undefined,
          ),
        ),
    );

    const ranked = this.db.$with('ranked').as(
      this.db
        .select({
          pricingId: scored.pricingId,
          providerId: scored.providerId,
          setName: scored.setName,
          tier: scored.tier,
          nameHits: scored.nameHits,
          printingRank: rowNumber(scored.pricingId, [
            scored.tier,
            desc(scored.nameHits),
            desc(scored.primarySet),
            scored.setKey,
          ]).as('printing_rank'),
        })
        .from(scored),
    );

    const rows = CatalogResultSchema.parse(
      this.db
        .with(candidates, found, scored, ranked)
        .select({ pricingId: ranked.pricingId, providerId: ranked.providerId, setName: ranked.setName })
        .from(ranked)
        .where(eq(ranked.printingRank, 1))
        .orderBy(ranked.tier, desc(ranked.nameHits), ranked.pricingId)
        .limit(CATALOG_PAGE_SIZE + PAGE_LOOKAHEAD)
        .offset(offset)
        .all(),
    );

    return {
      printings: rows.slice(0, CATALOG_PAGE_SIZE),
      nextOffset: rows.length > CATALOG_PAGE_SIZE ? offset + CATALOG_PAGE_SIZE : undefined,
    };
  }
}
