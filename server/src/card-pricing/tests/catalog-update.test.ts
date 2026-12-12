import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import sqlite from 'node:sqlite';

import { ScrydexClient, type ScrydexFetch } from '@tcg/scrydex';

import { writeCatalog } from '../../../scripts/card-catalog-file.ts';
import { fetchCatalogDelta, fetchChangedCatalogSets } from '../../../scripts/card-catalog-refresh.ts';
import { verifyReleaseSetInventory } from '../../../scripts/card-catalog-release.ts';
import { catalogArchive } from '../../../scripts/catalog-archive.ts';
import {
  fetchSetInventory,
  fetchSetProviderRecords,
  seedCatalogExpansions,
} from '../../../scripts/set-catalog-refresh.ts';
import { SQLiteCardCatalog } from '../../persistence/sqlite/card-catalog.ts';
import { setChecklists } from '../../sets/domain/checklist.ts';
import { buildCatalogQuery } from '../catalog-query.ts';
import type { CatalogPrinting } from '../catalog.ts';
import { resolvePrintingLanguages } from '../printing-languages.ts';
import { savedPrintingKey } from '../printing-reference.ts';
import { CARD_GAME_MAP, PRICING_SOURCES } from '../types.ts';

const printing = {
  game: CARD_GAME_MAP.ONE_PIECE,
  providerId: 'OP01-016',
  pricingId: 'OP01-016',
  language: 'en',
  names: ['nami'],
  nameTokens: ['nami'],
  setTokens: ['romance'],
  setIds: ['op01'],
  setKey: 'op01',
  setName: 'Romance Dawn',
  primarySet: true,
  collectorNumber: '16',
  printedNumber: 'OP01-016',
} satisfies CatalogPrinting;

const onePieceRecord = { id: 'OP01', name: 'Romance Dawn', type: 'Booster Pack', total: 121 };

const pokemonRecord = {
  id: 'base',
  name: 'Base Set',
  series: 'Base',
  total: 102,
  printed_total: 102,
  is_online_only: false,
  future_field: { items: [true, 0, null, 'ポケモン'] },
};

const setInventory = {
  expansions: [
    { game: CARD_GAME_MAP.ONE_PIECE, id: 'op01', name: 'Romance Dawn', aliases: [] },
    { game: CARD_GAME_MAP.POKEMON, id: 'base', name: 'Base Set', aliases: [] },
  ],
  printings: [
    {
      game: CARD_GAME_MAP.ONE_PIECE,
      setId: 'op01',
      pricingId: 'OP01-016',
      name: 'Nami',
      number: 'OP01-016',
      printedNumber: 'OP01-016',
    },
    {
      game: CARD_GAME_MAP.POKEMON,
      setId: 'base',
      pricingId: 'base-1',
      name: 'Alakazam',
      number: '1',
      printedNumber: '1/102',
    },
  ],
};

function catalogPage(...data: unknown[]) {
  return Response.json({ totalCount: data.length, data });
}

async function makeChecklistFiles() {
  const { parent, output } = await makeFiles();
  const previous = path.join(path.dirname(parent), 'previous.sqlite');
  await writeCatalog(previous, [], parent, setInventory);

  return { previous, output };
}

async function makeFiles() {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-catalog-update-'));
  onTestFinished(() => fs.rm(directory, { recursive: true, force: true }));
  const parent = path.join(directory, 'parent.sqlite');
  const output = path.join(directory, 'output.sqlite');

  await writeCatalog(parent, [printing, { ...printing, game: CARD_GAME_MAP.POKEMON }]);

  return { parent, output };
}

it('merges local rows into a new snapshot without duplicating printings or changing the parent', async () => {
  const { parent, output } = await makeFiles();

  const added = {
    ...printing,
    setKey: 'prb01',
    setIds: ['prb01'],
    setTokens: ['premium'],
    setName: 'Premium Booster',
    primarySet: false,
  };

  await writeCatalog(output, [added, added], parent);

  using previous = new SQLiteCardCatalog(parent);
  using current = new SQLiteCardCatalog(output);

  const query = {
    game: CARD_GAME_MAP.ONE_PIECE,
    query: buildCatalogQuery(CARD_GAME_MAP.ONE_PIECE, 'nami premium'),
    searchBy: 'card' as const,
    languages: [],
    offset: 0,
  };

  expect(previous.search(query).printings).toEqual([]);
  expect(current.search(query).printings).toEqual([
    { pricingId: 'OP01-016', providerId: 'OP01-016', setName: 'Premium Booster' },
  ]);
  expect(current.version).not.toBe(previous.version);
  await expect(writeCatalog(output, [added], parent)).rejects.toMatchObject({ code: 'EEXIST' });
});

