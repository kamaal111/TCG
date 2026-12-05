import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

import { SCRYDEX_PRICE_TYPE_MAP, SCRYDEX_RAW_CONDITION_MAP, type ScrydexRawCard } from '@tcg/scrydex';
import { eq } from 'drizzle-orm';
import { z } from 'zod';

import { createTestScrydexClient, XERNEAS } from './utils.ts';
import { writeCatalog } from '../../../scripts/card-catalog-file.ts';
import { catalogSetPrinting } from '../../../scripts/set-catalog-refresh.ts';
import { ManifestSchema, RecordsSchema } from '../../cards/schemas/offline-collection.ts';
import { CardWithPriceSchema, OwnedCardPricesSchema, CardsListResponseSchema } from '../../cards/schemas/responses.ts';
import { createTestCard, requestOwnedPrices, validCardPayload } from '../../cards/tests/utils.ts';
import { ApplicationConfigSchema } from '../../config.ts';
import { PRICING_CLIENT_MODES } from '../../constants/common.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card } from '../../db/schema/cards.ts';
import { SQLiteCardCatalog } from '../../persistence/sqlite/card-catalog.ts';
import type { SetInventory } from '../../sets/catalog.ts';
import { expectErrorResponse, expectValidationIssueForField, sessionHeaders } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { WishlistPageSchema } from '../../wishlist/schemas/responses.ts';
import { catalogExpansions, catalogPrintings } from '../catalog-metadata.ts';
import { SEARCH_PRICING_ROUTE_PATH } from '../routes/search-pricing.ts';
import { PricingSearchResponseSchema } from '../schemas/responses.ts';
import {
  CARD_GAME_MAP,
  PRICING_SEARCH_MODE_MAP,
  PRICING_SOURCES,
  type CardGame,
  type PricingSearchMode,
} from '../types.ts';
import { encodeNextSearchCursor } from '../utils/pagination.ts';
import { queryKey, todayUTC } from '../utils/query.ts';

const VSTAR = { id: 'swsh12a_ja', code: 'S12A', name: 'VSTAR Universe' };
const VS = { id: 'vs1_ja', name: 'Pokémon VS' };
const MAGMA = { id: 'ex4', name: 'Team Magma vs Team Aqua' };
const WILD_FORCE = { id: 'sv5m_ja', name: 'ワイルドフォース', translation: { en: { name: 'Wild Force' } } };
const SET_151 = { id: 'sv3pt5', name: '151' };
const SWORD_SHIELD_PROMOS = { id: 'swshp_ja', name: 'Sword & Shield Promos' };
const ROMANCE = { id: 'OP01', name: 'Romance Dawn' };
const HEROINES = { id: 'EB05', name: 'Heroines Edition Vol.2' };

const ENTEI_CARDS = [
  pokemonCard(VSTAR, '19', '019/172', 'エンテイV', 'JA', 'Entei V'),
  pokemonCard(VSTAR, '213', '213/172', 'エンテイV', 'JA', 'Entei V'),
  pokemonCard(VS, '95', '095/141', 'ロケット団のエンテイ', 'JA', 'Rocket’s Entei'),
  pokemonCard(MAGMA, '91', '91/95', 'Entei ex', 'EN', undefined),
];

const SHIFTRY = pokemonCard(WILD_FORCE, '72', '072/071', 'ダーテング', 'JA', 'Shiftry');

const CHARIZARD = {
  ...pokemonCard(SET_151, '199', '199/165', 'Charizard ex', 'EN', undefined),
  rarity: 'Special Illustration Rare',
};

const UNRELATED = pokemonCard(SET_151, '25', '025/165', 'Entei', 'EN', undefined);

const NAMI = {
  id: 'OP01-016',
  name: 'Nami',
  number: '16',
  printed_number: 'OP01-016',
  expansion: ROMANCE,
  language_code: 'EN',
  variants: [
    { name: 'foil', printings: ['OP01'] },
    { name: 'altArt', printings: ['EB05'] },
  ],
} satisfies ScrydexRawCard;

const config = ApplicationConfigSchema.parse({
  BETTER_AUTH_URL: 'http://localhost:8080',
  SCRYDEX_CLIENT: PRICING_CLIENT_MODES.REAL,
  CARD_IMAGE_WORKER_ENABLED: false,
  MODE: 'TEST',
});

