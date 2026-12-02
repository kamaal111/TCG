import fs from 'node:fs';
import type sqlite from 'node:sqlite';
import url from 'node:url';

import { InternalServerError } from '@tcg/http/exceptions';
import { and, desc, eq, exists, inArray, max, sql, type SQLWrapper } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-sqlite';
import { integer, sqliteTable, text } from 'drizzle-orm/sqlite-core';
import { z } from 'zod';

import { CATALOG_IDENTIFIER_FIELD_MAP } from '../../card-pricing/catalog-query.ts';
import { CatalogPrintingSchema, type CardCatalog, type CatalogSearch } from '../../card-pricing/catalog.ts';
import type { CardLanguage } from '../../card-pricing/languages.ts';
import { CARD_GAME_MAP, type CardGame } from '../../card-pricing/types.ts';
import { CATALOG_PAGE_SIZE } from '../../card-pricing/utils/pagination.ts';
import { rarityChoices } from '../../schemas/rarity-filter.ts';
import { compareSets, SetExpansionSchema, SetPrintingSchema, type SetInventory } from '../../sets/catalog.ts';

export const CARD_CATALOG_PATH = url.fileURLToPath(new URL('../../../catalog.sqlite', import.meta.url));

const LEGACY_CATALOG_SCHEMA_VERSION = 1;
const CHECKLIST_CATALOG_SCHEMA_VERSION = 2;
const CATALOG_SCHEMA_VERSION = 3;
const PAGE_LOOKAHEAD = 1;
const MIN_PREFIX_LENGTH = 2;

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

const catalogVersionTable = sqliteTable('catalog_version', { id: text().primaryKey() });
const catalogFtsTable = sqliteTable('catalog_fts', { rowId: integer('rowid').notNull() });
const illustratorFtsTable = sqliteTable('catalog_illustrator_fts', { rowId: integer('rowid').notNull() });

const setExpansionTable = sqliteTable('expansion', {
  game: text().notNull(),
  id: text().notNull(),
  name: text().notNull(),
  releaseDate: text('release_date'),
});