it('upgrades a version-one copy without changing the parent or its search results', async () => {
  const { parent, output } = await makeFiles();

  {
    using db = new sqlite.DatabaseSync(parent);
    db.exec('DROP TABLE set_printing; DROP TABLE expansion; PRAGMA user_version = 1');
  }

  await fs.chmod(parent, 0o400);
  const before = await fs.readFile(parent);

  const inventory = {
    expansions: [{ game: CARD_GAME_MAP.ONE_PIECE, id: 'op01', name: 'Romance Dawn', aliases: [] }],
    printings: [
      {
        game: CARD_GAME_MAP.ONE_PIECE,
        setId: 'op01',
        pricingId: 'OP01-016',
        name: 'Nami',
        number: 'OP01-016',
        printedNumber: 'OP01-016',
      },
    ],
  };

  await writeCatalog(output, [], parent, inventory);
  using previous = new SQLiteCardCatalog(parent);
  using upgraded = new SQLiteCardCatalog(output);

  const query = {
    game: CARD_GAME_MAP.ONE_PIECE,
    query: buildCatalogQuery(CARD_GAME_MAP.ONE_PIECE, 'nami romance'),
    searchBy: 'card' as const,
    languages: [],
    offset: 0,
  };

  expect(await fs.readFile(parent)).toEqual(before);
  expect(previous.setExpansions(CARD_GAME_MAP.ONE_PIECE)).toEqual([]);
  expect(previous.setInventory(CARD_GAME_MAP.ONE_PIECE)).toBeUndefined();
  expect(upgraded.setInventory(CARD_GAME_MAP.ONE_PIECE)?.printings).toMatchObject(inventory.printings);
  expect(upgraded.search(query)).toEqual(previous.search(query));
  expect(upgraded.search(query).printings).toHaveLength(1);
});

it('rejects a searchable catalog without set printings for every game', async () => {
  const { parent, output } = await makeFiles();

  await writeCatalog(output, [], parent, {
    expansions: [
      { game: CARD_GAME_MAP.POKEMON, id: 'base', name: 'Base Set', aliases: [] },
      { game: CARD_GAME_MAP.ONE_PIECE, id: 'op01', name: 'Romance Dawn', aliases: [] },
    ],
    printings: [
      {
        game: CARD_GAME_MAP.POKEMON,
        setId: 'base',
        pricingId: 'base-1',
        name: 'Alakazam',
        number: '1',
        printedNumber: '1/102',
      },
    ],
  });

  using searchOnly = new SQLiteCardCatalog(parent);
  using partial = new SQLiteCardCatalog(output);

  expect(() => verifyReleaseSetInventory(searchOnly)).toThrow('Card catalog is missing set checklist data');
  expect(() => verifyReleaseSetInventory(partial)).toThrow('Card catalog is missing set checklist data for one_piece');
});

