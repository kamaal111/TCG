import fs from 'node:fs/promises';

import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { eq, sql } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-postgres';
import { Client } from 'pg';

import { createCardRequest, validCardPayload, createTestCard, ownershipPayload } from './utils.ts';
import { StaticScrydexClient } from '../../card-pricing/scrydex/static-client.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { todayUTC } from '../../card-pricing/utils/query.ts';
import { COLLECTION_KIND_MAP } from '../../collections/domain/kinds.ts';
import { CollectionSchema } from '../../collections/schemas/responses.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card, cardCollection, cardMetadata } from '../../db/schema/cards.ts';
import { appRelations } from '../../db/schema/index.ts';
import { seedExchangeRate } from '../../forex/tests/utils.ts';
import { expectErrorResponse, expectValidationIssueForField, setPreferredCurrency } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { createTestRequestId } from '../../tests/logs.ts';
import { LIST_CARDS_ROUTE_PATH } from '../http/routes/list-cards.ts';
import { CardsListResponseSchema } from '../schemas/responses.ts';

describe('List cards integration', () => {
  integrationTest(
    'orders filtered pages by update time with microsecond precision and stable ties',
    async ({ app, db, user, authenticatedHeaders: headers }) => {
      const owned = { userId: user.userId, game: 'pokemon', setName: 'Selected set' } as const;
      const earlier = '00000000-0000-4000-8000-000000000003';
      const tiedFirst = '00000000-0000-4000-8000-000000000001';
      const tiedSecond = '00000000-0000-4000-8000-000000000002';
      await db.insert(card).values([
        { ...owned, id: earlier, name: 'Earlier update', cardNumber: '1' },
        { ...owned, id: tiedSecond, name: 'Second tie', cardNumber: '2' },
        { ...owned, id: tiedFirst, name: 'First tie', cardNumber: '3' },
        { ...owned, setName: 'Excluded set', name: 'Excluded card', cardNumber: '4' },
      ]);
      await db.execute(sql`
      update ${card}
      set updated_at = case when id = ${earlier} then timestamp '2026-07-20 10:30:00.000001'
                            else timestamp '2026-07-20 10:30:00.000002' end
      where user_id = ${user.userId}
    `);

      const list = async (sort: string, cursor?: string) => {
        const query = new URLSearchParams({ set_name: owned.setName, sort, limit: '1' });

        if (cursor != null) {
          query.set('cursor', cursor);
        }

        return app.request(`${LIST_CARDS_ROUTE_PATH}?${query}`, { headers });
      };

      for (const [sort, expected] of [
        ['updated_at_asc', [earlier, tiedFirst, tiedSecond]],
        ['updated_at_desc', [tiedFirst, tiedSecond, earlier]],
      ] as const) {
        let cursor: string | undefined;

        for (const id of expected) {
          const response = await list(sort, cursor);
          expect(response.status).toBe(200);
          const page = CardsListResponseSchema.parse(await response.json());
          expect(page.entries.map(entry => entry.id)).toEqual([id]);
          cursor = page.next_cursor ?? undefined;
        }

        expect(cursor).toBeUndefined();
      }

      const first = await list('updated_at_desc');
      expect(first.status).toBe(200);
      const { next_cursor: cursor } = CardsListResponseSchema.parse(await first.json());
      assert(cursor);
      await expectValidationIssueForField(await list('updated_at_asc', cursor), 'cursor');
    },
  );

  integrationTest(
    'editing a card changes its update order while the default still uses creation time',
    async ({ app, db, user, authenticatedHeaders: headers }) => {
      const older = await createTestCard(app, user.sessionToken, validCardPayload);
      const newer = await createTestCard(app, user.sessionToken, validCardPayload);
      const firstDay = new Date('2026-01-01T00:00:00Z');
      const secondDay = new Date('2026-01-02T00:00:00Z');
      await db.update(card).set({ createdAt: firstDay, updatedAt: firstDay }).where(eq(card.id, older.id));
      await db.update(card).set({ createdAt: secondDay, updatedAt: secondDay }).where(eq(card.id, newer.id));

      const orderedIDs = async (query: string) => {
        const response = await app.request(`${LIST_CARDS_ROUTE_PATH}${query}`, { headers });
        expect(response.status).toBe(200);

        return CardsListResponseSchema.parse(await response.json()).entries.map(entry => entry.id);
      };

      expect(await orderedIDs('?sort=updated_at_desc')).toEqual([newer.id, older.id]);

      const update = await app.request(`${LIST_CARDS_ROUTE_PATH}/${older.id}`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({ ...ownershipPayload(validCardPayload), notes: 'Updated by the owner' }),
      });

      expect(update.status).toBe(200);
      expect(await orderedIDs('?sort=updated_at_desc')).toEqual([older.id, newer.id]);
      expect(await orderedIDs('')).toEqual([newer.id, older.id]);
    },
  );

  integrationTest(
    'finds marked numbers and card names in saved collection cards',
    async ({ db, app, user, authenticatedHeaders: headers }) => {
      const owned = { userId: user.userId, game: 'pokemon', setName: 'Test set' } as const;
      await db.insert(card).values([
        { ...owned, name: 'Pikachu', cardNumber: 'No.025' },
        { ...owned, name: 'Pikachu', cardNumber: '025/165' },
        { ...owned, name: 'Pikachu', cardNumber: 'No.250' },
        { ...owned, name: 'Rattata', cardNumber: '25' },
        { ...owned, name: 'Literal #Rare', cardNumber: '1' },
        { ...owned, name: 'One Piece card', cardNumber: 'OP09-069', game: 'one_piece' },
        { ...owned, name: 'Wrong game', cardNumber: '25', game: 'one_piece' },
      ]);

      const search = async (query: string) => {
        const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${new URLSearchParams({ query })}`, { headers });
        expect(response.status).toBe(200);

        return CardsListResponseSchema.parse(await response.json())
          .entries.map(entry => entry.card_number)
          .sort();
      };

      expect(await search('Ｎｏ．０２５')).toEqual(['025/165', '25', 'No.025']);
      expect(await search('Pikachu #25')).toEqual(['025/165', 'No.025']);
      expect(await search('#025/165')).toEqual(['025/165']);
      expect(await search('#9 69')).toEqual(['OP09-069']);
      expect(await search('#Rare')).toEqual(['1']);
    },
  );

  integrationTest(
    'matches shorthand by each card’s game in an unfiltered collection',
    async ({ db, app, user, authenticatedHeaders: headers }) => {
      const cards = await db
        .insert(card)
        .values([
          { userId: user.userId, game: 'one_piece', name: 'One Piece match', setName: 'OP09', cardNumber: 'OP09-069' },
          { userId: user.userId, game: 'pokemon', name: 'Pokémon match', setName: 'Test set', cardNumber: '9/69' },
          { userId: user.userId, game: 'one_piece', name: 'Wrong game', setName: 'OP09', cardNumber: '9/69' },
          { userId: user.userId, game: 'pokemon', name: 'Literal 9 69', setName: 'Test set', cardNumber: '1' },
        ])
        .returning();

      const search = async (parameters: Record<string, string>) => {
        const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${new URLSearchParams(parameters)}`, { headers });
        expect(response.status).toBe(200);

        return CardsListResponseSchema.parse(await response.json())
          .entries.map(entry => entry.id)
          .sort();
      };

      expect(await search({ query: '9 69' })).toEqual(
        cards
          .filter(entry => entry.name !== 'Wrong game')
          .map(entry => entry.id)
          .sort(),
      );
      expect(await search({ query: '9-69', game: 'one_piece' })).toEqual(
        await search({ query: 'OP09-069', game: 'one_piece' }),
      );
    },
  );

  integrationTest(
    'sorts matching owned cards across pages using cached market quotes',
    async ({ app, db, user, createUser, pricingClient, authenticatedHeaders: headers }) => {
      const other = await createUser({});
      const identity = { game: CARD_GAME_MAP.POKEMON, pricingSource: 'scrydex_static' } as const;
      const base = { ...identity, userId: user.userId, setName: 'Base Set' };

      const fixtures = [
        { name: 'bulbasaur', cardNumber: '1', pricingCardId: 'base-1' },
        { name: 'Charmander', cardNumber: '2', pricingCardId: 'base-2' },
        { name: 'Squirtle', cardNumber: '3', pricingCardId: 'base-3' },
        { name: 'BULBASAUR', cardNumber: '4', pricingCardId: 'base-4' },
      ] as const;

      await db
        .insert(card)
        .values([
          ...fixtures.map(entry => ({ ...base, ...entry })),
          { ...base, ...fixtures[0], userId: other.userId, name: 'Abra' },
          { ...base, ...fixtures[0], setName: 'Other Set', name: 'Arbok' },
        ]);
      await db.insert(cardPrice).values([
        {
          ...identity,
          ...fixtures[0],
          pricedOn: '2026-01-01',
          prices: { market: { condition: 'near_mint', currency: 'USD', market: 2 } },
        },
        {
          ...identity,
          ...fixtures[0],
          pricedOn: '2026-01-02',
          prices: { conditionPrices: [{ condition: 'near_mint', currency: 'USD', market: 10 }] },
        },
        {
          ...identity,
          ...fixtures[2],
          pricedOn: '2026-01-01',
          prices: { market: { condition: 'near_mint', currency: 'EUR', market: 3 } },
        },
        {
          ...identity,
          ...fixtures[3],
          pricedOn: '2026-01-01',
          prices: { market: { condition: 'near_mint', currency: 'USD', market: 10 } },
        },
      ]);
      await seedExchangeRate(db, {});
      await setPreferredCurrency(app, headers, 'USD');
      const lookup = vi.spyOn(pricingClient, 'getCardById');
      const route = `${LIST_CARDS_ROUTE_PATH}?query=Base+Set&limit=2`;

      const list = async (sort: string, cursor?: string) => {
        const response = await app.request(`${route}&sort=${sort}${cursor == null ? '' : `&cursor=${cursor}`}`, {
          headers,
        });

        expect(response.status).toBe(200);

        return CardsListResponseSchema.parse(await response.json());
      };

      for (const [sort, expected] of [
        ['price_asc', ['3', '1|4', '2']],
        ['price_desc', ['1|4', '3', '2']],
        ['name_asc', ['1|4', '2', '3']],
        ['name_desc', ['3', '2', '1|4']],
      ] as const) {
        const first = await list(sort);
        assert(first.next_cursor);
        const last = await list(sort, first.next_cursor);
        const actual = [...first.entries, ...last.entries].map(entry => entry.card_number);
        const tie = actual.filter(number => number === '1' || number === '4');
        expect(tie).toHaveLength(2);
        expect(actual).toEqual(expected.flatMap(number => (number === '1|4' ? tie : [number])));
        expect(last.next_cursor).toBeNull();

        const different = await app.request(
          `${route}&cursor=${first.next_cursor}&sort=${sort === 'name_asc' ? 'price_asc' : 'name_asc'}`,
          { headers },
        );

        expect(different.status).toBe(400);
      }

      const duplicate = await app.request(`${route}&sort=name_asc&sort=name_asc`, { headers });
      await expectValidationIssueForField(duplicate, 'sort');
      expect((await app.request(`${route}&sort=unknown`, { headers })).status).toBe(400);
      expect((await app.request(`${route}&sort=collector_number_asc`, { headers })).status).toBe(400);
      expect(lookup).not.toHaveBeenCalled();
    },
  );

  integrationTest(
    'backfills each page of linked Pokémon in one statement without calling Scrydex',
    async ({ db, createApp, user, createUser, authenticatedHeaders: headers }) => {
      const otherUser = await createUser({});
      const identity = { game: CARD_GAME_MAP.POKEMON, pricingSource: 'scrydex_static' } as const;
      const owned = { ...identity, userId: user.userId, setName: 'Cyber Judge' };
      const shiftry = { ...owned, name: 'ダーテング', cardNumber: '072/071', pricingCardId: 'sv5m_ja-72' };

      const seed = [
        shiftry,
        shiftry,
        { ...owned, name: 'ピカチュウ', cardNumber: '025', pricingCardId: 'pikachu' },
        { ...owned, name: 'イーブイ', cardNumber: '133', pricingCardId: 'eevee' },
        { ...owned, name: 'コダック', cardNumber: '054', pricingCardId: 'psyduck' },
        { ...shiftry, userId: otherUser.userId },
      ];

      await db.insert(card).values(
        seed.map((entry, index) => ({
          ...entry,
          createdAt: new Date(Date.UTC(2026, 0, 10 - index)),
        })),
      );
      const cached = { ...identity, pricedOn: '2026-01-01', prices: {} };

      await db.insert(cardPrice).values([
        {
          ...cached,
          pricingCardId: shiftry.pricingCardId,
          name: shiftry.name,
          cardNumber: shiftry.cardNumber,
          raw: { translation: { en: { name: ' Shiftry ' } } },
        },
        {
          ...cached,
          pricingCardId: shiftry.pricingCardId,
          name: shiftry.name,
          cardNumber: shiftry.cardNumber,
          pricedOn: '2026-01-02',
          raw: { translation: { en: { name: 123 } } },
        },
        {
          ...cached,
          pricingCardId: 'pikachu',
          name: 'ピカチュウ',
          cardNumber: '025',
          raw: { translation: { en: { name: 'Pikachu' } } },
        },
        {
          ...cached,
          pricingCardId: 'eevee',
          name: 'イーブイ',
          cardNumber: '133',
          raw: { translation: { en: { name: 'Eevee' } } },
        },
        {
          ...cached,
          pricingCardId: 'psyduck',
          name: 'コダック',
          cardNumber: '054',
          pricingSource: 'scrydex_real',
          raw: { translation: { en: { name: 'Psyduck' } } },
        },
      ]);

      const migration = new URL(
        '../../../drizzle/20261212185403_normalize_search_aliases/migration.sql',
        import.meta.url,
      );

      await db.$client.query(await fs.readFile(migration, 'utf8'));
      await db
        .insert(cardMetadata)
        .values({ ...identity, pricingCardId: shiftry.pricingCardId, illustrator: 'Known artist' });

      const logQuery = vi.fn<(query: string, parameters: unknown[]) => void>();
      const loggedDB = drizzle({ client: db.$client, relations: appRelations, logger: { logQuery } });
      const pricingClient = new StaticScrydexClient();
      const search = vi.spyOn(pricingClient, 'searchCards');
      const lookup = vi.spyOn(pricingClient, 'getCardById');
      const app = createApp({ db: loggedDB, pricingClient });

      const list = async (parameters: Record<string, string>) => {
        const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${new URLSearchParams(parameters)}`, { headers });

        expect(response.status).toBe(200);

        return CardsListResponseSchema.parse(await response.json());
      };

      const page = await list({ limit: '3' });

      expect(page.entries.map(({ name, english_search_alias }) => [name, english_search_alias])).toEqual([
        ['ダーテング', 'Shiftry'],
        ['ダーテング', 'Shiftry'],
        ['ピカチュウ', 'Pikachu'],
      ]);
      expect(page.entries[0]?.illustrator).toBe('Known artist');
      expect(await db.query.cardMetadata.findFirst({ where: { ...identity, pricingCardId: 'eevee' } })).toBeUndefined();
      const firstStatementCount = logQuery.mock.calls.length;

      expect(
        logQuery.mock.calls.filter(([statement]) => statement.includes('insert into "card_metadata"')),
      ).toHaveLength(1);
      logQuery.mockClear();
      await list({ limit: '3' });
      expect(logQuery).toHaveBeenCalledTimes(firstStatementCount - 1);

      const next = await list({ limit: '3', cursor: page.next_cursor ?? '' });

      expect(next.entries.map(({ name, english_search_alias }) => [name, english_search_alias])).toEqual([
        ['イーブイ', 'Eevee'],
        ['コダック', undefined],
      ]);

      for (const query of ['sHiFtRy', 'ダーテング', '072/071']) {
        expect((await list({ query })).entries.map(({ name }) => name)).toEqual(['ダーテング', 'ダーテング']);
      }

      expect((await list({ query: 'Cyber Judge' })).entries).toHaveLength(5);
      expect((await list({ query: 'Psyduck' })).entries).toEqual([]);
      expect((await list({ query: '054' })).entries).toMatchObject([{ name: 'コダック' }]);
      expect(search).not.toHaveBeenCalled();
      expect(lookup).not.toHaveBeenCalled();
    },
  );

  integrationTest(
    'searches across collections with owned paginated results and literal wildcard characters',
    async ({ app, user: owner, createUser, authenticatedHeaders: headers }) => {
      const other = await createUser({});

      const created = await app.request('/app-api/collections', {
        method: 'POST',
        headers,
        body: JSON.stringify({ name: 'Favorites', kind: COLLECTION_KIND_MAP.REGULAR }),
      });

      expect(created.status).toBe(201);
      const collection = CollectionSchema.parse(await created.json());
      const unfiled = await createTestCard(app, owner.sessionToken, validCardPayload);

      const filed = await createTestCard(app, owner.sessionToken, {
        ...validCardPayload,
        collection_id: collection.id,
        card_number: '50%_Luffy',
      });

      await createCardRequest(app, other.sessionToken, validCardPayload);
      const first = await app.request(`${LIST_CARDS_ROUTE_PATH}?query=lUfFy&limit=1`, { headers });
      expect(first.status).toBe(200);
      const page = CardsListResponseSchema.parse(await first.json());
      expect(page.entries.map(card => card.id)).toEqual([filed.id]);
      expect(page.next_cursor).toEqual(expect.any(String));

      const next = await app.request(`${LIST_CARDS_ROUTE_PATH}?query=lUfFy&limit=1&cursor=${page.next_cursor}`, {
        headers,
      });

      expect(next.status).toBe(200);
      const last = CardsListResponseSchema.parse(await next.json());
      expect(last.entries.map(card => card.id)).toEqual([unfiled.id]);
      expect(last.next_cursor).toBeNull();
      const literal = await app.request(`${LIST_CARDS_ROUTE_PATH}?query=${encodeURIComponent('%_')}`, { headers });
      expect(literal.status).toBe(200);
      expect(CardsListResponseSchema.parse(await literal.json()).entries.map(card => card.id)).toEqual([filed.id]);

      const scoped = await app.request(`${LIST_CARDS_ROUTE_PATH}?query=dawn&collection_id=${collection.id}`, {
        headers,
      });

      expect(scoped.status).toBe(200);
      expect(CardsListResponseSchema.parse(await scoped.json()).entries.map(card => card.id)).toEqual([filed.id]);
    },
  );

  integrationTest('requires an authenticated session', async ({ app }) => {
    const response = await app.request(LIST_CARDS_ROUTE_PATH);
    expect(await expectErrorResponse(response, CONTENTFUL_STATUS_CODES.UNAUTHORIZED)).toMatchObject({
      code: 'SESSION_NOT_FOUND',
    });
  });

  integrationTest(
    'searches owned illustrator credits before pagination',
    async ({ app, db, user, createUser, authenticatedHeaders: headers }) => {
      const other = await createUser({});

      const [favorites, otherCollection] = await db
        .insert(cardCollection)
        .values([
          { name: 'Favorites', userId: user.userId },
          { name: 'Other collection', userId: user.userId },
        ])
        .returning();

      assert(favorites);
      assert(otherCollection);
      const game = CARD_GAME_MAP.POKEMON;
      const pricingSource = 'scrydex_static';
      const owned = { game, userId: user.userId, setName: 'Base Set', collectionId: favorites.id };

      await db.insert(cardMetadata).values(
        ['pikachu', 'bulbasaur', 'charmander'].map(pricingCardId => ({
          game,
          pricingCardId,
          pricingSource,
          illustrator: 'Mitsuhiro Arita',
        })),
      );
      await db.insert(card).values([
        { ...owned, name: 'Eevee', cardNumber: '133', createdAt: new Date('2026-01-03T00:00:00Z') },
        {
          ...owned,
          name: 'Pikachu',
          cardNumber: '025',
          pricingCardId: 'pikachu',
          pricingSource,
          createdAt: new Date('2026-01-02T00:00:00Z'),
        },
        {
          ...owned,
          collectionId: otherCollection.id,
          name: 'Bulbasaur',
          cardNumber: '001',
          pricingCardId: 'bulbasaur',
          pricingSource,
          createdAt: new Date('2026-01-01T00:00:00Z'),
        },
        {
          ...owned,
          userId: other.userId,
          collectionId: null,
          name: 'Charmander',
          cardNumber: '004',
          pricingCardId: 'charmander',
          pricingSource,
        },
      ]);

      const list = async (parameters: Record<string, string>) => {
        const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${new URLSearchParams(parameters)}`, { headers });

        expect(response.status).toBe(200);

        return CardsListResponseSchema.parse(await response.json());
      };

      const scope = { collection_id: favorites.id, limit: '1' };
      const firstPage = await list(scope);
      expect(firstPage.entries.map(({ name }) => name)).toEqual(['Eevee']);
      expect(firstPage.next_cursor).toEqual(expect.any(String));

      for (const query of ['Mitsuhiro Arita', 'aRiTa']) {
        const page = await list({ ...scope, query });
        expect(page.entries.map(({ name }) => name)).toEqual(['Pikachu']);
        expect(page.next_cursor).toBeNull();
      }

      const accountPage = await list({ query: 'aRiTa' });
      expect(accountPage.entries.map(({ name }) => name)).toEqual(['Pikachu', 'Bulbasaur']);
      expect((await list({ ...scope, query: 'aRiTa', game: 'one_piece' })).entries).toEqual([]);
      expect((await list({ ...scope, query: 'aRiTa', set_name: 'Crown Zenith' })).entries).toEqual([]);
      expect((await list({ ...scope, query: 'Eevee' })).entries.map(({ name }) => name)).toEqual(['Eevee']);
    },
  );

  integrationTest('returns an empty collection for a fresh user', async ({ app, authenticatedHeaders }) => {
    const response = await app.request(LIST_CARDS_ROUTE_PATH, { headers: authenticatedHeaders });
    expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
    expect(await response.json()).toEqual({
      entries: [],
      available_set_names: [],
      available_illustrators: [],
      available_rarities: [],
      next_cursor: null,
    });
  });

  integrationTest(
    'returns only the session user cards newest first and logs success',
    async ({ app, getLogsForRequestId, withRequestId, user: owner, createUser, authenticatedHeaders }) => {
      const otherUser = await createUser({});
      const first = await createTestCard(app, owner.sessionToken, validCardPayload);

      const second = await createTestCard(app, owner.sessionToken, {
        ...validCardPayload,
        game: 'pokemon',
        name: 'Pikachu',
        set_name: 'Base Set',
        card_number: '58/102',
        purchases: [{ condition: 'mint', quantity: 1, purchase_price: null, currency: null }],
      });

      await createCardRequest(app, otherUser.sessionToken, validCardPayload);

      const { headers, requestId } = withRequestId(authenticatedHeaders, createTestRequestId());
      const response = await app.request(LIST_CARDS_ROUTE_PATH, { headers });
      const body = CardsListResponseSchema.parse(await response.json());

      expect(body.entries.map(card => card.id)).toEqual([second.id, first.id]);
      expect(
        body.entries[0]?.purchases.map(({ condition, quantity }) => ({
          condition,
          quantity,
          purchase_price: null,
          currency: null,
        })),
      ).toEqual([{ condition: 'mint', quantity: 1, purchase_price: null, currency: null }]);
      expect(getLogsForRequestId(requestId)).toEqual(
        expect.arrayContaining([expect.objectContaining({ event: 'cards.list', result_count: 2 })]),
      );
    },
  );

  integrationTest('filters the session user collection by game', async ({ app, user: owner, authenticatedHeaders }) => {
    const onePiece = await createTestCard(app, owner.sessionToken, validCardPayload);
    await createCardRequest(app, owner.sessionToken, {
      ...validCardPayload,
      game: 'pokemon',
      name: 'Pikachu',
      set_name: 'Base Set',
      card_number: '58/102',
    });

    const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?game=one_piece`, {
      headers: authenticatedHeaders,
    });

    expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
    const body = CardsListResponseSchema.parse(await response.json());
    expect(body.entries.map(card => card.id)).toEqual([onePiece.id]);
  });

  integrationTest(
    'filters before paging and returns rarity choices for the requested owned collection only',
    async ({ app, db, user, createUser, authenticatedHeaders: headers }) => {
      const other = await createUser({});

      const [collection, unrelated] = await db
        .insert(cardCollection)
        .values([
          { name: 'Favorites', userId: user.userId },
          { name: 'Other collection', userId: other.userId },
        ])
        .returning();

      assert(collection);
      assert(unrelated);
      const identity = { game: CARD_GAME_MAP.ONE_PIECE, pricingSource: 'scrydex_static' } as const;
      const seed = { ...identity, userId: user.userId, collectionId: collection.id, setName: 'Romance Dawn' };

      const cards = [
        { name: 'Common card', cardNumber: 'OP01-001', pricingCardId: 'common', rarity: 'Common' },
        { name: 'Rare card', cardNumber: 'OP01-002', pricingCardId: 'rare', rarity: 'Rare' },
        { name: 'Other list card', cardNumber: 'OP01-003', pricingCardId: 'secret', rarity: 'Secret Rare' },
      ];

      await db
        .insert(cardMetadata)
        .values(cards.map(({ pricingCardId, rarity }) => ({ ...identity, pricingCardId, rarity })));
      await db.insert(card).values(
        cards.map(({ name, cardNumber, pricingCardId }, index) => ({
          ...seed,
          collectionId: index === 2 ? unrelated.id : collection.id,
          userId: index === 2 ? other.userId : user.userId,
          name,
          cardNumber,
          pricingCardId,
          createdAt: new Date(Date.UTC(2026, 0, 10 - index)),
        })),
      );

      const route = `${LIST_CARDS_ROUTE_PATH}?collection_id=${collection.id}&limit=1`;
      const first = await app.request(route, { headers });
      expect(first.status).toBe(200);
      const unfiltered = CardsListResponseSchema.parse(await first.json());
      expect(unfiltered.entries.map(({ rarity }) => rarity)).toEqual(['Common']);
      expect(unfiltered.available_rarities).toEqual(['Common', 'Rare']);

      const filtered = await app.request(`${route}&rarity=Rare&rarity=Secret%20Rare`, { headers });
      expect(filtered.status).toBe(200);
      const page = CardsListResponseSchema.parse(await filtered.json());
      expect(page.entries.map(({ rarity }) => rarity)).toEqual(['Rare']);
      expect(page.available_rarities).toEqual(['Common', 'Rare']);
      expect(page.next_cursor).toBeNull();
      expect((await app.request(`${route}&rarity=Rare&cursor=${unfiltered.next_cursor}`, { headers })).status).toBe(
        400,
      );
    },
  );

  integrationTest(
    'combines game and repeated exact sets while retaining all owned set choices',
    async ({ app, user: owner, createUser, authenticatedHeaders }) => {
      const otherUser = await createUser({});
      const first = await createTestCard(app, owner.sessionToken, validCardPayload);
      const specialSet = 'Special, Set & + 日本語';

      const second = await createTestCard(app, owner.sessionToken, { ...validCardPayload, set_name: specialSet });

      await createCardRequest(app, owner.sessionToken, { ...validCardPayload, set_name: 'Unselected set' });
      await createCardRequest(app, owner.sessionToken, { ...validCardPayload, game: 'pokemon' });
      await createCardRequest(app, otherUser.sessionToken, { ...validCardPayload, set_name: 'Other user only' });
      const query = new URLSearchParams({ game: 'one_piece' });
      query.append('set_name', specialSet);
      query.append('set_name', first.set_name);
      query.append('set_name', specialSet);

      const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${query}`, {
        headers: authenticatedHeaders,
      });

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      const body = CardsListResponseSchema.parse(await response.json());
      expect(body.entries.map(card => card.id)).toEqual([second.id, first.id]);
      expect(
        body.entries.map(card => {
          return card.purchases.map(({ condition, quantity }) => ({
            condition,
            quantity,
            purchase_price: null,
            currency: null,
          }));
        }),
      ).toEqual([
        expect.arrayContaining(validCardPayload.purchases),
        expect.arrayContaining(validCardPayload.purchases),
      ]);
      expect(body.available_set_names).toEqual(['Romance Dawn', specialSet, 'Unselected set']);
    },
  );

  integrationTest(
    'filters one set across games and deduplicates available names',
    async ({ app, user: owner, authenticatedHeaders }) => {
      const first = await createTestCard(app, owner.sessionToken, validCardPayload);

      const second = await createTestCard(app, owner.sessionToken, { ...validCardPayload, game: 'pokemon' });

      await createCardRequest(app, owner.sessionToken, { ...validCardPayload, set_name: 'Other set' });
      const query = new URLSearchParams({ set_name: first.set_name });

      const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${query}`, {
        headers: authenticatedHeaders,
      });

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      const body = CardsListResponseSchema.parse(await response.json());
      expect(body.entries.map(card => card.id)).toEqual([second.id, first.id]);
      expect(body.available_set_names).toEqual(['Other set', 'Romance Dawn']);
    },
  );

  integrationTest(
    'reads a bounded card page and complete set choices when no selected sets match',
    async ({ app, db, createApp, user: owner, authenticatedHeaders }) => {
      await createCardRequest(app, owner.sessionToken, validCardPayload);
      const query = new URLSearchParams();
      query.append('set_name', 'romance dawn');
      query.append('set_name', 'Unknown');

      const statements: string[] = [];

      const observedDB = drizzle({
        client: db.$client,
        relations: appRelations,
        logger: { logQuery: query => statements.push(query) },
      });

      const observedApp = createApp({ db: observedDB, pricingClient: new StaticScrydexClient() });

      const response = await observedApp.request(`${LIST_CARDS_ROUTE_PATH}?${query}`, {
        headers: authenticatedHeaders,
      });

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(CardsListResponseSchema.parse(await response.json())).toEqual({
        entries: [],
        available_set_names: ['Romance Dawn'],
        available_illustrators: [],
        available_rarities: [],
        next_cursor: null,
      });
      expect(statements.filter(statement => statement.includes('from "card"'))).toHaveLength(3);
    },
  );

  integrationTest(
    'returns no cards or sets when only other games and users own cards',
    async ({ app, user: owner, createUser, authenticatedHeaders }) => {
      const otherUser = await createUser({});
      await createCardRequest(app, owner.sessionToken, { ...validCardPayload, game: 'pokemon' });
      await createCardRequest(app, otherUser.sessionToken, validCardPayload);

      const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?game=one_piece`, {
        headers: authenticatedHeaders,
      });

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(CardsListResponseSchema.parse(await response.json())).toEqual({
        entries: [],
        available_set_names: [],
        available_illustrators: [],
        available_rarities: [],
        next_cursor: null,
      });
    },
  );

  for (const setName of ['', 'x'.repeat(201)]) {
    integrationTest(`rejects a set name with ${setName.length} characters`, async ({ app, authenticatedHeaders }) => {
      const query = new URLSearchParams({ set_name: setName });

      const response = await app.request(`${LIST_CARDS_ROUTE_PATH}?${query}`, {
        headers: authenticatedHeaders,
      });

      expect(await expectErrorResponse(response, CONTENTFUL_STATUS_CODES.BAD_REQUEST)).toMatchObject({
        code: 'INVALID_PAYLOAD',
      });
    });
  }

  integrationTest(
    'returns card details while the pricing lock is held',
    async ({ app, connectionString, db, user, authenticatedHeaders }) => {
      const created = await createTestCard(app, user.sessionToken, validCardPayload);
      const pricingCardId = 'one-piece-pricing-lock-test';
      await db.update(card).set({ pricingCardId, pricingSource: 'scrydex_static' }).where(eq(card.id, created.id));

      const lockHolder = new Client({ connectionString });
      await lockHolder.connect();

      try {
        await lockHolder.query('begin');
        await lockHolder.query('select pg_advisory_xact_lock(hashtextextended($1, 0))', [
          `pricing:card:scrydex_static:${todayUTC()}:one_piece:${pricingCardId}`,
        ]);

        const response = await app.request(LIST_CARDS_ROUTE_PATH, { headers: authenticatedHeaders });
        const body = CardsListResponseSchema.parse(await response.json());

        expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
        expect(body.entries).toEqual([expect.objectContaining({ id: created.id })]);
      } finally {
        await lockHolder.query('rollback');
        await lockHolder.end();
      }
    },
  );
});