describe('Catalog search through the authenticated pricing API', () => {
  integrationTest(
    'matches owned catalog identifiers and refreshes downloaded records with the same metadata',
    async ({ app, createApp, db, user, createUser, authenticatedHeaders: headers }) => {
      const printings = [
        SHIFTRY,
        pokemonCard(SET_151, '72', '072/071', 'Tentacool', 'EN', undefined),
        pokemonCard(SWORD_SHIELD_PROMOS, '265', '265', 'Pikachu', 'JA', undefined),
        pokemonCard(WILD_FORCE, '265', '265', 'Other Pikachu', 'JA', undefined),
      ];

      const other = await createUser({});

      const owned = printings.map(raw => ({
        userId: user.userId,
        game: CARD_GAME_MAP.POKEMON,
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
        pricingCardId: String(raw.id),
        name: String(raw.name),
        setName: String(raw.expansion?.name),
        cardNumber: String(raw.printed_number),
      }));

      const [sample] = owned;
      assert(sample != null);
      const [shiftry, , promo] = await db.insert(card).values(owned).returning();
      assert(shiftry != null && promo != null);
      await db.insert(card).values({ ...sample, userId: other.userId });

      const manifestPath = '/app-api/cards/offline/manifest';
      const before = await app.request(manifestPath, { headers });
      expect(before.status).toBe(200);
      const initial = ManifestSchema.parse(await before.json());
      const first = initial.entries.find(entry => entry.id === shiftry.id);
      assert(first != null);
      expect(first.content_hash).toEqual(expect.any(String));

      const cardCatalog = await openCatalog(printings);
      const enriched = createApp({ cardCatalog });

      const list = async (query: string) => {
        const request = await enriched.request(`/app-api/cards?${new URLSearchParams({ query, limit: '1' })}`, {
          headers,
        });

        expect(request.status).toBe(200);

        return CardsListResponseSchema.parse(await request.json());
      };

      expect(await list('sv5m_ja #072/071')).toMatchObject({ entries: [{ id: shiftry.id }], next_cursor: null });
      expect(await list('265/S-P')).toMatchObject({ entries: [{ id: promo.id }], next_cursor: null });
      expect(await list('sv5m_ja 265/S-P')).toMatchObject({ entries: [], next_cursor: null });

      const conditional = new Headers(headers);
      conditional.set('If-None-Match', z.string().parse(before.headers.get('ETag')));
      const refreshed = await enriched.request(manifestPath, { headers: conditional });
      expect(refreshed.status).toBe(200);
      const manifest = ManifestSchema.parse(await refreshed.json());
      const refreshedEntry = manifest.entries.find(entry => entry.id === shiftry.id);
      expect(refreshedEntry?.hash).not.toBe(first.hash);
      expect(refreshedEntry?.content_hash).toBeUndefined();

      const response = await enriched.request('/app-api/cards/offline/records', {
        method: 'POST',
        headers,
        body: JSON.stringify({ entries: manifest.entries }),
      });

      expect(response.status).toBe(200);
      const records = RecordsSchema.parse(await response.json());
      expect(records.cards).toHaveLength(4);
      expect(records.cards.find(entry => entry.id === shiftry.id)?.search_identifiers).toMatchObject([
        { set_ids: ['sv5m_ja'], collector_number: '72', printed_number: '072/071' },
      ]);
      expect(records.cards.find(entry => entry.id === promo.id)?.search_identifiers).toMatchObject([
        { set_ids: ['swshp_ja'], collector_number: '265', printed_number: '265' },
      ]);
    },
  );

  integrationTest(
    'matches marked identifiers across games and applies card name and set constraints',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      feed.cards = [
        { ...SHIFTRY, artist: 'Atsushi Furusawa' },
        pokemonCard(SET_151, '72', '072/165', 'Tentacool', 'EN', undefined),
        pokemonCard(SET_151, '172', '172/165', 'Shiftry', 'EN', undefined),
        pokemonCard(SET_151, '73', '073/165', 'Number 72', 'EN', undefined),
      ];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);
      const allMatches = { searchBy: PRICING_SEARCH_MODE_MAP.ALL };

      const collector = await page(search(app, '№０７２', 'pokemon', allMatches));
      expect(collector.entries.map(card => card.card_number).sort()).toEqual(['072/071', '072/165']);
      const named = await page(search(app, 'Shiftry No.072', 'pokemon', { ...allMatches, languages: 'ja' }));
      expect(named.entries.map(card => card.card_number)).toEqual(['072/071']);
      const printed = await page(search(app, 'sv5m_ja #072/071', 'pokemon'));
      expect(printed.entries.map(card => card.card_number)).toEqual(['072/071']);
      expect((await page(search(app, 'Wild Force #72', 'pokemon'))).entries).toEqual([]);
      expect((await page(search(app, '#1 16', 'one_piece'))).entries.map(card => card.card_number)).toEqual([
        'OP01-016',
        'OP01-016',
      ]);
      expect((await page(search(app, '#72', 'one_piece'))).entries).toEqual([]);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest(
    'returns both Xerneas finishes and separates another set with the same number',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      feed.cards = [
        XERNEAS,
        {
          ...pokemonCard(SET_151, '12', '012/028', 'Butterfree', 'EN', undefined),
          variants: [{ name: 'normal', prices: [{ condition: 'NM', type: 'raw', currency: 'USD', low: 20 }] }],
        },
      ];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);

      const first = await page(search(app, '012/028', CARD_GAME_MAP.POKEMON, { acceptLanguage: 'en-US' }));
      expect(first.entries).toMatchObject([
        { name: 'Butterfree', variant_group_key: 'pokemon:sv3pt5-12', display: { headline: { amount: 20 } } },
        {
          variant_name: 'holofoil',
          variant_group_key: 'pokemon:swsh8a_ja-12',
          display: { headline_text: '$2.00–$8.00' },
        },
        {
          variant_name: 'reverseHolofoil',
          variant_group_key: 'pokemon:swsh8a_ja-12',
          display: { headline_text: '$2.00–$8.00' },
        },
      ]);
      expect(new Set(first.entries.map(card => card.printing_key)).size).toBe(3);
      expect(await page(search(app, '012/028', CARD_GAME_MAP.POKEMON, { acceptLanguage: 'en-US' }))).toEqual(first);
      expect(feed.priceRequests).toBe(1);
    },
  );

  integrationTest('uses the complete Pokémon group price range across catalog pages', async ({ createApp, user }) => {
    const feed = new CatalogTransport();
    feed.cards = [
      {
        ...XERNEAS,
        variants: [...XERNEAS.variants, ...Array.from({ length: 19 }, (_, index) => ({ name: `unpriced${index}` }))],
      },
    ];
    const cardCatalog = await openCatalog(feed.cards);
    const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
    const search = searchAs(user.sessionToken);
    const options = { acceptLanguage: 'en-US' };

    const first = await page(search(app, '#012/028', CARD_GAME_MAP.POKEMON, options));
    assert(first.next_cursor != null);
    const continuation = { ...options, cursor: first.next_cursor };
    const second = await page(search(app, 'No. 012/028', CARD_GAME_MAP.POKEMON, continuation));
    expect(first.entries).toHaveLength(20);
    expect(second.entries).toHaveLength(1);
    expect(second.next_cursor).toBeNull();
    expect((await search(app, '012/028', CARD_GAME_MAP.POKEMON, continuation)).status).toBe(400);
    expect([...first.entries, ...second.entries].map(card => card.display?.headline_text)).toEqual(
      Array(21).fill('$2.00–$8.00'),
    );
    expect(second.entries[0]?.display?.headline).toBeUndefined();
    expect(feed.priceRequests).toBe(1);
  });

  integrationTest(
    'searches the packaged catalog across names and sets without catalog API requests',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      const catalog = await openCatalog(feed.cards);
      const first = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog: catalog });

      const second = createApp({
        config,
        pricingClient: createTestScrydexClient(feed.fetch, {}),
        cardCatalog: catalog,
      });

      const search = searchAs(user.sessionToken);
      const firstResponse = search(first, 'entei vs', CARD_GAME_MAP.POKEMON);
      const secondResponse = search(second, 'entei vs', CARD_GAME_MAP.POKEMON);

      const [firstPage, secondPage] = await Promise.all([page(firstResponse), page(secondResponse)]);
      expect(firstPage.entries.map(card => card.card_number)).toEqual(['91/95', '095/141', '019/172', '213/172']);
      expect(secondPage.entries).toEqual(firstPage.entries);
      expect(feed.metadataRequests).toBe(0);
      expect(feed.priceRequests).toBe(1);

      const japanese = await page(search(second, 'entei vs', CARD_GAME_MAP.POKEMON, { languages: 'ja' }));
      expect(japanese.entries.map(card => card.card_number)).toEqual(['095/141', '019/172', '213/172']);
      expect(
        (await page(search(first, 'vs entei', CARD_GAME_MAP.POKEMON))).entries.map(card => card.card_number),
      ).toEqual(['91/95', '095/141']);
      expect(
        (await page(search(first, 'entei vs', CARD_GAME_MAP.POKEMON, { languages: 'en' }))).entries.map(
          card => card.card_number,
        ),
      ).toEqual(['91/95']);
      expect(
        (await page(search(first, "Pokemon Rocket's Entei", CARD_GAME_MAP.POKEMON))).entries.map(
          card => card.card_number,
        ),
      ).toEqual(['095/141']);
      expect(
        (await page(search(first, 'エンテイV vstar', CARD_GAME_MAP.POKEMON))).entries.map(card => card.card_number),
      ).toEqual(['019/172', '213/172']);
      expect((await page(search(first, 'entei paradox', CARD_GAME_MAP.POKEMON))).entries).toEqual([]);
      expect(feed.priceRequests).toBe(1);

      expect(
        (await page(search(first, 'charizard 151', CARD_GAME_MAP.POKEMON))).entries.map(card => card.card_number),
      ).toEqual(['199/165']);

      const rareResponse = await first.request(
        `${SEARCH_PRICING_ROUTE_PATH}?game=pokemon&search_by=card&query=charizard&rarity=Special%20Illustration%20Rare`,
        { headers: sessionHeaders(user.sessionToken) },
      );

      expect(rareResponse.status).toBe(200);
      const rare = PricingSearchResponseSchema.parse(await rareResponse.json());
      expect(rare.entries.map(card => card.card_number)).toEqual(['199/165']);
      expect(rare.available_rarities).toContain('Special Illustration Rare');

      const wrongRarity = await first.request(
        `${SEARCH_PRICING_ROUTE_PATH}?game=pokemon&search_by=card&query=charizard&rarity=Common`,
        { headers: sessionHeaders(user.sessionToken) },
      );

      expect(PricingSearchResponseSchema.parse(await wrongRarity.json()).entries).toEqual([]);

      const printed = await page(search(first, 'sv5m 072/071', CARD_GAME_MAP.POKEMON));
      expect(printed.entries.map(card => card.card_number)).toEqual(['072/071']);
      const shorthand = await page(search(first, 'sv5m 072 071', CARD_GAME_MAP.POKEMON));
      expect(shorthand.entries.map(card => card.id)).toEqual(printed.entries.map(card => card.id));
      expect(
        (await page(search(first, 'shiftry wild', CARD_GAME_MAP.POKEMON))).entries.map(card => card.card_number),
      ).toEqual(['072/071']);
    },
  );

  integrationTest(
    'combines Pokémon card and illustrator matches within the selected game',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      const artist = 'Akira Egawa';
      const named = { ...UNRELATED, name: artist, artist: 'Another Artist' };
      const illustrated = { ...CHARIZARD, artist };
      feed.cards = [named, illustrated];

      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);
      const defaults = { searchBy: PRICING_SEARCH_MODE_MAP.ALL };

      const combined = await page(search(app, artist, CARD_GAME_MAP.POKEMON, defaults));
      expect(combined.entries.map(card => card.card_number)).toEqual(['025/165', '199/165']);
      expect(combined.available_rarities).toContain('Special Illustration Rare');
      const byName = await page(search(app, artist, CARD_GAME_MAP.POKEMON));
      expect(byName.entries.map(card => card.card_number)).toEqual(['025/165']);
      const illustrator = { searchBy: PRICING_SEARCH_MODE_MAP.ILLUSTRATOR, languages: 'en' };
      const requestsAfterCombined = feed.priceRequests;
      const byIllustrator = await page(search(app, artist, CARD_GAME_MAP.POKEMON, illustrator));
      expect(byIllustrator.entries).toMatchObject([{ card_number: '199/165', illustrator: artist }]);
      expect(byIllustrator.available_rarities).toBeUndefined();
      expect(await page(search(app, artist, CARD_GAME_MAP.POKEMON, { ...illustrator, languages: 'ja' }))).toMatchObject(
        {
          entries: [],
          next_cursor: null,
        },
      );
      expect(feed.priceRequests).toBe(requestsAfterCombined);
      const otherGame = await page(search(app, artist, CARD_GAME_MAP.ONE_PIECE, defaults));
      expect(otherGame.entries).toEqual([]);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest(
    'matches a card-number alias and the original illustrator text in the same query',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      const query = "199'165";
      feed.cards = [CHARIZARD, { ...UNRELATED, artist: query }];

      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);
      const combined = await page(search(app, query, CARD_GAME_MAP.POKEMON, { searchBy: 'all' }));
      const canonical = await page(search(app, '199/165', CARD_GAME_MAP.POKEMON, { searchBy: 'all' }));

      expect(combined.entries.map(card => card.card_number)).toEqual(['199/165', '025/165']);
      expect(canonical.entries.map(card => card.card_number)).toEqual(['199/165']);
    },
  );

  integrationTest(
    'reports unavailable for a missing illustrator index and keeps card search local',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      feed.cards = [CHARIZARD];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);

      for (const searchBy of ['illustrator', 'all'] as const) {
        const response = await search(app, 'Akira Egawa', CARD_GAME_MAP.POKEMON, { searchBy });
        expect(await expectErrorResponse(response, 503)).toMatchObject({ code: 'PRICING_CATALOG_UNAVAILABLE' });
      }

      expect(feed.priceRequests).toBe(0);
      expect((await page(search(app, 'Charizard', CARD_GAME_MAP.POKEMON))).entries).toMatchObject([
        { card_number: '199/165' },
      ]);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest('paginates illustrator results and expires a former provider cursor', async ({ createApp, user }) => {
    const feed = new CatalogTransport();
    const artist = 'Akira Egawa';
    const game = CARD_GAME_MAP.POKEMON;
    const searchBy = PRICING_SEARCH_MODE_MAP.ILLUSTRATOR;
    feed.cards = Array.from({ length: 21 }, (_, index) => {
      const number = String(index + 1);

      return { ...pokemonCard(SET_151, number, number, 'Bulbasaur', 'EN', undefined), artist };
    });
    const cardCatalog = await openCatalog(feed.cards);
    const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
    const search = searchAs(user.sessionToken);
    const first = await page(search(app, artist, game, { searchBy }));
    expect(first.entries).toHaveLength(20);
    assert(first.next_cursor != null);
    const last = await page(search(app, artist, game, { searchBy, cursor: first.next_cursor }));
    expect(last.entries).toHaveLength(1);
    expect(last.next_cursor).toBeNull();
    expect(new Set([...first.entries, ...last.entries].map(entry => entry.card_number)).size).toBe(21);
    const oldCursor = encodeNextSearchCursor(queryKey(game, artist, { searchBy, languages: [] }), 0);
    await expectValidationIssueForField(await search(app, artist, game, { searchBy, cursor: oldCursor }), 'cursor');
    expect(feed.priceRequests).toBe(2);
    expect(feed.metadataRequests).toBe(0);
  });

  integrationTest(
    'relinks a saved card to a unique live identity without searching Scrydex',
    async ({ app: staticApp, createApp, db, user, authenticatedHeaders }) => {
      const feed = new CatalogTransport();
      const liveCard = pokemonCard(VSTAR, '19', '019/172', 'Giratina VSTAR', 'EN', undefined);
      feed.cards = [liveCard];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });

      const owned = await createTestCard(staticApp, user.sessionToken, {
        ...validCardPayload,
        game: CARD_GAME_MAP.POKEMON,
        name: 'Giratina VSTAR',
        set_name: 'S12A',
        card_number: '019',
      });

      await db
        .update(card)
        .set({ pricingSource: PRICING_SOURCES.SCRYDEX_STATIC, pricingCardId: 'old-id' })
        .where(eq(card.id, owned.id));
      const first = await requestOwnedPrices(app, authenticatedHeaders, [owned.id]);
      expect(first.status).toBe(200);
      expect(OwnedCardPricesSchema.parse(await first.json()).prices).toMatchObject([
        { id: owned.id, price: { priced_card: { name: 'Giratina VSTAR', card_number: '019/172' } } },
      ]);
      expect(await db.query.card.findFirst({ where: { id: owned.id } })).toMatchObject({
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
        pricingCardId: liveCard.id,
      });
      const again = await requestOwnedPrices(app, authenticatedHeaders, [owned.id]);
      expect(again.status).toBe(200);
      expect(feed.directPriceIds).toEqual([liveCard.id]);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest(
    'leaves ambiguous and missing owned identities unlinked',
    async ({ app: staticApp, createApp, user, db, authenticatedHeaders }) => {
      const feed = new CatalogTransport();
      const name = 'Bulbasaur';
      const printing = pokemonCard(SET_151, '19', '019/165', name, 'EN', undefined);
      feed.cards = [printing, { ...printing, id: 'alternate-19', language_code: 'JA' }];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });

      const ambiguous = await createTestCard(staticApp, user.sessionToken, {
        ...validCardPayload,
        game: CARD_GAME_MAP.POKEMON,
        name,
        set_name: SET_151.name,
        card_number: '019/165',
      });

      const missing = await createTestCard(staticApp, user.sessionToken, {
        ...validCardPayload,
        game: CARD_GAME_MAP.POKEMON,
        name,
        set_name: SET_151.name,
        card_number: '019/166',
      });

      for (const id of [ambiguous.id, missing.id]) {
        await db.update(card).set({ pricingSource: null, pricingCardId: null }).where(eq(card.id, id));
        const response = await requestOwnedPrices(app, authenticatedHeaders, [id]);
        expect(response.status).toBe(200);
        expect(OwnedCardPricesSchema.parse(await response.json()).prices).toMatchObject([
          { id, price: { status: 'no_match' } },
        ]);
        expect(await db.query.card.findFirst({ where: { id } })).toMatchObject({ pricingCardId: null });
      }

      expect(feed.priceRequests).toBe(0);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest(
    'recovers the exact wishlist variant after the originating price row is gone',
    async ({ createApp, db, user, authenticatedHeaders }) => {
      const feed = new CatalogTransport();
      feed.cards = [XERNEAS];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const results = await page(searchAs(user.sessionToken)(app, XERNEAS.printed_number, CARD_GAME_MAP.POKEMON));
      const reverse = results.entries.find(entry => entry.variant_name === 'reverseHolofoil');
      assert(reverse != null);
      const path = '/app-api/wishlist';

      const saved = await app.request(path, {
        method: 'POST',
        headers: authenticatedHeaders,
        body: JSON.stringify({ priced_card_id: reverse.id }),
      });

      expect(saved.status).toBe(204);
      await db.delete(cardPrice).where(eq(cardPrice.id, reverse.id));

      const sorted = await app.request(path + '?sort=price_asc', { headers: authenticatedHeaders });
      expect(sorted.status).toBe(200);
      expect(feed.directPriceIds).toEqual([]);
      const recovered = await app.request(path, { headers: authenticatedHeaders });
      expect(recovered.status).toBe(200);
      expect(WishlistPageSchema.parse(await recovered.json()).entries).toMatchObject([
        { printing_key: reverse.printing_key, variant_name: 'reverseHolofoil', market: { market: 9 } },
      ]);
      const again = await app.request(path, { headers: authenticatedHeaders });
      expect(again.status).toBe(200);
      expect(feed.directPriceIds).toEqual([XERNEAS.id]);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest(
    'refreshes only the Pokémon finish selected by each signed-in owner',
    async ({ createApp, db, createUser, user, authenticatedHeaders }) => {
      const feed = new CatalogTransport();
      feed.cards = [XERNEAS];
      const cardCatalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);
      const other = await createUser({});

      const lookup = (searchFor: ReturnType<typeof searchAs>) => {
        return page(searchFor(app, XERNEAS.printed_number, CARD_GAME_MAP.POKEMON));
      };

      const { entries } = await lookup(search);
      const [holofoil, reverse] = entries;
      assert(holofoil != null && reverse != null);
      expect(holofoil.variant_name).toBe('holofoil');
      expect(reverse.variant_name).toBe('reverseHolofoil');
      expect(reverse.printing_key).not.toBe(holofoil.printing_key);

      const payload = {
        ...validCardPayload,
        game: CARD_GAME_MAP.POKEMON,
        name: XERNEAS.name,
        set_name: XERNEAS.expansion.name,
        card_number: XERNEAS.printed_number,
      };

      const saved = await createTestCard(app, user.sessionToken, { ...payload, priced_card_id: reverse.id });
      await createTestCard(app, other.sessionToken, { ...payload, priced_card_id: holofoil.id });
      expect((await lookup(search)).entries.map(entry => entry.owned_condition_quantities)).toEqual([
        [],
        validCardPayload.purchases.map(({ condition, quantity }) => ({ condition, quantity })),
      ]);
      expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
        pricingCardId: 'swsh8a_ja-12|variant|reverseholofoil',
      });
      expect(feed.priceRequests).toBe(1);

      await db.update(cardPrice).set({ pricedOn: '2025-01-01' }).where(eq(cardPrice.pricedOn, todayUTC()));
      const refreshed = await requestOwnedPrices(app, authenticatedHeaders, [saved.id]);
      expect(refreshed.status).toBe(200);
      expect(OwnedCardPricesSchema.parse(await refreshed.json()).prices).toMatchObject([
        { id: saved.id, price: { priced_card: { variant_name: 'reverseHolofoil', market: { market: 9 } } } },
      ]);
      expect(feed.directPriceIds).toEqual([XERNEAS.id]);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest(
    'browses and saves catalog printings with an empty price cache',
    async ({ createApp, db, authenticatedHeaders: headers }) => {
      const feed = new CatalogTransport();
      const image = 'https://images.scrydex.com/pokemon/sv3pt5/199/large';

      const raw = {
        ...CHARIZARD,
        images: [{ type: 'front', large: image }],
        variants: [{ name: 'normal', prices: [{ condition: 'NM', type: 'raw', currency: 'USD', market: 12 }] }],
      };

      feed.cards = [raw];
      const game = CARD_GAME_MAP.POKEMON;
      const searchRows = catalogPrintings(game, PRICING_SOURCES.SCRYDEX_REAL, raw, catalogExpansions([SET_151]));

      const cardCatalog = await openCatalog(feed.cards, {
        expansions: [{ ...SET_151, game, aliases: [] }],
        printings: searchRows.map(row => catalogSetPrinting(raw, row)),
      });

      const details = vi.spyOn(cardCatalog, 'printingDetails');
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const url = `${SEARCH_PRICING_ROUTE_PATH}?game=pokemon&search_by=card&query=Charizard`;
      const browse = await page(app.request(url + '&include_prices=false', { headers }));
      const [printing] = browse.entries;
      assert(printing != null && printing.catalog_printing != null);
      expect(printing).toMatchObject({
        name: 'Charizard ex',
        card_number: '199/165',
        catalog_printing: { game, pricing_id: raw.id, set_id: SET_151.id },
        owned_condition_quantities: [],
        is_wishlisted: false,
        image_url: expect.stringContaining('/app-api/images/'),
      });
      expect(printing).not.toHaveProperty('priced_on');
      expect(printing).not.toHaveProperty('market');
      expect(details).toHaveBeenCalledExactlyOnceWith(game, [raw.id]);
      expect(await db.query.cardPrice.findMany()).toEqual([]);

      const selector = { catalog_printing: printing.catalog_printing };

      const wishlist = await app.request('/app-api/wishlist', {
        method: 'POST',
        headers,
        body: JSON.stringify(selector),
      });

      expect(wishlist.status).toBe(204);

      const created = await app.request('/app-api/cards', {
        method: 'POST',
        headers,
        body: JSON.stringify({
          ...selector,
          purchases: [{ condition: 'near_mint', quantity: 1, purchase_price: null, currency: null }],
        }),
      });

      expect(created.status).toBe(201);
      const owned = CardWithPriceSchema.parse(await created.json());
      expect(owned.price.status).toBe('no_price');
      expect(await db.query.card.findFirst({ where: { id: owned.id } })).toMatchObject({
        pricingCardId: raw.id,
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
      });
      const stored = await app.request(`/app-api/cards/${owned.id}`, { headers });
      expect(stored.status).toBe(200);
      expect(await stored.json()).toMatchObject({ artwork_url: printing.image_url });
      const sorted = await app.request('/app-api/wishlist?sort=price_asc', { headers });
      expect(sorted.status).toBe(200);
      expect(WishlistPageSchema.parse(await sorted.json()).entries).toMatchObject([
        { printing_key: printing.printing_key, catalog_printing: printing.catalog_printing },
      ]);
      const saved = await page(app.request(url + '&include_prices=false', { headers }));
      expect(saved.entries).toMatchObject([
        { id: printing.id, is_wishlisted: true, owned_condition_quantities: [{ condition: 'near_mint', quantity: 1 }] },
      ]);
      expect(await db.query.cardPrice.findMany()).toEqual([]);
      expect(feed.priceRequests).toBe(0);
      expect(feed.metadataRequests).toBe(0);

      const priced = await page(app.request(url, { headers }));
      expect(priced.entries).toMatchObject([{ market: { market: 12 } }]);
      const warmBrowse = await page(app.request(url + '&include_prices=false', { headers }));
      expect(warmBrowse).toEqual(saved);
      const warmWishlist = await app.request('/app-api/wishlist?sort=price_asc', { headers });
      expect(warmWishlist.status).toBe(200);
      expect(WishlistPageSchema.parse(await warmWishlist.json()).entries).toMatchObject([
        { printing_key: printing.printing_key, market: { market: 12 } },
      ]);
      expect(feed.priceRequests).toBe(1);
    },
  );

  integrationTest(
    'loads one bounded batch of metadata per catalog page',
    async ({ createApp, authenticatedHeaders: headers }) => {
      const feed = new CatalogTransport();
      const game = CARD_GAME_MAP.POKEMON;
      feed.cards = Array.from({ length: 21 }, (_, index) => {
        const number = String(index + 1);

        return pokemonCard(SET_151, number, number, 'Bulbasaur', 'EN', undefined);
      });
      const expansions = catalogExpansions([SET_151]);

      const cardCatalog = await openCatalog(feed.cards, {
        expansions: [{ ...SET_151, game, aliases: [] }],
        printings: feed.cards.flatMap(raw => {
          const rows = catalogPrintings(game, PRICING_SOURCES.SCRYDEX_REAL, raw, expansions);

          return rows.map(row => catalogSetPrinting(raw, row));
        }),
      });

      const details = vi.spyOn(cardCatalog, 'printingDetails');
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const path = `${SEARCH_PRICING_ROUTE_PATH}?game=pokemon&search_by=card&query=Bulbasaur&include_prices=false`;
      const first = await page(app.request(path, { headers }));
      assert(first.next_cursor != null);
      expect(first.entries).toHaveLength(20);
      const second = await page(app.request(path + '&cursor=' + first.next_cursor, { headers }));
      expect(second.entries).toHaveLength(1);
      expect(second.next_cursor).toBeNull();
      expect(new Set([...first.entries, ...second.entries].map(card => card.id)).size).toBe(21);
      expect(details.mock.calls.map(([, ids]) => ids.length)).toEqual([20, 1]);
      expect(feed.priceRequests).toBe(0);
      expect(feed.metadataRequests).toBe(0);
    },
  );

  integrationTest('keeps set-specific One Piece artwork and exact lookups', async ({ createApp, user }) => {
    const feed = new CatalogTransport();
    const game = CARD_GAME_MAP.ONE_PIECE;

    const cardCatalog = await openCatalog(feed.cards, {
      expansions: [
        { game, id: 'op01', name: 'Romance Dawn', aliases: [], releaseDate: '2022-12-02' },
        { game, id: 'eb05', name: 'Heroines Edition Vol.2', aliases: [], releaseDate: '2026-01-01' },
      ],
      printings: [
        { game, setId: 'op01', pricingId: NAMI.id, name: NAMI.name, number: '16', printedNumber: NAMI.id },
        { game, setId: 'eb05', pricingId: NAMI.id, name: NAMI.name, number: '16', printedNumber: NAMI.id },
      ],
    });

    const loadInventory = vi.spyOn(cardCatalog, 'setInventory');
    const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
    const search = searchAs(user.sessionToken);

    expect((await page(search(app, 'nami rom', CARD_GAME_MAP.ONE_PIECE))).entries).toMatchObject([
      {
        card_number: 'OP01-016',
        variant_name: 'foil',
        set_name: 'Romance Dawn',
        catalog_sets: [
          { id: 'eb05', name: 'Heroines Edition Vol.2' },
          { id: 'op01', name: 'Romance Dawn' },
        ],
      },
    ]);
    expect((await page(search(app, 'nami heroines', CARD_GAME_MAP.ONE_PIECE))).entries).toMatchObject([
      { card_number: 'OP01-016', variant_name: 'altArt', set_name: 'Heroines Edition Vol.2', catalog_sets: [] },
    ]);
    const printed = await page(search(app, 'Nami OP01-016', game));
    expect(printed.entries.map(card => card.variant_name)).toEqual(['foil', 'altArt']);
    const shorthand = await page(search(app, 'Nami 1 16', game));
    expect(shorthand.entries.map(card => card.id)).toEqual(printed.entries.map(card => card.id));
    expect(loadInventory).not.toHaveBeenCalled();
  });

  integrationTest('finds One Piece printings by their full printed number', async ({ createApp, user }) => {
    const feed = new CatalogTransport();
    const game = CARD_GAME_MAP.ONE_PIECE;

    const reprint = { ...NAMI, id: 'OP03-042', number: '42', printed_number: 'ABC07-042' };

    const matchingIds = {
      ...NAMI,
      id: 'XY123-006',
      name: 'Sanji',
      number: '6',
      printed_number: 'XY123-006',
      variants: [{ name: 'foil' }],
    };

    feed.onePieceCards = [reprint, matchingIds];
    const cardCatalog = await openCatalog(feed.cards, undefined, feed.onePieceCards);
    const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
    const search = searchAs(user.sessionToken);

    const printed = await page(search(app, 'ABC07-042', game));
    expect(printed.entries).toMatchObject([
      { card_number: 'ABC07-042', name: 'Nami', variant_name: 'foil' },
      { card_number: 'ABC07-042', name: 'Nami', variant_name: 'altArt' },
    ]);

    const named = await page(search(app, 'Nami abc07-042', game));
    const provider = await page(search(app, 'OP03-042', game));
    const printedIds = printed.entries.map(card => card.id);
    expect(named.entries.map(card => card.id)).toEqual(printedIds);
    expect(provider.entries.map(card => card.id)).toEqual(printedIds);

    expect((await page(search(app, 'XY123-006', game))).entries).toMatchObject([
      { card_number: 'XY123-006', name: 'Sanji', variant_name: 'foil' },
    ]);
    expect((await page(search(app, 'Sanji ABC07-042', game))).entries).toEqual([]);
    expect((await page(search(app, 'ABC07-043', game))).entries).toEqual([]);
    expect(feed.priceRequests).toBe(2);
    expect(feed.metadataRequests).toBe(0);
  });

  integrationTest(
    'returns the same complete headline range on both pages of a variant group',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      feed.onePieceCards = Array.from({ length: 21 }, (_, index) => {
        const suffix = String(index).padStart(2, '0');

        return {
          ...NAMI,
          id: `${NAMI.id}-${suffix}`,
          variants: [
            {
              name: 'foil',
              prices:
                index !== 1
                  ? [
                      {
                        type: SCRYDEX_PRICE_TYPE_MAP.RAW,
                        condition: SCRYDEX_RAW_CONDITION_MAP.NEAR_MINT,
                        currency: 'USD',
                        low: index + 2.5,
                      },
                    ]
                  : [],
            },
          ],
        };
      });
      const cardCatalog = await openCatalog(feed.cards, undefined, feed.onePieceCards);
      const app = createApp({ config, pricingClient: createTestScrydexClient(feed.fetch, {}), cardCatalog });
      const search = searchAs(user.sessionToken);

      const options = { acceptLanguage: 'nl-NL' };
      const first = await page(search(app, 'Nami', CARD_GAME_MAP.ONE_PIECE, options));
      assert(first.next_cursor != null);
      expect(first.entries).toHaveLength(20);
      expect(first.entries.map(card => card.display?.headline_text)).toEqual(Array(20).fill('US$ 2,50–US$ 22,50'));
      expect(first.entries[1]?.display?.headline).toBeUndefined();

      const second = await page(
        search(app, 'Nami', CARD_GAME_MAP.ONE_PIECE, { ...options, cursor: first.next_cursor }),
      );

      expect(second.entries).toHaveLength(1);
      expect(second.entries[0]?.display).toMatchObject({
        headline: { amount: 22.5, currency: 'USD' },
        headline_text: 'US$ 2,50–US$ 22,50',
      });
      expect(second.next_cursor).toBeNull();
      expect(feed.priceRequests).toBe(1);
    },
  );

  integrationTest(
    'retries price failures and expires a cursor when the catalog changes',
    async ({ createApp, user }) => {
      const feed = new CatalogTransport();
      feed.cards = Array.from({ length: 21 }, (_, index) => {
        const number = String(index + 30);

        return pokemonCard(VSTAR, number, number, 'Entei V', 'JA', undefined);
      });
      const client = createTestScrydexClient(feed.fetch, {});
      const catalog = await openCatalog(feed.cards);
      const app = createApp({ config, pricingClient: client, cardCatalog: catalog });
      const search = searchAs(user.sessionToken);

      const first = await page(search(app, 'entei vstar', CARD_GAME_MAP.POKEMON));
      assert(first.next_cursor != null);
      const options = { cursor: first.next_cursor };
      expect(first.entries).toHaveLength(20);
      feed.cards = [pokemonCard(VSTAR, '29', '29', 'Entei V', 'JA', undefined), ...feed.cards];

      feed.failPrices = true;
      const unavailable = await search(app, 'entei vstar', CARD_GAME_MAP.POKEMON, options);
      expect(unavailable.status).toBe(503);
      expect(unavailable.headers.get('Retry-After')).not.toBeNull();

      feed.failPrices = false;
      const second = await page(search(app, 'entei vstar', CARD_GAME_MAP.POKEMON, options));
      expect(second.entries.map(card => card.card_number)).toEqual(['50']);
      expect(second.next_cursor).toBeNull();
      expect((await search(app, 'entei vs', CARD_GAME_MAP.POKEMON, options)).status).toBe(400);
      const updatedCatalog = await openCatalog(feed.cards);
      const updated = createApp({ config, pricingClient: client, cardCatalog: updatedCatalog });

      expect((await search(updated, 'entei vstar', CARD_GAME_MAP.POKEMON, options)).status).toBe(400);
      expect((await page(search(updated, 'entei vstar', CARD_GAME_MAP.POKEMON))).entries[0]?.card_number).toBe('29');
    },
  );
});