it('backfills full expansion records from two requests and preserves the v2 parent and its card data', async () => {
  const { previous, output } = await makeChecklistFiles();

  {
    using db = new sqlite.DatabaseSync(previous);
    db.exec(
      'ALTER TABLE expansion DROP COLUMN provider_record; DROP TABLE IF EXISTS printing_rarity; PRAGMA user_version = 2',
    );
  }

  const before = await fs.readFile(previous);

  const fetch = vi
    .fn<ScrydexFetch>()
    .mockResolvedValueOnce(catalogPage(onePieceRecord, { id: 'OP02', name: 'Paramount War' }))
    .mockResolvedValueOnce(catalogPage(pokemonRecord));

  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch });
  const { providerRecords, requests } = await fetchSetProviderRecords(client, 2);
  await writeCatalog(output, [], previous, { providerRecords });

  using parent = new SQLiteCardCatalog(previous);
  using backfilled = new SQLiteCardCatalog(output);

  const paths = fetch.mock.calls.map(([input]) => {
    assert(input instanceof URL);
    expect(input.searchParams.has('select')).toBe(false);

    return input.pathname;
  });

  const search = {
    game: CARD_GAME_MAP.ONE_PIECE,
    query: buildCatalogQuery(CARD_GAME_MAP.ONE_PIECE, 'nami romance'),
    searchBy: 'card' as const,
    languages: [],
    offset: 0,
  };

  expect(requests).toBe(2);
  expect(paths).toEqual(['/onepiece/v1/expansions', '/pokemon/v1/expansions']);
  expect(await fs.readFile(previous)).toEqual(before);
  expect(parent.setInventory(CARD_GAME_MAP.POKEMON)?.expansions).toMatchObject([{ id: 'base' }]);
  expect(parent.setInventory(CARD_GAME_MAP.POKEMON)?.expansions[0]?.providerRecord).toBeUndefined();
  expect(parent.setInventory(CARD_GAME_MAP.POKEMON)?.printings).toMatchObject([{ pricingId: 'base-1' }]);
  expect(parent.setInventory(CARD_GAME_MAP.POKEMON)?.printings[0]?.rarity).toBeUndefined();
  expect(backfilled.setInventory(CARD_GAME_MAP.ONE_PIECE)).toMatchObject({
    expansions: [{ id: 'op01', providerRecord: onePieceRecord }],
    printings: [setInventory.printings[0]],
  });
  expect(backfilled.setInventory(CARD_GAME_MAP.POKEMON)).toMatchObject({
    expansions: [{ id: 'base', providerRecord: pokemonRecord }],
    printings: [setInventory.printings[1]],
  });
  expect(backfilled.version).not.toBe(parent.version);
  expect(backfilled.search(search)).toEqual(parent.search(search));
  expect(backfilled.search(search).printings).toHaveLength(1);
  expect(() => verifyReleaseSetInventory(backfilled, true)).not.toThrow();
});

it('refreshes set records, rarity, and illustrator search in one provider pass', async () => {
  const { parent, output } = await makeFiles();

  {
    using previous = new sqlite.DatabaseSync(parent);
    previous.exec('DROP TABLE catalog_illustrator_fts');
  }

  const fetch = vi
    .fn<ScrydexFetch>()
    .mockResolvedValueOnce(catalogPage(onePieceRecord))
    .mockResolvedValueOnce(
      catalogPage({
        id: 'OP01-016',
        name: 'Nami',
        number: '16',
        printed_number: 'OP01-016',
        language_code: 'EN',
        expansion: onePieceRecord,
        rarity: 'Common',
        variants: [{ name: 'normal' }],
      }),
    )
    .mockResolvedValueOnce(catalogPage(pokemonRecord))
    .mockResolvedValueOnce(
      catalogPage({
        id: 'base-1',
        name: 'Alakazam',
        number: '1',
        printed_number: '1/102',
        language_code: 'EN',
        expansion: pokemonRecord,
        rarity: 'Rare Holo',
        artist: 'Ken Sugimori',
        variants: [{ name: 'normal' }],
      }),
    );

  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch });
  const { inventory, searchPrintings, requests } = await fetchSetInventory(client, 4);
  await writeCatalog(output, searchPrintings, parent, inventory);

  using catalog = new SQLiteCardCatalog(output);
  expect(requests).toBe(4);
  expect(catalog.setInventory(CARD_GAME_MAP.ONE_PIECE)?.expansions[0]?.providerRecord).toEqual(onePieceRecord);
  expect(catalog.setInventory(CARD_GAME_MAP.POKEMON)?.expansions[0]?.providerRecord).toEqual(pokemonRecord);
  expect(() => verifyReleaseSetInventory(catalog, true)).not.toThrow();
  expect(catalog.availableRarities(CARD_GAME_MAP.POKEMON, [])).toEqual(['Rare Holo']);
  expect(catalog.availableRarities(CARD_GAME_MAP.ONE_PIECE, [])).toEqual(['Common']);
  expect(catalog.setInventory(CARD_GAME_MAP.POKEMON)?.printings[0]?.rarity).toBe('Rare Holo');
  expect(catalog.setInventory(CARD_GAME_MAP.POKEMON)?.printings[0]?.illustrator).toBe('Ken Sugimori');
  expect(catalog.setInventory(CARD_GAME_MAP.ONE_PIECE)?.printings[0]?.rarity).toBe('Common');
  expect(catalog.supportsIllustratorSearch).toBe(true);
  expect(
    catalog.search({
      game: CARD_GAME_MAP.POKEMON,
      query: buildCatalogQuery(CARD_GAME_MAP.POKEMON, 'Ken Sugimori'),
      languages: [],
      offset: 0,
      searchBy: 'all',
    }).printings,
  ).toMatchObject([{ pricingId: 'base-1' }]);
});