const setPrintingTable = sqliteTable('set_printing', {
  game: text().notNull(),
  setId: text('set_id').notNull(),
  pricingId: text('pricing_id').notNull(),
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

const CatalogVersionSchema = z.uuid();

const ExpansionAliasesJSONSchema = z.string();
const ProviderRecordJSONSchema = z.string().nullish();

const SetMembershipRowSchema = SetExpansionSchema.pick({ id: true, name: true, releaseDate: true }).extend({
  pricingId: SetPrintingSchema.shape.pricingId,
});

export function initializeCatalogSchema(db: sqlite.DatabaseSync): void {
  db.exec(fs.readFileSync(new URL('./card-catalog.sql', import.meta.url), 'utf8'));
  upgradeCatalogSchema(db);
  initializeIllustratorIndex(db);
}

export function initializeIllustratorIndex(db: sqlite.DatabaseSync): void {
  db.exec(
    "CREATE VIRTUAL TABLE IF NOT EXISTS catalog_illustrator_fts USING fts5(tokens, tokenize='ascii', prefix='2 3')",
  );
}

export function upgradeCatalogSchema(db: sqlite.DatabaseSync): void {
  const version = db.prepare('PRAGMA user_version').get()?.user_version;

  if (version === CATALOG_SCHEMA_VERSION) {
    return;
  }

  if (version === 0 || version === LEGACY_CATALOG_SCHEMA_VERSION) {
    db.exec(fs.readFileSync(new URL('./set-catalog.sql', import.meta.url), 'utf8'));
  } else if (version !== CHECKLIST_CATALOG_SCHEMA_VERSION) {
    throw new InternalServerError(undefined, { diagnosticMessage: 'Unsupported SQLite card catalog schema' });
  }

  db.exec(`ALTER TABLE expansion ADD COLUMN provider_record TEXT
    CHECK (provider_record IS NULL OR json_type(provider_record) = 'object')`);
  db.exec(`PRAGMA user_version = ${CATALOG_SCHEMA_VERSION}`);
}

function rarityPrintingIdentity() {
  return and(
    eq(printingRarityTable.game, catalogPrintingTable.game),
    eq(printingRarityTable.pricingId, catalogPrintingTable.pricingId),
  );
}

function containsTerm(column: SQLWrapper, term: string) {
  return sql`instr(' ' || ${column} || ' ', ${` ${term} `}) > 0`;
}

function allTerms(terms: readonly string[]) {
  const tokens = sql`${catalogPrintingTable.nameTokens} || ' ' || ${catalogPrintingTable.setTokens}`;

  return and(...terms.map(term => containsTerm(tokens, term)));
}

function toFtsQuery(terms: readonly string[]) {
  return terms
    .map((term, index) => {
      const prefix = index === terms.length - 1 && Array.from(term).length >= MIN_PREFIX_LENGTH && !/^\d+$/.test(term);

      return `"${term}"${prefix ? '*' : ''}`;
    })
    .join(' AND ');
}

function matchCatalog(query: string) {
  return sql`${catalogFtsTable} MATCH ${query}`;
}

export class SQLiteCardCatalog implements CardCatalog, Disposable {
  readonly version: string;
  readonly supportsIllustratorSearch: boolean;
  private readonly hasSetSchema: boolean;
  private readonly hasProviderRecords: boolean;
  private readonly hasRarity: boolean;
  private readonly raritiesByScope = new Map<string, readonly string[]>();
  private readonly setInventories = new Map<CardGame, SetInventory>();
  private readonly db: ReturnType<typeof drizzle>;

  constructor(path: string) {
    this.db = drizzle({ connection: { path, readOnly: true } });

    try {
      const schema = this.db.$client.prepare('PRAGMA user_version').get()?.user_version;
      const version = CatalogVersionSchema.parse(this.db.select().from(catalogVersionTable).get()?.id);
      const games = this.db.selectDistinct({ game: catalogPrintingTable.game }).from(catalogPrintingTable).all();

      if (
        (schema !== CATALOG_SCHEMA_VERSION &&
          schema !== CHECKLIST_CATALOG_SCHEMA_VERSION &&
          schema !== LEGACY_CATALOG_SCHEMA_VERSION) ||
        games.length !== Object.keys(CARD_GAME_MAP).length ||
        this.db.$client.prepare('PRAGMA quick_check').get()?.quick_check !== 'ok'
      ) {
        throw new InternalServerError(undefined, { diagnosticMessage: 'Invalid SQLite card catalog' });
      }

      this.db.select().from(catalogFtsTable).where(matchCatalog('catalog')).limit(1).get();
      this.version = version;
      this.supportsIllustratorSearch =
        this.db.$client
          .prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'catalog_illustrator_complete'")
          .get() != null;
      this.hasSetSchema = schema !== LEGACY_CATALOG_SCHEMA_VERSION;
      this.hasProviderRecords = schema === CATALOG_SCHEMA_VERSION;
      this.hasRarity =
        this.db.$client
          .prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'printing_rarity'")
          .get() != null;

      if (this.hasSetSchema) {
        const columns = this.hasProviderRecords ? 'id, provider_record' : 'id';
        this.db.$client.prepare(`SELECT ${columns} FROM expansion LIMIT 1`).get();
        this.db.$client.prepare('SELECT set_id FROM set_printing LIMIT 1').get();
      }
    } catch (cause) {
      this.db.$client.close();

      throw new InternalServerError(undefined, { diagnosticMessage: 'Could not verify SQLite card catalog', cause });
    }
  }

  [Symbol.dispose](): void {
    this.db.$client.close();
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

    const providerColumn = this.hasProviderRecords ? ', provider_record AS providerRecord' : '';

    return this.db.$client
      .prepare(`SELECT game, id, name, aliases, code, language, release_date AS releaseDate, logo, symbol${providerColumn}
        FROM expansion WHERE game = ?`)
      .all(game)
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

  setInventory(game: CardGame): SetInventory | undefined {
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

    const rarityColumn = this.hasRarity
      ? ', (SELECT rarity FROM printing_rarity WHERE game = p.game AND pricing_id = p.pricing_id) AS rarity'
      : '';

    const printings = this.db.$client
      .prepare(`SELECT game, set_id AS setId, pricing_id AS pricingId, number, name,
        printed_number AS printedNumber, image${rarityColumn} FROM set_printing AS p WHERE game = ?`)
      .all(game)
      .map(row => SetPrintingSchema.parse(row));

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

  variantPrintings(game: CardGame, pricingIds: readonly string[]) {
    const printing = catalogPrintingTable;
    const gameMatches = eq(printing.game, game);

    const printedNumbers = this.db
      .selectDistinct({ number: printing.printedNumber })
      .from(printing)
      .where(and(gameMatches, inArray(printing.pricingId, pricingIds)));

    return this.db
      .selectDistinct({ pricingId: printing.pricingId, providerId: printing.providerId })
      .from(printing)
      .where(and(gameMatches, inArray(printing.printedNumber, printedNumbers)))
      .orderBy(printing.pricingId)
      .all();
  }

  search({ game, query, languages, offset, rarities, includeIllustrators }: CatalogSearch) {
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
    const identifierTermsMatch = allTerms(query.identifierTerms);

    const exactCandidates = query.identifiers.map(identifier => {
      const setsMatch =
        identifier.sets.length === 0
          ? undefined
          : sql`EXISTS (SELECT 1 FROM json_each(${printing.setIds}) WHERE ${inArray(sql`value`, identifier.sets)})`;

      return this.db
        .select({ id: sql<number>`${printing.id}`.as('id'), matchPriority: sql<number>`1`.as('match_priority') })
        .from(printing)
        .where(
          and(gameMatches, eq(IDENTIFIER_COLUMN[identifier.field], identifier.value), setsMatch, identifierTermsMatch),
        );
    });

    const textCandidates =
      query.requireIdentifier || query.terms.length === 0
        ? []
        : [
            this.db
              .select({
                id: sql<number>`${catalogFtsTable.rowId}`.as('id'),
                matchPriority: sql<number>`0`.as('match_priority'),
              })
              .from(catalogFtsTable)
              .where(matchCatalog(toFtsQuery(query.terms))),
          ];

    const illustratorCandidates =
      includeIllustrators && this.supportsIllustratorSearch && query.illustratorTerms.length > 0
        ? [
            this.db
              .select({
                id: sql<number>`${illustratorFtsTable.rowId}`.as('id'),
                matchPriority: sql<number>`-1`.as('match_priority'),
              })
              .from(illustratorFtsTable)
              .where(sql`${illustratorFtsTable} MATCH ${toFtsQuery(query.illustratorTerms)}`),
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
        .select({ id: candidates.id, matchPriority: max(candidates.matchPriority).as('match_priority') })
        .from(candidates)
        .groupBy(candidates.id),
    );

    const exactName = query.terms.join(' ');
    const exactText = allTerms(query.terms) ?? sql`1`;
    const nameHits = query.terms.map(term => sql`(${containsTerm(printing.nameTokens, term)})`);

    const scored = this.db.$with('scored').as(
      this.db
        .select({
          pricingId: printing.pricingId,
          providerId: printing.providerId,
          setName: printing.setName,
          primarySet: printing.primarySet,
          setKey: printing.setKey,
          tier: sql<number>`CASE WHEN ${found.matchPriority} = 1 THEN 0
          WHEN ${found.matchPriority} = -1 THEN 4
          WHEN EXISTS (SELECT 1 FROM json_each(${printing.names}) WHERE value = ${exactName}) THEN 1
          WHEN ${exactText} THEN 2 ELSE 3 END`.as('tier'),
          nameHits: sql<number>`${nameHits.length ? sql.join(nameHits, sql` + `) : sql`0`}`.as('name_hits'),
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
          printingRank: sql<number>`row_number() OVER (
          PARTITION BY ${scored.pricingId}
          ORDER BY ${scored.tier}, ${desc(scored.nameHits)}, ${desc(scored.primarySet)}, ${scored.setKey}
        )`.as('printing_rank'),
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
