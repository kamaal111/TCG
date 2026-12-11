import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

import { writeCatalog } from '../../../scripts/card-catalog-file.ts';
import { catalogSetPrinting } from '../../../scripts/set-catalog-refresh.ts';
import { catalogPrintings } from '../../card-pricing/catalog-metadata.ts';
import { PRICING_SOURCES } from '../../card-pricing/types.ts';
import { printingKey } from '../../card-pricing/utils/printing-key.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card, cardConditionQuantity } from '../../db/schema/cards.ts';
import { SQLiteCardCatalog } from '../../persistence/sqlite/card-catalog.ts';
import { expectValidationIssueForField, sessionHeaders, setPreferredCurrency } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { encodeCursor } from '../../utils/pagination.ts';
import { SET_CHECKLIST_FILTER_MAP } from '../constants.ts';
import { ChecklistResponseSchema, SetListResponseSchema } from '../schemas/responses.ts';

integrationTest(
  'returns empty language-filtered owned and saved lists when printing languages are unavailable',
  async ({ app, authenticatedHeaders: headers }) => {
    const owned = await app.request('/app-api/cards?game=pokemon&languages=ja', { headers });
    expect(owned.status).toBe(200);
    expect(await owned.json()).toMatchObject({ entries: [], next_cursor: null });

    const wishlist = await app.request('/app-api/wishlist?game=pokemon&languages=ja', { headers });
    expect(wishlist.status).toBe(200);
    expect(await wishlist.json()).toMatchObject({ entries: [], next_cursor: null });
  },
);

integrationTest(
  'counts a legacy Pokémon provider ID as an owned collector slot without choosing a finish',
  async ({ createApp, db, user, authenticatedHeaders }) => {
    const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-legacy-pokemon-printing-'));
    const file = path.join(directory, 'catalog.sqlite');
    const game = 'pokemon';
    const expansion = { id: 'xy2_ja', name: 'Wild Blaze' };

    const raw = {
      id: 'xy2_ja-1',
      number: '1',
      name: 'Caterpie',
      language_code: 'JA',
      expansion,
      variants: [{ name: 'firstEdition' }, { name: 'unlimited' }],
    };

    try {
      const rows = catalogPrintings(game, PRICING_SOURCES.SCRYDEX_REAL, raw, new Map());

      const onePieceRows = catalogPrintings(
        'one_piece',
        PRICING_SOURCES.SCRYDEX_REAL,
        { id: 'OP01-016', name: 'Nami', number: '16', language_code: 'EN' },
        new Map(),
      );

      await writeCatalog(file, [...rows, ...onePieceRows], undefined, {
        expansions: [{ ...expansion, game, aliases: [] }],
        printings: rows.map(row => catalogSetPrinting(raw, row)),
      });
      using catalog = new SQLiteCardCatalog(file);
      const app = createApp({ cardCatalog: catalog });
      const id = crypto.randomUUID();
      await db.insert(card).values({
        id,
        userId: user.userId,
        game,
        name: raw.name,
        setName: expansion.name,
        cardNumber: raw.number,
        pricingCardId: raw.id,
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
      });
      await db.insert(cardConditionQuantity).values({ cardId: id, condition: 'near_mint', quantity: 1 });

      const route = '/app-api/sets/pokemon/xy2_ja/cards';
      const slots = await app.request(route, { headers: authenticatedHeaders });
      expect(slots.status).toBe(200);
      expect(ChecklistResponseSchema.parse(await slots.json()).entries).toMatchObject([{ number: '1', owned: true }]);

      const printings = await app.request(`${route}?view=printings`, { headers: authenticatedHeaders });
      expect(printings.status).toBe(200);
      expect(ChecklistResponseSchema.parse(await printings.json()).entries).toMatchObject([
        { variant_name: 'firstedition', owned: false },
        { variant_name: 'unlimited', owned: false },
      ]);
    } finally {
      await fs.rm(directory, { recursive: true, force: true });
    }
  },
);