it('rejects publication when the catalog has a checklist but lacks the matching expansion record', async () => {
  const { previous } = await makeChecklistFiles();

  using catalog = new SQLiteCardCatalog(previous);
  expect(() => verifyReleaseSetInventory(catalog, true)).toThrow(
    'missing a matching Scrydex record for set one_piece/op01',
  );
});

it('fails the backfill without publishing an output when Scrydex omits an existing set', async () => {
  const { previous, output } = await makeChecklistFiles();
  const before = await fs.readFile(previous);
  const providerRecords = new Map([[CARD_GAME_MAP.ONE_PIECE, new Map([['op01', onePieceRecord]])]]);

  await expect(writeCatalog(output, [], previous, { providerRecords })).rejects.toThrow(
    'Missing Scrydex record for set pokemon/base',
  );
  await expect(fs.stat(output)).rejects.toMatchObject({ code: 'ENOENT' });
  expect(await fs.readFile(previous)).toEqual(before);
});

it('rejects records whose IDs collide after normalization', async () => {
  const fetch = vi.fn<ScrydexFetch>().mockResolvedValue(catalogPage(onePieceRecord, { ...onePieceRecord, id: 'op01' }));
  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch });

  await expect(fetchSetProviderRecords(client, 2)).rejects.toThrow('Duplicate normalized set ID one_piece/op01');
  expect(fetch).toHaveBeenCalledOnce();
});

it('shares the metadata backfill request limit across games', async () => {
  const fetch = vi.fn<ScrydexFetch>().mockResolvedValue(catalogPage(onePieceRecord));
  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch });

  await expect(fetchSetProviderRecords(client, 1)).rejects.toThrow('Catalog request budget exhausted');
  expect(fetch).toHaveBeenCalledOnce();
});

it('stops after the allotted targeted metadata request and leaves the parent unchanged', async () => {
  const { parent } = await makeFiles();
  const previous = await fs.readFile(parent);
  const fetch = vi.fn<ScrydexFetch>().mockResolvedValue(Response.json({ totalCount: 125, data: [{ id: 'OP01-016' }] }));
  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch });

  await expect(
    fetchCatalogDelta({
      parent,
      game: CARD_GAME_MAP.ONE_PIECE,
      cards: [],
      expansions: ['PRB01'],
      budget: 1,
      local: [],
      client,
    }),
  ).rejects.toThrow('Catalog request budget exhausted');

  expect(fetch).toHaveBeenCalledOnce();

  const address = fetch.mock.calls[0]?.[0];
  assert(address instanceof URL);

  expect(address.searchParams.get('q')).toBe('printings:PRB01');
  expect(address.searchParams.has('include')).toBe(false);
  expect(await fs.readFile(parent)).toEqual(previous);
});

it('rejects a corrupt catalog file before search can use it', async () => {
  const { output } = await makeFiles();
  await fs.writeFile(output, 'this file is not SQLite');

  expect(() => new SQLiteCardCatalog(output)).toThrow('Could not verify SQLite card catalog');
});