async function openCatalog(
  cards: readonly ScrydexRawCard[],
  inventory?: SetInventory,
  onePieceCards?: readonly ScrydexRawCard[],
) {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-test-catalog-'));
  const file = path.join(directory, 'catalog.sqlite');
  const sets = catalogExpansions([VSTAR, VS, MAGMA, WILD_FORCE, SET_151, SWORD_SHIELD_PROMOS, ROMANCE, HEROINES]);

  const pokemon = cards.flatMap(card => {
    return catalogPrintings(CARD_GAME_MAP.POKEMON, PRICING_SOURCES.SCRYDEX_REAL, card, sets);
  });

  const onePiece = (onePieceCards ?? [NAMI]).flatMap(card => {
    return catalogPrintings(CARD_GAME_MAP.ONE_PIECE, PRICING_SOURCES.SCRYDEX_REAL, card, sets);
  });

  await writeCatalog(file, [...pokemon, ...onePiece], undefined, inventory);
  const catalog = new SQLiteCardCatalog(file);

  onTestFinished(async () => {
    catalog[Symbol.dispose]();
    await fs.rm(directory, { recursive: true, force: true });
  });

  return catalog;
}

function pokemonCard(
  expansion: { id: string; name: string },
  number: string,
  printedNumber: string,
  name: string,
  language: string,
  translation: string | undefined,
): ScrydexRawCard {
  return {
    id: `${expansion.id}-${number}`,
    name,
    number,
    printed_number: printedNumber,
    expansion,
    language_code: language,
    translation: translation != null ? { en: { name: translation } } : undefined,
    variants: [{ name: 'normal' }],
  };
}