integrationTest(
  'sorts filtered checklist printings before paging and keeps collector-number order available',
  async ({ createApp, db, pricingClient, authenticatedHeaders: headers }) => {
    const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-sorted-set-test-'));
    const file = path.join(directory, 'catalog.sqlite');

    try {
      const expansion = { game: 'pokemon', id: 'base1', name: 'Base Set', aliases: [] } as const;

      const printings = ['Bulbasaur', 'Charmander', 'Squirtle', ...Array<string>(29).fill('Oddish')].map(
        (name, index) => ({
          game: expansion.game,
          setId: expansion.id,
          pricingId: `base1-${index + 1}`,
          number: String(index + 1),
          printedNumber: String(index + 1),
          name,
          rarity: 'Common',
        }),
      );

      const searchPrintings = [
        ...catalogPrintings(
          'pokemon',
          PRICING_SOURCES.SCRYDEX_REAL,
          {
            id: 'base1-1',
            name: 'Bulbasaur',
            number: '1',
            language_code: 'EN',
            expansion: { id: 'base1', name: 'Base Set' },
          },
          new Map(),
        ),
        ...catalogPrintings(
          'one_piece',
          PRICING_SOURCES.SCRYDEX_REAL,
          {
            id: 'OP01-016',
            name: 'Nami',
            number: '16',
            language_code: 'EN',
            expansion: { id: 'OP01', name: 'Romance Dawn' },
          },
          new Map(),
        ),
      ];

      await writeCatalog(file, searchPrintings, undefined, { expansions: [{ ...expansion, aliases: [] }], printings });
      using catalog = new SQLiteCardCatalog(file);
      const app = createApp({ cardCatalog: catalog, pricingClient });
      await setPreferredCurrency(app, headers, 'USD');
      await db.insert(cardPrice).values([
        {
          game: expansion.game,
          pricingSource: pricingClient.source,
          pricingCardId: 'base1-1',
          cardNumber: '1',
          name: 'Bulbasaur',
          pricedOn: '2026-01-01',
          prices: { market: { condition: 'near_mint', currency: 'USD', market: 8 } },
        },
        {
          game: expansion.game,
          pricingSource: pricingClient.source,
          pricingCardId: 'base1-3',
          cardNumber: '3',
          name: 'Squirtle',
          pricedOn: '2026-01-01',
          prices: { market: { condition: 'near_mint', currency: 'USD', market: 3 } },
        },
      ]);
      const lookup = vi.spyOn(pricingClient, 'getCardById');
      const route = '/app-api/sets/pokemon/base1/cards?filter=missing&rarity=Common';

      const list = async (extra: string) => {
        const response = await app.request(`${route}&${extra}`, { headers });
        expect(response.status).toBe(200);

        return ChecklistResponseSchema.parse(await response.json());
      };

      for (const [sort, head] of [
        ['price_asc', ['Squirtle', 'Bulbasaur']],
        ['price_desc', ['Bulbasaur', 'Squirtle']],
        ['name_asc', ['Bulbasaur', 'Charmander', 'Oddish']],
        ['name_desc', ['Squirtle', 'Oddish', 'Oddish']],
      ] as const) {
        const first = await list(`sort=${sort}`);
        assert(first.next_cursor);
        const last = await list(`sort=${sort}&cursor=${first.next_cursor}`);
        expect(first.entries.slice(0, head.length).map(entry => entry.name)).toEqual(head);
        expect(new Set([...first.entries, ...last.entries].map(entry => entry.number)).size).toBe(32);
        expect(last.next_cursor).toBeNull();

        const different = await app.request(
          `${route}&sort=${sort === 'name_asc' ? 'price_asc' : 'name_asc'}&cursor=${first.next_cursor}`,
          { headers },
        );

        expect(different.status).toBe(400);
      }

      const ascending = await list('sort=collector_number_asc');
      expect(ascending.entries.slice(0, 3).map(entry => entry.number)).toEqual(['1', '2', '3']);
      assert(ascending.next_cursor);
      expect(
        (await list(`sort=collector_number_asc&cursor=${ascending.next_cursor}`)).entries.map(entry => entry.number),
      ).toEqual(['31', '32']);
      const descending = await list('sort=collector_number_desc');
      expect(descending.entries.slice(0, 3).map(entry => entry.number)).toEqual(['32', '31', '30']);
      expect(descending).toEqual(await list('order=desc'));
      expect((await list('sort=name_desc&query=oddish')).entries).toHaveLength(29);

      for (const invalid of ['sort=name_asc&order=asc', 'sort=name_asc&sort=name_asc', 'sort=unknown']) {
        const response = await app.request(`${route}&${invalid}`, { headers });
        await expectValidationIssueForField(response, 'sort');
      }

      expect(lookup).not.toHaveBeenCalled();
    } finally {
      await fs.rm(directory, { recursive: true, force: true });
    }
  },
);