it('adds a scoped One Piece reprint to search and checklists with the same card page', async () => {
  const { parent, output } = await makeFiles();

  const fetch = vi
    .fn<ScrydexFetch>()
    .mockResolvedValueOnce(
      Response.json({
        totalCount: 1,
        data: [
          {
            id: 'OP01-016',
            name: 'Nami',
            number: '16',
            printed_number: 'OP01-016',
            language_code: 'EN',
            expansion: { id: 'OP01', name: 'Romance Dawn' },
            variants: [
              { name: 'normal', printings: ['OP01'] },
              { name: 'foil', printings: ['PRB01'] },
            ],
          },
        ],
      }),
    )
    .mockResolvedValueOnce(Response.json({ totalCount: 1, data: [{ id: 'PRB01', name: 'Premium Booster' }] }));

  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch });

  const delta = await fetchCatalogDelta({
    parent,
    game: CARD_GAME_MAP.ONE_PIECE,
    cards: [],
    expansions: ['PRB01'],
    budget: 2,
    local: [],
    client,
  });

  expect(delta.requests).toBe(2);
  expect(delta.rows).toMatchObject([{ setKey: 'prb01', setName: 'Premium Booster' }]);
  assert(delta.scopedInventory != null);
  await writeCatalog(output, delta.rows, parent, { scopedInventory: delta.scopedInventory });

  using catalog = new SQLiteCardCatalog(output);
  expect(catalog.setInventory(CARD_GAME_MAP.ONE_PIECE)).toMatchObject({
    expansions: [{ id: 'prb01', providerRecord: { id: 'PRB01' } }],
    printings: [{ setId: 'prb01', number: 'OP01-016', name: 'Nami' }],
  });

  expect(
    catalog.search({
      game: CARD_GAME_MAP.ONE_PIECE,
      query: buildCatalogQuery(CARD_GAME_MAP.ONE_PIECE, 'nami romance'),
      searchBy: 'card',
      languages: [],
      offset: 0,
    }).printings,
  ).toEqual([{ pricingId: 'OP01-016', providerId: 'OP01-016', setName: 'Romance Dawn' }]);
});

it('reuses the stored expansion record when refreshing a checklist', async () => {
  const { parent, output } = await makeFiles();
  const previous = path.join(path.dirname(parent), 'previous.sqlite');

  await writeCatalog(previous, [], parent, {
    ...setInventory,
    expansions: [
      { game: CARD_GAME_MAP.ONE_PIECE, id: 'op01', name: 'Romance Dawn', aliases: [], providerRecord: onePieceRecord },
      { game: CARD_GAME_MAP.POKEMON, id: 'base', name: 'Base Set', aliases: [] },
    ],
  });

  const fetch = vi.fn<ScrydexFetch>().mockResolvedValue(
    catalogPage({
      id: 'OP01-017',
      name: 'Nico Robin',
      number: '17',
      printed_number: 'OP01-017',
      language_code: 'EN',
      expansion: onePieceRecord,
      variants: [{ name: 'normal', printings: ['OP01'] }],
    }),
  );

  const delta = await fetchCatalogDelta({
    parent: previous,
    game: CARD_GAME_MAP.ONE_PIECE,
    cards: [],
    expansions: ['OP01'],
    budget: 1,
    local: [],
    client: new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch }),
  });

  assert(delta.scopedInventory != null);
  await writeCatalog(output, delta.rows, previous, { scopedInventory: delta.scopedInventory });

  using catalog = new SQLiteCardCatalog(output);
  expect(delta.requests).toBe(1);
  expect(fetch).toHaveBeenCalledOnce();
  expect(catalog.setInventory(CARD_GAME_MAP.ONE_PIECE)?.printings).toMatchObject([{ name: 'Nico Robin' }]);
  expect(catalog.setInventory(CARD_GAME_MAP.POKEMON)?.printings).toMatchObject([{ name: 'Alakazam' }]);
});

it('fills missing rarity from saved values without replacing catalog data', async () => {
  const { previous, output } = await makeChecklistFiles();

  const count = await writeCatalog(output, [{ ...printing, rarity: 'Rare' }], previous, undefined, [
    { game: CARD_GAME_MAP.ONE_PIECE, pricingId: 'OP01-016', rarity: 'Common' },
    { game: CARD_GAME_MAP.POKEMON, pricingId: 'OP01-016', rarity: 'Uncommon' },
    { game: CARD_GAME_MAP.POKEMON, pricingId: 'unknown', rarity: 'Ultra Rare' },
  ]);

  using catalog = new SQLiteCardCatalog(output);
  expect(count).toBe(1);
  expect(catalog.availableRarities(CARD_GAME_MAP.ONE_PIECE, [])).toEqual(['Rare']);
  expect(catalog.availableRarities(CARD_GAME_MAP.POKEMON, [])).toEqual(['Uncommon']);
  expect(catalog.setInventory(CARD_GAME_MAP.ONE_PIECE)?.printings[0]?.rarity).toBe('Rare');
});

