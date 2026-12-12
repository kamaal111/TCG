import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import sqlite from 'node:sqlite';

import { InternalServerError } from '@tcg/http/exceptions';

import type { SetProviderRecords } from './set-catalog-refresh.ts';
import type { CatalogPrinting } from '../src/card-pricing/catalog.ts';
import { CARD_GAME_MAP, type LivePricingSource } from '../src/card-pricing/types.ts';
import { CARD_CATALOG_SCHEMA_VERSION, SQLiteCardCatalog } from '../src/persistence/sqlite/card-catalog.ts';
import { SetExpansionSchema, type SetInventory } from '../src/sets/catalog.ts';

const ExpansionKeySchema = SetExpansionSchema.pick({ game: true, id: true });

async function initializeCatalogSchema(db: sqlite.DatabaseSync): Promise<void> {
  db.exec(await fs.readFile(new URL('../src/persistence/sqlite/card-catalog.sql', import.meta.url), 'utf8'));
  await upgradeCatalogSchema(db);
  initializeIllustratorIndex(db);
}

function initializeIllustratorIndex(db: sqlite.DatabaseSync): void {
  db.exec(
    "CREATE VIRTUAL TABLE IF NOT EXISTS catalog_illustrator_fts USING fts5(tokens, tokenize='ascii', prefix='2 3')",
  );
}

async function upgradeCatalogSchema(db: sqlite.DatabaseSync): Promise<void> {
  const version = db.prepare('PRAGMA user_version').get()?.user_version;

  if (version === CARD_CATALOG_SCHEMA_VERSION.CURRENT) {
    return;
  }

  if (version === 0 || version === CARD_CATALOG_SCHEMA_VERSION.SEARCH_ONLY) {
    db.exec(await fs.readFile(new URL('../src/persistence/sqlite/set-catalog.sql', import.meta.url), 'utf8'));
  } else if (version !== CARD_CATALOG_SCHEMA_VERSION.CHECKLIST) {
    throw new InternalServerError(undefined, { diagnosticMessage: 'Unsupported SQLite card catalog schema' });
  }

  db.exec(`ALTER TABLE expansion ADD COLUMN provider_record TEXT
    CHECK (provider_record IS NULL OR json_type(provider_record) = 'object')`);
  db.exec(`PRAGMA user_version = ${CARD_CATALOG_SCHEMA_VERSION.CURRENT}`);
}

function writeProviderRecords(db: sqlite.DatabaseSync, providerRecords: SetProviderRecords) {
  const update = db.prepare('UPDATE expansion SET provider_record = ? WHERE game = ? AND id = ?');

  for (const row of db.prepare('SELECT game, id FROM expansion').all()) {
    const { game, id } = ExpansionKeySchema.parse(row);
    const record = providerRecords.get(game)?.get(id);

    if (record == null) {
      throw new InternalServerError(undefined, { diagnosticMessage: `Missing Scrydex record for set ${game}/${id}` });
    }

    update.run(JSON.stringify(record), game, id);
  }
}

function hasIllustratorIndex(db: sqlite.DatabaseSync): boolean {
  return (
    db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'catalog_illustrator_fts'").get() != null
  );
}