integrationTest(
  'lists catalog sets and paginates filtered ownership for the current account',
  async ({ createApp, createUser, user, db, authenticatedHeaders }) => {
    const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-set-test-'));
    const file = path.join(directory, 'catalog.sqlite');

    try {
      const searchPrintings = [
        ...catalogPrintings(
          'pokemon',
          PRICING_SOURCES.SCRYDEX_REAL,
          {
            id: 'me2pt5-1',
            name: 'Oddish',
            number: '1',
            language_code: 'EN',
            expansion: { id: 'me2pt5', name: 'Ascended Heroes' },
          },
          new Map(),
        ),
        ...catalogPrintings(
          'one_piece',
          PRICING_SOURCES.SCRYDEX_REAL,
          {
            id: 'OP01-016',
            name: 'Nami',
            number: '16',
            language_code: 'EN',
            expansion: { id: 'OP01', name: 'Romance Dawn' },
          },
          new Map(),
        ),
      ];

      const expansions = [
        { game: 'pokemon' as const, id: 'me2pt5', name: 'Ascended Heroes', aliases: [], code: 'ASC', language: 'en' },
        { game: 'pokemon' as const, id: 'promo', name: 'Single Promo', aliases: [], language: 'ja' },
        ...Array.from({ length: 30 }, (_, index) => ({
          game: 'pokemon' as const,
          id: `test-${index}`,
          name: `Test Set ${index}`,
          aliases: [],
        })),
        { game: 'one_piece' as const, id: 'op01', name: 'Romance Dawn', aliases: [] },
        { game: 'one_piece' as const, id: 'prb01', name: 'The Best', aliases: [] },
      ];

      const printings = Array.from({ length: 32 }, (_, index) => {
        const number = String(index + 1);

        return {
          game: 'pokemon' as const,
          setId: 'me2pt5',
          pricingId: `me2pt5-${number}`,
          name: 'Oddish',
          rarity: index === 31 ? 'Secret Rare' : 'Common',
          illustrator: index === 31 ? 'Mitsuhiro Arita' : 'Ken Sugimori',
          number: index === 31 ? '032/030' : number,
          printedNumber: `${number}/30`,
        };
      });

      const reprints = ['op01', 'prb01'].map(setId => ({
        game: 'one_piece' as const,
        setId,
        pricingId: 'OP01-016',
        name: 'Nami',
        number: 'OP01-016',
        printedNumber: 'OP01-016',
      }));

      const extra = [
        {
          game: 'pokemon' as const,
          setId: 'me2pt5',
          pricingId: 'me2pt5-5:reverse',
          name: 'Oddish',
          illustrator: 'Yuka Morii',
          rarity: 'Rare',
          number: '5',
          printedNumber: '5/30',
        },
        {
          game: 'pokemon' as const,
          setId: 'promo',
          pricingId: 'promo-1',
          name: 'Promo',
          illustrator: 'Naoki Saito',
          number: '1',
          printedNumber: '1',
        },
        {
          game: 'one_piece' as const,
          setId: 'prb01',
          pricingId: 'OP01-017:altart',
          name: 'Alt-art Nami',
          number: 'OP01-017',
          printedNumber: 'OP01-017',
        },
      ];

      await writeCatalog(file, searchPrintings, undefined, {
        expansions,
        printings: [...printings, ...reprints, ...extra],
      });
      using catalog = new SQLiteCardCatalog(file);
      const app = createApp({ cardCatalog: catalog });
      const other = await createUser({});

      const add = async (
        userId: string,
        game: 'pokemon' | 'one_piece',
        number: string,
        pricingCardId: string | null,
      ) => {
        const id = crypto.randomUUID();
        await db.insert(card).values({
          id,
          userId,
          game,
          name: game === 'pokemon' ? 'Oddish' : 'Nami',
          setName: game === 'pokemon' ? 'Ascended Heroes' : 'Romance Dawn',
          cardNumber: number,
          pricingCardId,
          pricingSource: pricingCardId != null ? PRICING_SOURCES.SCRYDEX_REAL : null,
        });
        await db.insert(cardConditionQuantity).values({ cardId: id, condition: 'near_mint', quantity: 1 });
      };

      await add(user.userId, 'pokemon', '001/030', null);
      await add(user.userId, 'pokemon', '1/30', 'me2pt5-1');
      await add(user.userId, 'one_piece', 'OP01-016', 'OP01-016');
      await add(user.userId, 'one_piece', 'OP01-017', 'OP01-017:altart');

      const request = (route: string) => app.request(route, { headers: authenticatedHeaders });

      const pokemonSets = '/app-api/sets?game=pokemon';
      const japanese = await request(`${pokemonSets}&languages=JA,ja`);
      expect(japanese.status).toBe(200);
      expect(await japanese.json()).toMatchObject({
        entries: [{ id: 'promo', language: 'ja' }],
        next_cursor: null,
      });

      const englishOwned = await request('/app-api/cards?game=pokemon&languages=en');
      expect(englishOwned.status).toBe(200);
      expect(await englishOwned.json()).toMatchObject({
        entries: [{ name: 'Oddish', language: 'en' }],
        next_cursor: null,
      });

      const [price] = await db
        .insert(cardPrice)
        .values({
          pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
          game: 'pokemon',
          pricingCardId: 'me2pt5-1',
          name: 'Oddish',
          cardNumber: '1',
          prices: { setName: 'Ascended Heroes' },
          pricedOn: '2026-01-30',
        })
        .returning();

      assert(price);

      const saved = await app.request('/app-api/wishlist', {
        headers: authenticatedHeaders,
        method: 'POST',
        body: JSON.stringify({ priced_card_id: price.id }),
      });

      expect(saved.status).toBe(204);

      const englishWishlist = await request('/app-api/wishlist?game=pokemon&languages=en');
      expect(englishWishlist.status).toBe(200);
      expect(await englishWishlist.json()).toMatchObject({
        entries: [{ name: 'Oddish', language: 'en' }],
        next_cursor: null,
      });
      const japaneseWishlist = await request('/app-api/wishlist?game=pokemon&languages=ja');
      expect(japaneseWishlist.status).toBe(200);
      expect(await japaneseWishlist.json()).toMatchObject({ entries: [], next_cursor: null });

      const invalid = await request('/app-api/sets?game=one_piece&languages=ja');
      expect(invalid.status).toBe(400);
      expect(await invalid.json()).toMatchObject({ code: 'INVALID_PAYLOAD' });

      const ascended = `${pokemonSets}&query=ascended`;
      const list = await request(`${ascended}&section=in_progress`);

      expect(list.status).toBe(200);
      expect(await list.json()).toEqual({
        entries: [expect.objectContaining({ id: 'me2pt5', collected: 1, total: 32 })],
        next_cursor: null,
      });

      const otherSets = await request(`${ascended}&section=all`);
      expect(otherSets.status).toBe(200);
      expect(await otherSets.json()).toEqual({ entries: [], next_cursor: null });
      const otherAccount = await app.request(ascended, { headers: sessionHeaders(other.sessionToken) });
      expect(otherAccount.status).toBe(200);
      expect(await otherAccount.json()).toMatchObject({
        entries: [{ id: 'me2pt5', collected: 0, total: 32 }],
        next_cursor: null,
      });

      const firstSetPage = await request(pokemonSets);
      expect(firstSetPage.status).toBe(200);
      const firstSetBody = await firstSetPage.json();
      const untouched = ['promo', ...Array.from({ length: 30 }, (_, index) => `test-${index}`).sort()];
      expect(firstSetBody.entries.map((entry: { id: string }) => entry.id)).toEqual(untouched.slice(0, 30));
      expect(firstSetBody.next_cursor).toEqual(expect.any(String));
      const setCursor = encodeURIComponent(firstSetBody.next_cursor);
      const lastSetPage = await request(`${pokemonSets}&section=all&cursor=${setCursor}`);
      expect(lastSetPage.status).toBe(200);
      expect(await lastSetPage.json()).toMatchObject({ entries: [{ id: 'test-9' }], next_cursor: null });

      const wrongSection = await request(`${pokemonSets}&section=in_progress&cursor=${setCursor}`);
      expect(wrongSection.status).toBe(400);
      expect(await wrongSection.json()).toMatchObject({ code: 'INVALID_PAYLOAD' });
      const oldScope = JSON.stringify(['sets', catalog.version, 'pokemon', '', 'all']);
      const oldCursor = encodeCursor({ scope: oldScope, index: 29 });
      const oldPage = await request(`${pokemonSets}&cursor=${oldCursor}`);
      expect(oldPage.status).toBe(400);
      expect(await oldPage.json()).toMatchObject({ code: 'INVALID_PAYLOAD' });

      const sortedSets = `${pokemonSets}&section=all_sets&view=printings`;

      const orders = [
        { sort: 'owned_count_asc', opposite: 'owned_count_desc', ids: [...untouched, 'me2pt5'] },
        { sort: 'owned_count_desc', opposite: 'owned_count_asc', ids: ['me2pt5', ...untouched] },
      ];

      const sortedCursors = new Map<string, string>();

      for (const { sort, opposite, ids } of orders) {
        const sortedRoute = `${sortedSets}&sort=${sort}`;
        const firstResponse = await request(sortedRoute);
        expect(firstResponse.status).toBe(200);
        const first = SetListResponseSchema.parse(await firstResponse.json());
        assert(first.next_cursor);
        const cursor = encodeURIComponent(first.next_cursor);
        sortedCursors.set(sort, cursor);
        const finalResponse = await request(`${sortedRoute}&cursor=${cursor}`);
        expect(finalResponse.status).toBe(200);
        const final = SetListResponseSchema.parse(await finalResponse.json());
        const entries = [...first.entries, ...final.entries];
        expect(first.entries).toHaveLength(30);
        expect(entries.map(entry => entry.id)).toEqual(ids);
        expect(entries.find(entry => entry.id === 'me2pt5')?.collected).toBe(1);
        expect(final.next_cursor).toBeNull();
        await expectValidationIssueForField(await request(`${sortedSets}&sort=${opposite}&cursor=${cursor}`), 'cursor');
        await expectValidationIssueForField(
          await request(`${pokemonSets}&section=in_progress&view=printings&sort=${sort}&cursor=${cursor}`),
          'cursor',
        );
      }

      await expectValidationIssueForField(await request(`${sortedSets}&sort=price_asc`), 'sort');
      await expectValidationIssueForField(
        await request(`${sortedSets}&sort=owned_count_asc&sort=owned_count_desc`),
        'sort',
      );
      const searched = await request(`${sortedSets}&sort=owned_count_desc&query=asc`);
      expect(searched.status).toBe(200);
      expect(await searched.json()).toMatchObject({ entries: [{ id: 'me2pt5', collected: 1 }], next_cursor: null });

      const otherSorted = await app.request(`${sortedSets}&sort=owned_count_desc&query=asc`, {
        headers: sessionHeaders(other.sessionToken),
      });

      expect(otherSorted.status).toBe(200);
      expect(await otherSorted.json()).toMatchObject({ entries: [{ id: 'me2pt5', collected: 0 }], next_cursor: null });

      await add(other.userId, 'pokemon', '2/30', 'me2pt5-2');
      const route = '/app-api/sets/pokemon/me2pt5/cards';
      const missing = await request(`${route}?filter=${SET_CHECKLIST_FILTER_MAP.MISSING}`);
      expect(missing.status).toBe(200);
      const first = await missing.json();
      expect(first.entries).toHaveLength(30);
      expect(first.available_rarities).toEqual(['Common', 'Rare', 'Secret Rare']);
      expect(first.entries[0]).toMatchObject({ number: '2', owned: false });
      expect(first.entries[29]).toMatchObject({ number: '31' });
      expect(first.set).toMatchObject({ collected: 1, total: 32 });
      const cursor = encodeURIComponent(first.next_cursor);
      const last = await request(`${route}?filter=${SET_CHECKLIST_FILTER_MAP.MISSING}&cursor=${cursor}`);
      expect(await last.json()).toMatchObject({ entries: [{ number: '32' }], next_cursor: null });
      expect((await request(`${route}?filter=${SET_CHECKLIST_FILTER_MAP.OWNED}&cursor=${cursor}`)).status).toBe(400);

      const descending = await request(`${route}?filter=missing&order=desc`);
      expect(descending.status).toBe(200);
      const descendingPage = await descending.json();
      expect(descendingPage.entries.map((entry: { number: string }) => entry.number)).toEqual(
        Array.from({ length: 30 }, (_, index) => String(32 - index)),
      );
      expect(descendingPage.next_cursor).toEqual(expect.any(String));
      const descendingCursor = encodeURIComponent(descendingPage.next_cursor);
      const descendingLast = await request(`${route}?filter=missing&order=desc&cursor=${descendingCursor}`);
      expect(descendingLast.status).toBe(200);
      expect(await descendingLast.json()).toMatchObject({ entries: [{ number: '2' }], next_cursor: null });
      expect((await request(`${route}?filter=missing&order=asc&cursor=${descendingCursor}`)).status).toBe(400);
      expect((await request(`${route}?order=price`)).status).toBe(400);
      expect((await request(`${route}?rarity=%20`)).status).toBe(400);
      const rare = await request(`${route}?filter=missing&order=desc&rarity=Secret%20Rare`);
      expect(rare.status).toBe(200);
      expect(await rare.json()).toMatchObject({
        entries: [{ number: '32' }],
        next_cursor: null,
        available_rarities: ['Common', 'Rare', 'Secret Rare'],
      });
      expect((await request(`${route}?filter=missing&rarity=Common&cursor=${cursor}`)).status).toBe(400);
      const explicit = await request(`${route}?filter=missing&order=asc&cursor=${cursor}`);
      expect(await explicit.json()).toMatchObject({ entries: [{ number: '32' }], next_cursor: null });

      const checklist = await request(route);
      const checklistPage = await checklist.json();
      expect(checklistPage.next_cursor).toEqual(expect.any(String));
      const checklistCursor = encodeURIComponent(checklistPage.next_cursor);
      expect((await request(`/app-api/sets?game=pokemon&query=me2pt5&cursor=${checklistCursor}`)).status).toBe(400);

      const byName = await request(`${route}?query=%20%20ODDISH%20%20&order=desc`);
      expect(byName.status).toBe(200);
      const matches = await byName.json();
      expect(matches.entries.map((entry: { number: string }) => entry.number)).toEqual(
        Array.from({ length: 30 }, (_, index) => String(32 - index)),
      );
      expect(matches.next_cursor).toEqual(expect.any(String));
      const matchCursor = encodeURIComponent(matches.next_cursor);
      const remaining = await request(`${route}?query=oddish&order=desc&cursor=${matchCursor}`);
      expect(remaining.status).toBe(200);
      expect(await remaining.json()).toMatchObject({ entries: [{ number: '2' }, { number: '1' }], next_cursor: null });
      expect((await request(`${route}?query=pikachu&order=desc&cursor=${matchCursor}`)).status).toBe(400);

      const byNumber = await request(`${route}?query=32%2F30&filter=missing&rarity=Secret%20Rare`);
      expect(byNumber.status).toBe(200);
      expect(await byNumber.json()).toMatchObject({
        entries: [{ number: '32', printed_number: '32/30', owned: false }],
        next_cursor: null,
        available_rarities: ['Common', 'Rare', 'Secret Rare'],
        set: { collected: 1, total: 32 },
      });
      const byShorthand = await request(`${route}?query=32.30&filter=missing&rarity=Secret%20Rare`);
      expect(byShorthand.status).toBe(200);
      expect(await byShorthand.json()).toMatchObject({
        entries: [{ number: '32', printed_number: '32/30', owned: false }],
        next_cursor: null,
      });
      const byMarkedNumber = await request(`${route}?${new URLSearchParams({ query: 'Oddish №032' })}`);
      expect(byMarkedNumber.status).toBe(200);
      expect(await byMarkedNumber.json()).toMatchObject({
        entries: [{ number: '32', printed_number: '32/30' }],
        next_cursor: null,
      });
      const wrongName = await request(`${route}?${new URLSearchParams({ query: 'Pikachu #32' })}`);
      expect(wrongName.status).toBe(200);
      expect(await wrongName.json()).toMatchObject({ entries: [], next_cursor: null });
      const blank = await request(`${route}?query=%20&cursor=${checklistCursor}`);
      expect(blank.status).toBe(200);
      expect(await blank.json()).toMatchObject({ entries: [{ number: '31' }, { number: '32' }], next_cursor: null });
      expect((await request(`${route}?query=${'a'.repeat(201)}`)).status).toBe(400);

      const byIllustrator = await request(`${route}?query=ARITA&filter=missing`);
      expect(byIllustrator.status).toBe(200);
      expect(await byIllustrator.json()).toMatchObject({
        entries: [{ number: '32', owned: false }],
        available_illustrators: ['Ken Sugimori', 'Mitsuhiro Arita', 'Yuka Morii'],
        next_cursor: null,
        set: { collected: 1, total: 32 },
      });

      const credits = 'illustrator=ken%20sugimori&illustrator=Mitsuhiro%20Arita';
      const selected = await request(`${route}?filter=missing&${credits}`);
      expect(selected.status).toBe(200);
      const selectedPage = ChecklistResponseSchema.parse(await selected.json());
      expect(selectedPage.entries).toHaveLength(30);
      assert(selectedPage.next_cursor);
      const selectedCursor = encodeURIComponent(selectedPage.next_cursor);
      const next = await request(`${route}?filter=missing&${credits}&cursor=${selectedCursor}`);
      expect(await next.json()).toMatchObject({ entries: [{ number: '32' }], next_cursor: null });
      await expectValidationIssueForField(
        await request(`${route}?filter=missing&illustrator=Yuka%20Morii&cursor=${selectedCursor}`),
        'cursor',
      );
      await expectValidationIssueForField(await request(`${route}?illustrator=%20`), 'illustrator');
      await expectValidationIssueForField(
        await request('/app-api/sets/one_piece/op01/cards?illustrator=Ken%20Sugimori'),
        'illustrator',
      );

      for (const view of ['', '&view=printings']) {
        const variant = `${route}?filter=missing&illustrator=Yuka%20Morii&query=morii${view}`;
        expect(await (await request(`${variant}&rarity=Rare`)).json()).toMatchObject({
          entries: [{ number: '5' }],
          next_cursor: null,
        });
        expect(await (await request(`${variant}&rarity=Common`)).json()).toMatchObject({ entries: [] });
      }

      const theBest = await request('/app-api/sets/one_piece/prb01/cards?query=op01-017');
      expect(theBest.status).toBe(200);
      expect(await theBest.json()).toMatchObject({ entries: [{ number: 'OP01-017' }], next_cursor: null });
      const romanceDawn = await request('/app-api/sets/one_piece/op01/cards?query=op01-017');
      expect(romanceDawn.status).toBe(200);
      expect(await romanceDawn.json()).toMatchObject({ entries: [], next_cursor: null });

      const otherOwned = await app.request(`${route}?filter=${SET_CHECKLIST_FILTER_MAP.OWNED}`, {
        headers: sessionHeaders(other.sessionToken),
      });

      expect(await otherOwned.json()).toMatchObject({ entries: [{ number: '2', owned: true }] });
      const onePiece = await request('/app-api/sets?game=one_piece&section=in_progress');
      expect(onePiece.status).toBe(200);
      expect(await onePiece.json()).toMatchObject({
        entries: [
          { id: 'op01', collected: 1, total: 1 },
          { id: 'prb01', collected: 2, total: 2 },
        ],
      });

      const sortedOwned = await request(
        '/app-api/sets?game=one_piece&section=in_progress&view=printings&sort=owned_count_desc',
      );

      expect(sortedOwned.status).toBe(200);
      expect(await sortedOwned.json()).toMatchObject({
        entries: [
          { id: 'prb01', collected: 2, total: 2 },
          { id: 'op01', collected: 1, total: 1 },
        ],
        next_cursor: null,
      });

      const promo = `/app-api/sets/pokemon/promo/cards?filter=${SET_CHECKLIST_FILTER_MAP.MISSING}`;
      const promoList = `${pokemonSets}&query=promo`;
      expect(await (await request(promoList)).json()).toMatchObject({
        entries: [{ id: 'promo', collected: 0, total: 1 }],
        next_cursor: null,
      });
      expect(await (await request(promo)).json()).toMatchObject({
        entries: [{ number: '1', owned: false }],
        set: { collected: 0, total: 1 },
      });
      await add(user.userId, 'pokemon', '1', 'promo-1');
      const staleCursor = sortedCursors.get('owned_count_asc');
      assert(staleCursor);
      await expectValidationIssueForField(
        await request(`${sortedSets}&sort=owned_count_asc&cursor=${staleCursor}`),
        'cursor',
      );
      expect(await (await request(promo)).json()).toMatchObject({ entries: [], set: { collected: 1, total: 1 } });
      expect(await (await request(promoList)).json()).toEqual({ entries: [], next_cursor: null });
      expect(await (await request(`${promoList}&section=in_progress`)).json()).toMatchObject({
        entries: [{ id: 'promo', collected: 1, total: 1 }],
        next_cursor: null,
      });
      expect((await app.request(route)).status).toBe(401);
      expect((await request('/app-api/sets/pokemon/unknown/cards')).status).toBe(404);
    } finally {
      await fs.rm(directory, { recursive: true, force: true });
    }
  },
);