it('refreshes changed physical sets, skips online-only sets, and reuses discovered expansion metadata', async () => {
  const { parent, output } = await makeFiles();

  const expansions = setInventory.expansions.map(set => ({
    ...set,
    providerRecord: set.game === CARD_GAME_MAP.POKEMON ? pokemonRecord : onePieceRecord,
  }));

  await writeCatalog(output, [], parent, { ...setInventory, expansions });

  const updated = { ...pokemonRecord, total: 103 };

  const pokemonCard = {
    id: 'base-1',
    name: 'Alakazam',
    number: '1',
    language_code: 'EN',
    expansion: updated,
    artist: 'Ken Sugimori',
  };

  const fetch = vi
    .fn<ScrydexFetch>()
    .mockResolvedValueOnce(catalogPage(onePieceRecord))
    .mockResolvedValueOnce(
      catalogPage({ id: 'tcgp-C1', name: 'Pocket Set', total: 217, is_online_only: true }, updated, {
        id: 'future',
        name: 'Future Set',
        total: 0,
      }),
    )
    .mockResolvedValueOnce(catalogPage(pokemonCard));

  const client = new ScrydexClient({ fetch, apiKey: 'test', teamId: 'test' });
  const archive = catalogArchive(path.join(path.dirname(parent), 'archive'));
  const result = await fetchChangedCatalogSets(output, client, 3, archive);

  expect(result.requests).toBe(3);
  expect(fetch).toHaveBeenCalledTimes(3);

  const queries = fetch.mock.calls.map(([url]) => {
    assert(url instanceof URL);

    return url.searchParams.get('q');
  });

  expect(queries).toEqual([null, null, '!expansion.id:base']);
  expect(result.inventory.expansions.map(set => set.providerRecord)).toEqual([updated]);
  expect(result.inventory.printings.map(row => row.pricingId)).toEqual(['base-1']);

  const refreshed = path.join(path.dirname(parent), 'refreshed.sqlite');
  await writeCatalog(refreshed, result.rows, output, { scopedInventory: result.inventory });
  using updatedCatalog = new SQLiteCardCatalog(refreshed);
  expect(updatedCatalog.setInventory(CARD_GAME_MAP.POKEMON)?.printings[0]?.illustrator).toBe('Ken Sugimori');
  expect(updatedCatalog.setInventory(CARD_GAME_MAP.ONE_PIECE)?.printings[0]?.pricingId).toBe('OP01-016');

  const resumed = await fetchChangedCatalogSets(output, client, 0, archive);

  expect(resumed.requests).toBe(0);
  expect(resumed.inventory).toEqual(result.inventory);
  expect(fetch).toHaveBeenCalledTimes(3);
});

it('reuses full expansion records from the previous catalog without Scrydex requests', async () => {
  const { parent, output } = await makeFiles();

  const expansions = setInventory.expansions.map(set => ({
    ...set,
    providerRecord: set.game === CARD_GAME_MAP.POKEMON ? pokemonRecord : onePieceRecord,
  }));

  await writeCatalog(output, [], parent, { ...setInventory, expansions });

  using previous = new SQLiteCardCatalog(output);
  const directory = path.join(path.dirname(parent), 'archive');
  const archive = catalogArchive(directory);

  await seedCatalogExpansions(archive, game => previous.setExpansions(game));
  await seedCatalogExpansions(archive, () => []);

  const fetch = vi.fn<ScrydexFetch>();
  const result = await fetchSetProviderRecords(new ScrydexClient({ fetch }), 0, archive);

  expect(result.requests).toBe(0);
  expect(fetch).not.toHaveBeenCalled();
  expect(result.providerRecords.get(CARD_GAME_MAP.POKEMON)?.get('base')).toEqual(pokemonRecord);
  expect(result.providerRecords.get(CARD_GAME_MAP.ONE_PIECE)?.get('op01')).toEqual(onePieceRecord);
});