export async function writeCatalog(
  file: string,
  printings: readonly CatalogPrinting[],
  parent?: string,
  sets?: SetInventory | { providerRecords: SetProviderRecords } | { scopedInventory: SetInventory },
  cachedMetadata?: readonly Pick<CatalogPrinting, 'game' | 'pricingId' | 'rarity' | 'illustratorTokens'>[],
  provider?: {
    source: LivePricingSource;
    aliases: readonly { game: CatalogPrinting['game']; source: string; sourceId: string; pricingId: string }[];
  },
): Promise<number> {
  const temporary = await fs.mkdtemp(path.join(path.dirname(file), '.catalog-'));
  const target = path.join(temporary, 'catalog.sqlite');

  try {
    if (parent != null) {
      using _previous = new SQLiteCardCatalog(parent);
      await fs.copyFile(parent, target);
      await fs.chmod(target, 0o600);
    }

    using db = new sqlite.DatabaseSync(target);

    if (parent == null) {
      await initializeCatalogSchema(db);
    }

    db.exec(`BEGIN;
      CREATE TABLE IF NOT EXISTS printing_rarity (
        game TEXT NOT NULL, pricing_id TEXT NOT NULL, rarity TEXT NOT NULL,
        PRIMARY KEY (game, pricing_id)
      ) WITHOUT ROWID;
      CREATE TABLE IF NOT EXISTS printing_illustrator (
        game TEXT NOT NULL, pricing_id TEXT NOT NULL, illustrator TEXT NOT NULL,
        PRIMARY KEY (game, pricing_id)
      ) WITHOUT ROWID;`);

    const upsertRarity = db.prepare(`
      INSERT INTO printing_rarity (game, pricing_id, rarity) VALUES (?, ?, ?)
      ON CONFLICT (game, pricing_id) DO UPDATE SET rarity = excluded.rarity
    `);

    if (sets != null) {
      await upgradeCatalogSchema(db);
    }

    let rebuiltIllustratorIndex = parent == null;

    if (sets != null && 'providerRecords' in sets) {
      writeProviderRecords(db, sets.providerRecords);
    } else if (sets != null) {
      const inventory = 'scopedInventory' in sets ? sets.scopedInventory : sets;

      if ('scopedInventory' in sets) {
        const removeChecklist = db.prepare('DELETE FROM set_printing WHERE game = ? AND set_id = ?');
        const removeSearch = db.prepare('DELETE FROM printing WHERE game = ? AND set_key = ?');

        const removeIllustrators = hasIllustratorIndex(db)
          ? db.prepare(`DELETE FROM catalog_illustrator_fts WHERE rowid IN
              (SELECT id FROM printing WHERE game = ? AND set_key = ?)`)
          : undefined;

        for (const { game, id } of inventory.expansions) {
          removeIllustrators?.run(game, id);
          removeSearch.run(game, id);
          removeChecklist.run(game, id);
        }
      } else {
        initializeIllustratorIndex(db);
        rebuiltIllustratorIndex = true;
        db.exec('DELETE FROM set_printing; DELETE FROM expansion;');
      }

      const insertExpansion = db.prepare(`INSERT INTO expansion
        (game, id, name, aliases, code, language, release_date, logo, symbol, provider_record)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT (game, id) DO UPDATE SET name=excluded.name, aliases=excluded.aliases,
          code=excluded.code, language=excluded.language, release_date=excluded.release_date,
          logo=excluded.logo, symbol=excluded.symbol, provider_record=excluded.provider_record`);

      for (const expansion of inventory.expansions) {
        const { game, id, name, aliases, code, language, releaseDate, logo, symbol, providerRecord } = expansion;
        insertExpansion.run(
          game,
          id,
          name,
          JSON.stringify(aliases),
          code ?? null,
          language ?? null,
          releaseDate ?? null,
          logo ?? null,
          symbol ?? null,
          providerRecord != null ? JSON.stringify(providerRecord) : null,
        );
      }

      db.exec(`CREATE TABLE IF NOT EXISTS set_printing_variant (
        game TEXT NOT NULL, pricing_id TEXT NOT NULL, variant_name TEXT NOT NULL,
        PRIMARY KEY (game, pricing_id)
      ) WITHOUT ROWID`);

      const upsertVariant = db.prepare(`INSERT INTO set_printing_variant VALUES (?, ?, ?)
        ON CONFLICT (game, pricing_id) DO UPDATE SET variant_name = excluded.variant_name`);

      const insertPrinting = db.prepare('INSERT INTO set_printing VALUES (?, ?, ?, ?, ?, ?, ?)');

      const upsertIllustrator = db.prepare(`
        INSERT INTO printing_illustrator (game, pricing_id, illustrator) VALUES (?, ?, ?)
        ON CONFLICT (game, pricing_id) DO UPDATE SET illustrator = excluded.illustrator
      `);

      for (const {
        game,
        setId,
        pricingId,
        number,
        name,
        printedNumber,
        image,
        rarity,
        illustrator,
        variantName,
      } of inventory.printings) {
        insertPrinting.run(game, setId, pricingId, number, name, printedNumber, image ?? null);

        if (variantName != null) {
          upsertVariant.run(game, pricingId, variantName);
        }

        if (rarity != null) {
          upsertRarity.run(game, pricingId, rarity);
        }

        if (game === CARD_GAME_MAP.POKEMON && illustrator != null) {
          upsertIllustrator.run(game, pricingId, illustrator);
        }
      }
    }

    const insert = db.prepare(`
      INSERT INTO printing (game, pricing_id, provider_id, language, names, name_tokens, set_tokens,
        set_ids, set_key, set_name, primary_set, collector_number, printed_number)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (game, pricing_id, set_key) DO UPDATE SET provider_id=excluded.provider_id,
        language=excluded.language, names=excluded.names, name_tokens=excluded.name_tokens,
        set_tokens=excluded.set_tokens, set_ids=excluded.set_ids, set_name=excluded.set_name,
        primary_set=excluded.primary_set, collector_number=excluded.collector_number, printed_number=excluded.printed_number
    `);

    if (cachedMetadata?.some(row => row.illustratorTokens?.length)) {
      initializeIllustratorIndex(db);
    }

    const upsertIllustrator = hasIllustratorIndex(db)
      ? db.prepare(`INSERT OR REPLACE INTO catalog_illustrator_fts(rowid, tokens)
        SELECT id, ? FROM printing WHERE game = ? AND pricing_id = ? AND set_key = ?`)
      : undefined;

    for (const printing of printings) {
      if (printing.rarity != null) {
        upsertRarity.run(printing.game, printing.pricingId, printing.rarity);
      }

      insert.run(
        printing.game,
        printing.pricingId,
        printing.providerId,
        printing.language,
        JSON.stringify(printing.names),
        printing.nameTokens.join(' '),
        printing.setTokens.join(' '),
        JSON.stringify(printing.setIds),
        printing.setKey,
        printing.setName ?? null,
        Number(printing.primarySet),
        printing.collectorNumber,
        printing.printedNumber,
      );

      if (printing.game === CARD_GAME_MAP.POKEMON && printing.illustratorTokens != null) {
        upsertIllustrator?.run(
          printing.illustratorTokens.join(' '),
          printing.game,
          printing.pricingId,
          printing.setKey,
        );
      }
    }

    if (
      rebuiltIllustratorIndex &&
      printings.some(row => row.game === CARD_GAME_MAP.POKEMON && row.illustratorTokens?.length)
    ) {
      db.exec('CREATE TABLE IF NOT EXISTS catalog_illustrator_complete (ready INTEGER PRIMARY KEY)');
    }

    const addCachedRarity = db.prepare(`INSERT INTO printing_rarity (game, pricing_id, rarity)
      SELECT ?, ?, ? WHERE EXISTS (SELECT 1 FROM printing WHERE game = ? AND pricing_id = ?)
      ON CONFLICT (game, pricing_id) DO NOTHING`);

    const addCachedIllustrator = hasIllustratorIndex(db)
      ? db.prepare(`INSERT INTO catalog_illustrator_fts(rowid, tokens)
        SELECT id, ? FROM printing AS p WHERE game = ? AND pricing_id = ?
        AND NOT EXISTS (SELECT 1 FROM catalog_illustrator_fts WHERE rowid = p.id)`)
      : undefined;

    let enrichedRarities = 0;

    for (const { game, pricingId, rarity, illustratorTokens } of cachedMetadata ?? []) {
      if (rarity != null) {
        enrichedRarities += Number(addCachedRarity.run(game, pricingId, rarity, game, pricingId).changes);
      }

      if (game === CARD_GAME_MAP.POKEMON && illustratorTokens?.length) {
        addCachedIllustrator?.run(illustratorTokens.join(' '), game, pricingId);
      }
    }

    if (provider != null) {
      db.exec(`CREATE TABLE catalog_provider (source TEXT NOT NULL PRIMARY KEY) WITHOUT ROWID;
        CREATE TABLE printing_alias (
          game TEXT NOT NULL, source TEXT NOT NULL, source_id TEXT NOT NULL, pricing_id TEXT NOT NULL,
          PRIMARY KEY (game, source, source_id), UNIQUE (game, source, pricing_id)
        ) WITHOUT ROWID`);
      db.prepare('INSERT INTO catalog_provider VALUES (?)').run(provider.source);

      const insertAlias = db.prepare('INSERT INTO printing_alias VALUES (?, ?, ?, ?)');
      const hasPrinting = db.prepare('SELECT 1 FROM printing WHERE game = ? AND pricing_id = ?');

      for (const { game, source, sourceId, pricingId } of provider.aliases) {
        if (hasPrinting.get(game, pricingId) == null) {
          throw new InternalServerError(undefined, {
            diagnosticMessage: 'Printing alias target is missing from catalog',
          });
        }

        insertAlias.run(game, source, sourceId, pricingId);
      }
    }

    db.exec("INSERT INTO catalog_fts(catalog_fts) VALUES('rebuild'); DELETE FROM catalog_version;");
    db.prepare('INSERT INTO catalog_version VALUES (?)').run(crypto.randomUUID());
    db.exec("INSERT INTO catalog_fts(catalog_fts, rank) VALUES ('integrity-check', 1); COMMIT;");

    using _catalog = new SQLiteCardCatalog(target, provider?.source);

    await fs.chmod(target, 0o600);
    await fs.link(target, file);

    return enrichedRarities;
  } finally {
    await fs.rm(temporary, { recursive: true, force: true });
  }
}