function searchAs(sessionToken: string) {
  return (
    app: { request(path: string, options: RequestInit): Response | Promise<Response> },
    query: string,
    game: CardGame,
    options?: {
      languages?: string;
      acceptLanguage?: string;
      cursor?: string;
      signal?: AbortSignal;
      searchBy?: PricingSearchMode;
    },
  ) => {
    const params = new URLSearchParams({ game, query, search_by: options?.searchBy ?? PRICING_SEARCH_MODE_MAP.CARD });

    if (options?.languages != null) {
      params.set('languages', options.languages);
    }

    if (options?.cursor != null) {
      params.set('cursor', options.cursor);
    }

    const headers = new Headers(sessionHeaders(sessionToken));

    if (options?.acceptLanguage != null) {
      headers.set('Accept-Language', options.acceptLanguage);
    }

    return app.request(`${SEARCH_PRICING_ROUTE_PATH}?${params}`, {
      headers,
      signal: options?.signal,
    });
  };
}

async function page(pending: Response | Promise<Response>) {
  const response = await pending;
  const body: unknown = await response.json();

  assert.equal(response.status, 200, JSON.stringify(body));

  return PricingSearchResponseSchema.parse(body);
}

class CatalogTransport {
  cards = [...ENTEI_CARDS, SHIFTRY, CHARIZARD, UNRELATED];
  onePieceCards: ScrydexRawCard[] = [NAMI];
  metadataRequests = 0;
  priceRequests = 0;
  readonly directPriceIds: string[] = [];
  failPrices = false;