it('fills cached illustrator gaps without declaring a partial index complete', async () => {
  const { previous, output } = await makeChecklistFiles();

  await writeCatalog(output, [], previous, undefined, [
    { game: CARD_GAME_MAP.POKEMON, pricingId: 'OP01-016', illustratorTokens: ['akira', 'egawa'] },
    { game: CARD_GAME_MAP.POKEMON, pricingId: 'unknown', illustratorTokens: ['ignored'] },
  ]);

  using catalog = new SQLiteCardCatalog(output);
  using db = new sqlite.DatabaseSync(output, { readOnly: true });

  expect(catalog.supportsIllustratorSearch).toBe(false);
  expect(db.prepare('SELECT tokens FROM catalog_illustrator_fts').all()).toEqual([{ tokens: 'akira egawa' }]);
});

it('resumes a partially saved full inventory under a cumulative cap and rebuilds offline', async () => {
  const { parent, output } = await makeFiles();
  const directory = path.join(path.dirname(parent), 'archive');

  const onePieceCard = {
    id: 'OP01-016',
    name: 'Nami',
    number: '16',
    language_code: 'EN',
    expansion: onePieceRecord,
    rarity: 'Common',
  };

  const pokemonCard = {
    id: 'base-1',
    name: 'Alakazam',
    number: '1',
    printed_number: '1/102',
    language_code: 'EN',
    expansion: pokemonRecord,
    artist: 'Ken Sugimori',
    rarity: 'Rare Holo',
    future_field: { values: [true, null] },
  };

  const original = vi
    .fn<ScrydexFetch>()
    .mockResolvedValueOnce(catalogPage(onePieceRecord))
    .mockResolvedValueOnce(catalogPage(onePieceCard))
    .mockResolvedValueOnce(catalogPage(pokemonRecord));

  const firstClient = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch: original });
  await expect(fetchSetInventory(firstClient, 3, catalogArchive(directory))).rejects.toThrow(
    'Catalog request budget exhausted',
  );
  expect(original).toHaveBeenCalledTimes(3);

  const resumed = vi.fn<ScrydexFetch>().mockResolvedValueOnce(catalogPage(pokemonCard));
  const resumedClient = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch: resumed });
  await expect(fetchSetInventory(resumedClient, 3, catalogArchive(directory))).rejects.toThrow(
    'Catalog archive request budget exhausted',
  );
  expect(resumed).not.toHaveBeenCalled();
  const completed = await fetchSetInventory(resumedClient, 4, catalogArchive(directory));
  expect(completed.requests).toBe(1);
  expect(resumed).toHaveBeenCalledOnce();

  const saved = await catalogArchive(directory).scope('pokemon', 'cards').read(1);
  expect(saved?.cards[0]?.future_field).toEqual(pokemonCard.future_field);

  const offline = vi.fn<ScrydexFetch>();
  const offlineClient = new ScrydexClient({ fetch: offline });
  const rebuilt = await fetchSetInventory(offlineClient, 0, catalogArchive(directory));
  expect(rebuilt.requests).toBe(0);
  expect(offline).not.toHaveBeenCalled();

  await writeCatalog(output, rebuilt.searchPrintings, undefined, rebuilt.inventory);

  using catalog = new SQLiteCardCatalog(output);
  expect(catalog.availableRarities(CARD_GAME_MAP.POKEMON, [])).toEqual(['Rare Holo']);
  expect(catalog.availableRarities(CARD_GAME_MAP.ONE_PIECE, [])).toEqual(['Common']);
  expect(catalog.supportsIllustratorSearch).toBe(true);
});

it('records a failed provider attempt against the archive cap without saving the failed page', async () => {
  const { parent } = await makeFiles();
  const directory = path.join(path.dirname(parent), 'archive');
  const failed = vi.fn<ScrydexFetch>().mockResolvedValue(new Response(null, { status: 503 }));
  const client = new ScrydexClient({ apiKey: 'test', teamId: 'test', fetch: failed });

  await expect(fetchSetInventory(client, 1, catalogArchive(directory))).rejects.toThrow(/503/);
  expect(failed).toHaveBeenCalledOnce();
  expect(await catalogArchive(directory).scope('one_piece', 'expansions').read(1)).toBeUndefined();
  await expect(fetchSetInventory(client, 1, catalogArchive(directory))).rejects.toThrow(
    'Catalog archive request budget exhausted',
  );
  expect(failed).toHaveBeenCalledOnce();
});