integrationTest(
  'tracks each set printing through progress, filters, pagination, and detail',
  async ({ createApp, createUser, user, db, authenticatedHeaders }) => {
    const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-set-printings-'));
    const file = path.join(directory, 'catalog.sqlite');
    const game = 'one_piece';
    const number = 'OP09-093';
    const alternate = 'OP09-093|variant|mangaaltart';
    const base = { game, number, name: 'Marshall.D.Teach', printedNumber: number, pricingId: number } as const;
    const variant = { ...base, pricingId: alternate, rarity: 'Super Rare' };
    const source = PRICING_SOURCES.SCRYDEX_REAL;

    const key = (pricingCardId: string) => {
      return printingKey({ game, pricingSource: source, pricingCardId });
    };

    try {
      const searchPrintings = [
        ...catalogPrintings(
          game,
          source,
          {
            id: number,
            name: base.name,
            number,
            language_code: 'EN',
            expansion: { id: 'OP09', name: 'Emperors in the New World' },
          },
          new Map(),
        ),
        ...catalogPrintings(
          'pokemon',
          source,
          {
            id: 'base1-1',
            name: 'Alakazam',
            number: '1',
            language_code: 'EN',
            expansion: { id: 'base1', name: 'Base Set' },
          },
          new Map(),
        ),
      ];

      await writeCatalog(file, searchPrintings, undefined, {
        expansions: [
          { game, id: 'op09', name: 'Emperors in the New World', aliases: [] },
          { game, id: 'prb01', name: 'The Best', aliases: [] },
          { game, id: 'promo', name: 'Single Promo', aliases: [] },
        ],
        printings: [
          { ...base, setId: 'op09' },
          { ...variant, setId: 'op09' },
          { ...base, setId: 'prb01' },
          { ...variant, setId: 'prb01' },
          { ...base, setId: 'promo', pricingId: 'promo-1' },
          ...Array.from({ length: 29 }, (_, index) => {
            const filler = `OP09-${String(index + 1).padStart(3, '0')}`;

            return {
              ...base,
              setId: 'prb01',
              name: 'Filler',
              number: filler,
              printedNumber: filler,
              pricingId: filler,
            };
          }),
        ],
      });
      using catalog = new SQLiteCardCatalog(file);
      const app = createApp({ cardCatalog: catalog });
      const other = await createUser({});

      const add = async (userId: string, setName: string, pricingCardId: string | null) => {
        const id = crypto.randomUUID();
        await db.insert(card).values({
          id,
          userId,
          game,
          name: base.name,
          setName,
          cardNumber: number,
          pricingCardId,
          pricingSource: pricingCardId != null ? source : null,
        });
        await db.insert(cardConditionQuantity).values({ cardId: id, condition: 'near_mint', quantity: 2 });
      };

      const request = (route: string) => app.request(route, { headers: authenticatedHeaders });

      const page = async (route: string) => {
        const response = await request(route);
        expect(response.status).toBe(200);

        return response.json();
      };

      const route = '/app-api/sets/one_piece/op09/cards';
      const all = `${route}?view=printings`;
      const printingSets = '/app-api/sets?game=one_piece&view=printings';
      const setList = `${printingSets}&section=in_progress`;
      const baseEntry = { number, printing_key: key(number), owned: true, variant_name: 'standard' };
      const variantEntry = { number, printing_key: key(alternate), owned: false, variant_name: 'mangaaltart' };

      await add(user.userId, 'Emperors in the New World', null);
      await add(user.userId, 'Single Promo', null);
      await add(other.userId, 'Emperors in the New World', alternate);
      expect(await page(all)).toMatchObject({
        entries: [{ ...baseEntry, owned: false }, variantEntry],
        set: { collected: 0, total: 2 },
      });
      expect(await page('/app-api/sets/one_piece/promo/cards?view=printings')).toMatchObject({
        entries: [{ printing_key: key('promo-1'), owned: true }],
        set: { collected: 1, total: 1 },
      });
      expect(await page(`${printingSets}&section=all`)).toMatchObject({
        entries: [
          { id: 'op09', collected: 0, total: 2 },
          { id: 'prb01', collected: 0, total: 31 },
        ],
        next_cursor: null,
      });
      expect(await page('/app-api/sets?game=one_piece&section=in_progress')).toMatchObject({
        entries: [
          { id: 'op09', collected: 1, total: 1 },
          { id: 'promo', collected: 1, total: 1 },
        ],
        next_cursor: null,
      });

      await add(user.userId, 'Emperors in the New World', number);
      expect(await page(setList)).toMatchObject({
        entries: [
          { id: 'op09', collected: 1, total: 2 },
          { id: 'promo', collected: 1, total: 1 },
          { id: 'prb01', collected: 1, total: 31 },
        ],
      });
      expect(await page(printingSets)).toEqual({ entries: [], next_cursor: null });
      expect(await page(all)).toMatchObject({
        entries: [baseEntry, variantEntry],
        next_cursor: null,
        set: { collected: 1, total: 2 },
      });
      expect(await page(`${all}&filter=owned`)).toMatchObject({ entries: [baseEntry] });
      expect(await page(`${all}&filter=missing&rarity=Super%20Rare&query=9%2093`)).toMatchObject({
        entries: [variantEntry],
        set: { collected: 1, total: 2 },
      });
      expect(await page(route)).toEqual(
        expect.objectContaining({
          entries: [{ number, printed_number: number, name: base.name, owned: true }],
          set: expect.objectContaining({ collected: 1, total: 1 }),
        }),
      );

      const reprints = '/app-api/sets/one_piece/prb01/cards';
      const first = await page(`${reprints}?view=printings`);
      expect(first.entries).toHaveLength(30);
      expect(first.entries[29]).toMatchObject(baseEntry);
      expect(first.next_cursor).toEqual(expect.any(String));
      const cursor = encodeURIComponent(first.next_cursor);
      expect(await page(`${reprints}?view=printings&cursor=${cursor}`)).toMatchObject({
        entries: [variantEntry],
        next_cursor: null,
      });
      expect((await request(`${reprints}?cursor=${cursor}`)).status).toBe(400);
      const descending = await page(`${reprints}?view=printings&order=desc`);
      expect(descending.entries.slice(0, 2)).toMatchObject([baseEntry, variantEntry]);
      expect(
        await page(`${reprints}?view=printings&order=desc&cursor=${encodeURIComponent(descending.next_cursor)}`),
      ).toMatchObject({ entries: [{ number: 'OP09-001' }], next_cursor: null });

      const detail = `${route}/${number}`;
      const pricedKey = printingKey({ game, pricingSource: PRICING_SOURCES.SCRYDEX_STATIC, pricingCardId: alternate });
      expect(await page(`${detail}?printing_key=${key(alternate)}`)).toMatchObject({
        printings: [{ printing_key: pricedKey, variant_name: 'mangaAltArt' }],
      });
      expect((await page(detail)).printings).toHaveLength(2);
      expect((await request(`${detail}?printing_key=${key('promo-1')}`)).status).toBe(404);
      expect((await request(`${detail}?printing_key=invalid`)).status).toBe(400);
      expect(await page(`/app-api/sets/one_piece/promo/cards/${number}?printing_key=${key('promo-1')}`)).toEqual({
        printings: [],
      });

      await add(user.userId, 'Emperors in the New World', alternate);
      expect(await page(all)).toMatchObject({
        entries: [baseEntry, { ...variantEntry, owned: true }],
        set: { collected: 2, total: 2 },
      });
      expect(await page(setList)).toMatchObject({
        entries: [
          { id: 'op09', collected: 2, total: 2 },
          { id: 'promo', collected: 1, total: 1 },
          { id: 'prb01', collected: 2, total: 31 },
        ],
      });
    } finally {
      await fs.rm(directory, { recursive: true, force: true });
    }
  },
);