  readonly fetch: typeof fetch = async input => {
    const url = new URL(input instanceof Request ? input.url : input.toString());
    const onePiece = url.pathname.startsWith('/onepiece/');
    const cards = onePiece ? this.onePieceCards : this.cards;

    if (url.searchParams.has('include')) {
      assert.equal(url.searchParams.get('include'), onePiece ? 'prices' : 'prices,pop_reports');
      this.priceRequests += 1;

      if (this.failPrices) {
        return new Response(null, { status: 503 });
      }

      const query = url.searchParams.get('q');

      if (!url.pathname.endsWith('/cards')) {
        assert.equal(query, null);
        const id = decodeURIComponent(url.pathname.split('/').at(-1) ?? '');
        this.directPriceIds.push(id);
        const card = cards.find(card => card.id === id);

        return card == null ? new Response(null, { status: 404 }) : Response.json({ data: card });
      }

      assert(query != null && /^!id:[\w-]+(?: OR !id:[\w-]+)*$/.test(query));
      const ids = [...query.matchAll(/!id:([\w-]+)(?: OR |$)/g)].map(match => match[1]);
      const data = cards.filter(card => ids.includes(String(card.id)));

      return Response.json({ data, totalCount: data.length });
    }

    this.metadataRequests += 1;

    return new Response(null, { status: 503 });
  };
}