it('opens an opt-in TCGGraph snapshot with card search and exact aliases', async () => {
  const { parent, output } = await makeFiles();

  const nami = {
    ...printing,
    pricingId: 'op_op01_016',
    providerId: 'op_op01_016',
    language: 'en',
    names: ['nami'],
    nameTokens: ['nami'],
  };

  const pokemon = { ...printing, game: CARD_GAME_MAP.POKEMON, pricingId: 'pkm_base1_1' };

  const inventory = {
    ...setInventory,
    printings: setInventory.printings.map(entry => {
      return entry.game === nami.game
        ? { ...entry, pricingId: nami.pricingId, name: 'Nami', variantName: 'Parallel' }
        : { ...entry, pricingId: pokemon.pricingId };
    }),
  };

  await writeCatalog(output, [nami, pokemon], undefined, inventory, undefined, {
    source: PRICING_SOURCES.TCGGRAPH,
    aliases: [
      {
        game: nami.game,
        source: PRICING_SOURCES.SCRYDEX_REAL,
        sourceId: 'verified-nami',
        pricingId: nami.pricingId,
      },
      { game: nami.game, source: 'another_provider', sourceId: 'alternate-nami', pricingId: nami.pricingId },
    ],
  });

  using catalog = new SQLiteCardCatalog(output, PRICING_SOURCES.TCGGRAPH);
  expect(catalog.resolvePrintingAlias(nami.game, PRICING_SOURCES.SCRYDEX_REAL, 'verified-nami')).toBe(nami.pricingId);
  expect(catalog.resolvePrintingAlias(nami.game, PRICING_SOURCES.SCRYDEX_REAL, 'OP01-016')).toBeUndefined();
  expect(catalog.resolvePrintingAlias(nami.game, 'another_provider', 'alternate-nami')).toBe(nami.pricingId);
  expect(catalog.resolvePrintingAlias(nami.game, PRICING_SOURCES.SCRYDEX_REAL, 'alternate-nami')).toBeUndefined();
  const activeInventory = catalog.setInventory(nami.game);
  assert(activeInventory != null);

  expect(activeInventory.printings[0]).toMatchObject({
    pricingSource: PRICING_SOURCES.TCGGRAPH,
    variantName: 'Parallel',
  });
  const checklists = setChecklists(activeInventory);
  const known = { game: nami.game, pricingSource: PRICING_SOURCES.TCGGRAPH, pricingCardId: nami.pricingId };
  const old = { ...known, pricingSource: PRICING_SOURCES.SCRYDEX_REAL, pricingCardId: 'verified-nami' };
  const displayFields = { setName: 'Romance Dawn', cardNumber: 'OP01-016' };

  expect(checklists.ownership(nami.game, [{ ...displayFields, ...known }]).printings.size).toBe(1);
  expect(
    checklists.ownership(nami.game, [
      {
        ...displayFields,
        ...known,
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
      },
    ]).printings.size,
  ).toBe(0);
  expect(catalog.savedPrintingIds(nami.game, [nami.pricingId]).get(old.pricingSource)).toEqual([old.pricingCardId]);
  expect(resolvePrintingLanguages(catalog, [known, old]).get(savedPrintingKey(old) ?? '')).toBe('en');
  expect(
    catalog
      .search({
        game: nami.game,
        query: buildCatalogQuery(nami.game, 'Nami'),
        languages: ['en'],
        offset: 0,
        searchBy: 'card',
      })
      .printings.map(row => row.pricingId),
  ).toEqual([nami.pricingId]);
  expect(() => new SQLiteCardCatalog(output)).toThrow(/Could not verify SQLite card catalog/);
  expect(() => new SQLiteCardCatalog(parent, PRICING_SOURCES.TCGGRAPH)).toThrow(/Could not verify SQLite card catalog/);
});
