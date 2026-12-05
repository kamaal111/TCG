import assert from 'node:assert/strict';

import type { ScrydexRawCard } from '@tcg/scrydex';
import { eq } from 'drizzle-orm';

import { createTestScrydexClient, XERNEAS } from './utils.ts';
import { proxyURLForOriginURL } from '../../card-images/keys.ts';
import { LIST_CARDS_ROUTE_PATH } from '../../cards/routes/list-cards.ts';
import { CardsListResponseSchema, CardWithPriceSchema, OwnedCardPricesSchema } from '../../cards/schemas/responses.ts';
import {
  createCardRequest,
  createTestCard,
  ownershipPayload,
  postCard,
  requestOwnedPrices,
  validCardPayload,
} from '../../cards/tests/utils.ts';
import { COLLECTION_KIND_MAP } from '../../collections/kinds.ts';
import { createTestCollection } from '../../collections/tests/utils.ts';
import { cardPrice, cardPriceSearch } from '../../db/schema/card-pricing.ts';
import { card } from '../../db/schema/cards.ts';
import type App from '../../runtime/node/app.ts';
import { expectValidationIssueForField, sessionHeaders } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import type { createTestUser } from '../../tests/utils.ts';
import { parseCardLanguages } from '../languages.ts';
import { SEARCH_PRICING_ROUTE_PATH } from '../routes/search-pricing.ts';
import { PricedCardSchema, PricingSearchResponseSchema } from '../schemas/responses.ts';
import { CARD_GAME_MAP, type CardGame, PRICING_SOURCES } from '../types.ts';
import { searchPageKey } from '../utils/pagination.ts';
import { queryKey, todayUTC } from '../utils/query.ts';

const SHIFTRY = {
  id: 'sv5m_ja-72',
  name: 'ダーテング',
  number: '72',
  printed_number: '072/071',
  language_code: 'JA',
  expansion: { id: 'sv5m_ja', code: 'SV5M', name: '  Wild Force  ' },
  translation: { en: { name: 'Shiftry' } },
  variants: [{ name: 'holofoil', prices: [{ condition: 'NM', type: 'raw', currency: 'JPY', low: 800 }] }],
} satisfies ScrydexRawCard;

const SET_AND_PRINTED_NUMBER = '(!expansion.id:sv5m OR !expansion.id:sv5m_ja) AND !printed_number:"072/071"';

const LUFFY_PROMO = {
  id: 'P-110',
  name: 'Monkey.D.Luffy',
  number: '110',
  printed_number: 'P-110',
  variants: [
    { name: 'fourthAnniversaryStamp', prices: [{ condition: 'NM', type: 'raw', currency: 'USD', market: 20 }] },
    { name: 'fourthAnniversaryWinnerStamp' },
  ],
} satisfies ScrydexRawCard;

const SLEEPTIDS_ILLUSTRATIONS = [1, 2, 3].map(index => ({
  name: `mangaIllustration${index}`,
  image: `https://images.example.com/sleeptids-${index}.png`,
  market: index,
}));

const SLEEPTIDS = {
  id: 'OP18-093',
  name: 'Sleeptids',
  printed_number: 'OP18-093',
  expansion: { name: 'The Dominance of God' },
  images: [{ type: 'front', large: 'https://images.example.com/sleeptids.png' }],
  variants: SLEEPTIDS_ILLUSTRATIONS.map(({ name, image, market }) => ({
    name,
    images: [{ type: 'front', large: image }],
    prices: [{ condition: 'NM', type: 'raw', currency: 'USD', market }],
  })),
} satisfies ScrydexRawCard;

const TORCHIC_PROMO = {
  id: 'mep-56',
  name: 'Torchic',
  number: '56',
  printed_number: '056',
  language_code: 'EN',
  expansion: { id: 'mep', code: 'MEP', name: 'Mega Evolution Black Star Promos' },
} satisfies ScrydexRawCard;

const MEP_AND_NUMBER = '(!expansion.id:mep OR !expansion.id:mep_ja) AND !number:56';

const CHI_YU_IMAGE = 'https://images.example.com/chi-yu.png';

const CHI_YU = {
  id: 'sv2-259',
  name: 'Chi-Yu ex',
  number: '259',
  printed_number: '259/193',
  artist: 'Akira Egawa',
  expansion: { name: 'Paldea Evolved' },
  images: [{ type: 'front', large: CHI_YU_IMAGE }],
} satisfies ScrydexRawCard;

const CHI_YU_PAYLOAD = {
  game: 'pokemon',
  name: CHI_YU.name,
  set_name: CHI_YU.expansion.name,
  card_number: CHI_YU.printed_number,
  purchases: [{ condition: 'near_mint', quantity: 1, purchase_price: null, currency: null }],
} satisfies Parameters<typeof createCardRequest>[2];

const PRINTED_NUMBER_CASES = [
  {
    nameQuery: '(name:"Giratina VSTAR" OR name:"Giratina-VSTAR")',
    providerCard: {
      id: 'swsh12pt5gg-GG69',
      name: 'Giratina VSTAR',
      number: 'GG69',
      printed_number: 'GG69/GG70',
      expansion: { name: 'Crown Zenith Galarian Gallery' },
      images: [{ type: 'front', large: 'https://images.example.com/giratina.png' }],
      variants: [{ name: 'normal', prices: [{ condition: 'NM', type: 'raw', currency: 'USD', low: 146.69 }] }],
    },
    status: 'priced',
  },
  {
    nameQuery: 'name:"Pikachu"',
    providerCard: {
      id: 'swsh11tg-TG05',
      name: 'Pikachu',
      number: 'TG05',
      printed_number: 'TG05/TG30',
      expansion: { name: 'Lost Origin Trainer Gallery' },
      images: [{ type: 'front', large: 'https://images.example.com/pikachu.png' }],
      variants: [],
    },
    status: 'no_price',
  },
  {
    nameQuery: 'name:"ダーテング"',
    providerCard: {
      ...SHIFTRY,
      expansion: { name: 'Wild Force' },
      images: [{ type: 'front', large: 'https://images.example.com/shiftry.png' }],
    },
    status: 'priced',
  },
] as const satisfies { nameQuery: string; providerCard: ScrydexRawCard; status: string }[];

describe('Scrydex search through the authenticated pricing API', () => {
  integrationTest('shares the exact One Piece lookup across number spellings', async ({ createApp, user }) => {
    const printing = {
      id: 'OP09-069',
      name: 'Test card',
      number: '69',
      printed_number: 'OP09-069',
      language_code: 'EN',
      expansion: { id: 'OP09', name: 'Emperors in the New World' },
    } satisfies ScrydexRawCard;

    const search = createSearchApp({
      game: 'one_piece',
      createApp,
      user,
      expectedQuery: '!id:OP09-069',
      cards: [printing],
    });

    const alias = await search.request('9 . -- 69', '');
    const canonical = await search.request('OP09-069', '');
    expect(alias.status).toBe(200);
    expect(canonical.status).toBe(200);
    const { entries } = PricingSearchResponseSchema.parse(await alias.json());
    expect(entries).toMatchObject([{ card_number: 'OP09-069' }]);
    expect(PricingSearchResponseSchema.parse(await canonical.json()).entries.map(card => card.id)).toEqual(
      entries.map(card => card.id),
    );
    expect(search.transport.queries).toEqual(['!id:OP09-069']);
  });

  integrationTest(
    'finds the same printing through spaced and hyphenated names despite a cached miss',
    async ({ createApp, user, db }) => {
      const matchingCard = {
        id: 'sm35-72',
        name: 'Mewtwo-GX',
        number: '72',
        printed_number: '72/73',
        language_code: 'EN',
        expansion: { name: 'Shining Legends' },
      } satisfies ScrydexRawCard;

      const spaced = '((name:"Mewtwo GX" OR name:"Mewtwo-GX") AND !printed_number:"72/73") AND (!language_code:EN)';
      const hyphenated = '((name:"Mewtwo-GX" OR name:"Mewtwo GX") AND !printed_number:"72/73") AND (!language_code:EN)';

      const search = createSearchApp({
        createApp,
        user,
        game: 'pokemon',
        expectedQuery: [spaced, hyphenated],
        cards: [matchingCard],
      });

      await db.insert(cardPriceSearch).values({
        game: 'pokemon',
        pricingSource: 'scrydex_real',
        queryKey: searchPageKey('pokemon|v5|languages-v1|en|mewtwo gx 72/73', 0),
        pricedOn: todayUTC(),
        pricingCardIds: [],
      });

      const first = await search.request('Mewtwo GX 72/73', 'en');
      const second = await search.request('Mewtwo-GX 72/73', 'en');
      expect(first.status).toBe(200);
      expect(second.status).toBe(200);

      const results = PricingSearchResponseSchema.parse(await first.json());
      const printing = PricedCardSchema.parse(results.entries[0]);
      const alternateResults = PricingSearchResponseSchema.parse(await second.json());

      expect(results.entries).toMatchObject([{ name: matchingCard.name, card_number: matchingCard.printed_number }]);
      expect(alternateResults.entries).toMatchObject([
        { id: printing.id, name: matchingCard.name, card_number: matchingCard.printed_number },
      ]);
      expect(search.transport.queries).toEqual([spaced, hyphenated]);
    },
  );

  integrationTest(
    'caches Xerneas variants from provider search and refreshes the selected reverse holofoil',
    async ({ createApp, db, user, authenticatedHeaders }) => {
      const paths: string[] = [];

      const pricingClient = createTestScrydexClient(async input => {
        const url = new URL(input instanceof Request ? input.url : input.toString());
        paths.push(url.pathname);

        if (url.pathname === '/pokemon/v1/cards') {
          return Response.json({ data: [XERNEAS] });
        }

        expect(url.pathname).toBe('/pokemon/v1/cards/swsh8a_ja-12');

        return Response.json({
          data: {
            ...XERNEAS,
            variants: [
              XERNEAS.variants[0],
              {
                name: 'reverseHolofoil',
                prices: [{ condition: 'NM', type: 'raw', currency: 'USD', low: 10, market: 11 }],
              },
            ],
          },
        });
      }, {});

      const app = createApp({ pricingClient });
      const path = `${SEARCH_PRICING_ROUTE_PATH}?game=pokemon&query=012%2F028&search_by=card`;
      const oldCacheKey = queryKey('pokemon', XERNEAS.printed_number, { languages: [], searchBy: 'card' });
      await db.insert(cardPriceSearch).values({
        game: 'pokemon',
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
        queryKey: `page-v1|0|${oldCacheKey}`,
        pricedOn: todayUTC(),
        pricingCardIds: [],
      });

      const first = await app.request(path, { headers: authenticatedHeaders });
      expect(first.status).toBe(200);
      const results = PricingSearchResponseSchema.parse(await first.json());
      expect(results.entries.map(({ variant_name }) => variant_name)).toEqual(['holofoil', 'reverseHolofoil']);
      const [holofoil, reverse] = results.entries;
      assert(holofoil != null && reverse != null);
      expect(reverse.variant_group_key).toBe(holofoil.variant_group_key);
      expect(reverse.printing_key).not.toBe(holofoil.printing_key);
      expect(reverse.image_url).toEqual(expect.any(String));
      expect(reverse.image_url).toBe(holofoil.image_url);
      const cached = await app.request(path, { headers: authenticatedHeaders });
      expect(cached.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await cached.json())).toEqual(results);
      expect(paths).toEqual(['/pokemon/v1/cards']);

      const saved = await createTestCard(app, user.sessionToken, {
        game: 'pokemon',
        name: XERNEAS.name,
        set_name: XERNEAS.expansion.name,
        card_number: XERNEAS.printed_number,
        priced_card_id: reverse.id,
        purchases: [{ condition: 'near_mint', quantity: 1, purchase_price: null, currency: null }],
      });

      expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
        pricingCardId: 'swsh8a_ja-12|variant|reverseholofoil',
      });

      await db.update(cardPrice).set({ pricedOn: '2025-01-01' }).where(eq(cardPrice.pricedOn, todayUTC()));
      const refreshed = await requestOwnedPrices(app, authenticatedHeaders, [saved.id]);
      expect(refreshed.status).toBe(200);
      expect(OwnedCardPricesSchema.parse(await refreshed.json()).prices).toMatchObject([
        { id: saved.id, price: { priced_card: { variant_name: 'reverseHolofoil', market: { market: 11 } } } },
      ]);
      expect(paths).toEqual(['/pokemon/v1/cards', '/pokemon/v1/cards/swsh8a_ja-12']);
    },
  );

  integrationTest(
    'caches Zoro variants and refreshes the exact version saved to the collection',
    async ({ createApp, user, db, authenticatedHeaders }) => {
      const foil = {
        name: 'foil',
        images: [{ type: 'front', large: 'https://images.example.com/zoro-foil.png' }],
        prices: [{ condition: 'NM', type: 'raw', currency: 'USD', market: 4 }],
      };

      const alternate = {
        name: 'altArt',
        artist: 'Akira Egawa',
        images: [{ type: 'front', large: 'https://images.example.com/zoro-alt.png' }],
        prices: [{ condition: 'NM', type: 'raw', currency: 'USD', market: 220 }],
      };

      const zoro = {
        id: 'OP01-025',
        name: 'Roronoa Zoro',
        printed_number: 'OP01-025',
        expansion: { name: 'Romance Dawn' },
        variants: [alternate, foil, { name: 'treasureCupStamp' }],
      } satisfies ScrydexRawCard;

      const paths: string[] = [];
      let variants = zoro.variants;

      const pricingClient = createTestScrydexClient(async input => {
        const url = new URL(input instanceof Request ? input.url : input.toString());
        paths.push(url.pathname);

        if (url.pathname.endsWith('/cards')) {
          expect(url.searchParams.get('q')).toBe('!id:OP01-025');

          return Response.json({ data: [zoro] });
        }

        expect(url.pathname).toBe('/onepiece/v1/cards/OP01-025');

        return Response.json({ data: { ...zoro, variants } });
      }, {});

      const app = createApp({ pricingClient });
      const path = `${SEARCH_PRICING_ROUTE_PATH}?game=one_piece&query=OP01-025&search_by=card`;
      const first = await app.request(path, { headers: authenticatedHeaders });
      expect(first.status).toBe(200);
      const page = PricingSearchResponseSchema.parse(await first.json());
      const [base, alt, unpriced] = page.entries;
      assert(base != null && alt != null && unpriced != null);
      expect(page.entries).toHaveLength(3);
      expect(page.next_cursor).toBeNull();
      expect(page.entries.map(match => match.card_number)).toEqual(['OP01-025', 'OP01-025', 'OP01-025']);
      expect(new Set(page.entries.map(match => match.id)).size).toBe(3);
      expect(base).toMatchObject({ variant_name: 'foil', market: { market: 4 } });
      expect(alt).toMatchObject({ variant_name: 'altArt', illustrator: 'Akira Egawa', market: { market: 220 } });
      expect(base.image_url).toEqual(expect.any(String));
      expect(alt.image_url).toEqual(expect.any(String));
      expect(base.image_url).not.toBe(alt.image_url);
      expect(unpriced).toMatchObject({ variant_name: 'treasureCupStamp' });
      expect(unpriced.market).toBeUndefined();
      const cached = await app.request(path, { headers: authenticatedHeaders });
      expect(cached.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await cached.json())).toEqual(page);
      expect(paths).toEqual(['/onepiece/v1/cards']);

      const payload = {
        game: 'one_piece',
        name: zoro.name,
        set_name: zoro.expansion.name,
        card_number: zoro.printed_number,
        purchases: [{ condition: 'near_mint', quantity: 1, purchase_price: null, currency: null }],
      } satisfies Parameters<typeof createCardRequest>[2];

      const saved = await createTestCard(app, user.sessionToken, { ...payload, priced_card_id: alt.id });
      const defaultCard = await createTestCard(app, user.sessionToken, { ...payload, priced_card_id: base.id });
      expect(saved.price.priced_card?.image_url).toBe(alt.image_url);
      expect(defaultCard.price.priced_card?.image_url).toBe(base.image_url);
      expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
        pricingCardId: 'OP01-025|variant|altart',
      });
      expect(await db.query.card.findFirst({ where: { id: defaultCard.id } })).toMatchObject({
        pricingCardId: 'OP01-025',
      });

      // Age the cached rows to exercise the next day's lookup while keeping the selected UUID valid.
      await db.update(cardPrice).set({ pricedOn: '2025-01-01' }).where(eq(cardPrice.pricedOn, todayUTC()));
      variants = [foil, { ...alternate, prices: [{ condition: 'NM', type: 'raw', currency: 'USD', market: 230 }] }];
      const refreshed = await requestOwnedPrices(app, authenticatedHeaders, [saved.id, defaultCard.id]);
      expect(refreshed.status).toBe(200);
      const entries = OwnedCardPricesSchema.parse(await refreshed.json()).prices;
      expect(entries.find(entry => entry.id === saved.id)?.price.priced_card).toMatchObject({
        variant_name: 'altArt',
        image_url: alt.image_url,
        market: { market: 230 },
      });
      expect(entries.find(entry => entry.id === defaultCard.id)?.price.priced_card?.variant_name).toBe('foil');

      variants = [foil];
      await db.delete(cardPrice).where(eq(cardPrice.pricedOn, todayUTC()));
      const missing = await requestOwnedPrices(app, authenticatedHeaders, [saved.id, defaultCard.id]);
      expect(missing.status).toBe(200);
      expect(
        OwnedCardPricesSchema.parse(await missing.json()).prices.find(entry => entry.id === saved.id)?.price,
      ).toMatchObject({ status: 'no_match' });
    },
  );

  integrationTest(
    'replaces a cached Sleeptids Standard row and refreshes the selected illustration',
    async ({ createApp, user, db, authenticatedHeaders }) => {
      const pricedOn = todayUTC();
      const variantIDs = SLEEPTIDS.variants.map(variant => `OP18-093|variant|${variant.name.toLowerCase()}`);
      const oldPricingCardIds = [SLEEPTIDS.id, ...variantIDs];
      await db.insert(cardPrice).values(
        oldPricingCardIds.map(pricingCardId => ({
          game: CARD_GAME_MAP.ONE_PIECE,
          pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
          pricingCardId,
          cardNumber: SLEEPTIDS.printed_number,
          name: SLEEPTIDS.name,
          pricedOn,
          prices: { setName: SLEEPTIDS.expansion.name },
        })),
      );

      await db.insert(cardPriceSearch).values({
        game: CARD_GAME_MAP.ONE_PIECE,
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
        queryKey: searchPageKey('one_piece|v3|op18-093', 0),
        pricedOn,
        pricingCardIds: oldPricingCardIds,
      });

      const paths: string[] = [];

      const pricingClient = createTestScrydexClient(async input => {
        const url = new URL(input instanceof Request ? input.url : input.toString());
        paths.push(url.pathname);

        return Response.json({
          data: url.pathname.endsWith('/cards') ? [SLEEPTIDS] : SLEEPTIDS,
        });
      }, {});

      const app = createApp({ pricingClient });
      const path = `${SEARCH_PRICING_ROUTE_PATH}?game=${CARD_GAME_MAP.ONE_PIECE}&query=OP18-093&search_by=card`;
      const first = await app.request(path, { headers: authenticatedHeaders });
      expect(first.status).toBe(200);
      const page = PricingSearchResponseSchema.parse(await first.json());
      expect(page.next_cursor).toBeNull();
      expect(page.entries).toMatchObject(
        SLEEPTIDS_ILLUSTRATIONS.map(({ name, image, market }) => ({
          variant_name: name,
          image_url: proxyURLForOriginURL(image, 'http://localhost:8080'),
          market: { market },
        })),
      );
      expect(
        await db.query.cardPriceSearch.findFirst({ where: { queryKey: searchPageKey('one_piece|v5|op18-093', 0) } }),
      ).toMatchObject({ pricingCardIds: variantIDs });

      const cached = await app.request(path, { headers: authenticatedHeaders });
      expect(cached.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await cached.json())).toEqual(page);
      expect(paths).toEqual(['/onepiece/v1/cards']);

      const selected = page.entries[1];
      assert(selected != null);

      const saved = await createTestCard(app, user.sessionToken, {
        game: CARD_GAME_MAP.ONE_PIECE,
        name: SLEEPTIDS.name,
        set_name: SLEEPTIDS.expansion.name,
        card_number: SLEEPTIDS.printed_number,
        priced_card_id: selected.id,
        purchases: [{ condition: 'near_mint', quantity: 1, purchase_price: null, currency: null }],
      });

      expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
        pricingCardId: 'OP18-093|variant|mangaillustration2',
      });

      await db.update(cardPrice).set({ pricedOn: '2025-01-01' }).where(eq(cardPrice.pricedOn, pricedOn));
      const refreshed = await requestOwnedPrices(app, authenticatedHeaders, [saved.id]);
      expect(refreshed.status).toBe(200);
      expect(OwnedCardPricesSchema.parse(await refreshed.json()).prices).toMatchObject([
        {
          id: saved.id,
          price: {
            priced_card: { variant_name: 'mangaIllustration2', image_url: selected.image_url, market: { market: 2 } },
          },
        },
      ]);
      expect(paths).toEqual(['/onepiece/v1/cards', '/onepiece/v1/cards/OP18-093']);
    },
  );

  integrationTest(
    'leaves an unlinked One Piece card unlinked when only named variants match',
    async ({ createApp, user, db, authenticatedHeaders }) => {
      const search = createSearchApp({
        createApp,
        user,
        game: CARD_GAME_MAP.ONE_PIECE,
        expectedQuery: 'name:"Sleeptids" AND !id:OP18-093',
        cards: [SLEEPTIDS],
      });

      const [unlinked] = await db
        .insert(card)
        .values({
          userId: user.userId,
          game: CARD_GAME_MAP.ONE_PIECE,
          name: SLEEPTIDS.name,
          cardNumber: SLEEPTIDS.printed_number,
          setName: SLEEPTIDS.expansion.name,
        })
        .returning();

      assert(unlinked != null);

      const response = await requestOwnedPrices(search.app, authenticatedHeaders, [unlinked.id]);

      expect(response.status).toBe(200);
      expect(OwnedCardPricesSchema.parse(await response.json()).prices).toMatchObject([
        { id: unlinked.id, price: { status: 'no_match' } },
      ]);
      expect(await db.query.card.findFirst({ where: { id: unlinked.id } })).toMatchObject({ pricingCardId: null });
      expect(search.transport.queries).toEqual(['name:"Sleeptids" AND !id:OP18-093']);
    },
  );

  integrationTest(
    'follows Scrydex search pages and caches each continuation independently',
    async ({ createApp, user, db }) => {
      const cards = Array.from({ length: 135 }, (_, index) => ({
        id: `pikachu-${index + 1}`,
        name: 'Pikachu VMAX',
        number: String(index + 1),
      }));

      await db.insert(cardPriceSearch).values({
        game: 'pokemon',
        pricingSource: 'scrydex_real',
        queryKey: queryKey('pokemon', 'Pikachu VMAX', { languages: [], searchBy: 'card' }),
        pricedOn: todayUTC(),
        pricingCardIds: cards.slice(0, 20).map(card => card.id),
      });

      const transport = vi.fn<typeof fetch>().mockImplementation(async input => {
        const url = new URL(input instanceof Request ? input.url : input.toString());
        const size = Number(url.searchParams.get('page_size'));
        const start = (Number(url.searchParams.get('page')) - 1) * size;

        return Response.json({ data: cards.slice(start, start + size), total_count: cards.length });
      });

      const app = createApp({ pricingClient: createTestScrydexClient(transport, {}) });
      const headers = sessionHeaders(user.sessionToken);
      const url = `${SEARCH_PRICING_ROUTE_PATH}?game=pokemon&query=Pikachu%20VMAX&search_by=card`;

      const first = await app.request(url, { headers });
      expect(first.status).toBe(200);
      const page = PricingSearchResponseSchema.parse(await first.json());
      expect(page.entries.map(card => card.card_number)).toEqual(cards.slice(0, 100).map(card => card.number));
      expect(page.next_cursor).toEqual(expect.any(String));

      const nextURL = `${url}&cursor=${page.next_cursor}`;
      const second = await app.request(nextURL, { headers });
      expect(second.status).toBe(200);
      const last = PricingSearchResponseSchema.parse(await second.json());
      expect(last.entries.map(card => card.card_number)).toEqual(cards.slice(100).map(card => card.number));
      expect(last.next_cursor).toBeNull();

      const repeatedFirst = await app.request(url, { headers });
      const repeatedSecond = await app.request(nextURL, { headers });
      expect(await repeatedFirst.json()).toEqual(page);
      expect(await repeatedSecond.json()).toEqual(last);

      const requestedURLs = transport.mock.calls.map(
        ([input]) => new URL(input instanceof Request ? input.url : input.toString()),
      );

      expect(requestedURLs.map(url => url.searchParams.get('page'))).toEqual(['1', '2']);
      expect(requestedURLs.map(url => url.searchParams.get('q'))).toEqual([
        '(name:"Pikachu VMAX" OR name:"Pikachu-VMAX")',
        '(name:"Pikachu VMAX" OR name:"Pikachu-VMAX")',
      ]);

      await expectValidationIssueForField(await app.request(`${url}&cursor=invalid!`, { headers }), 'cursor');
      await expectValidationIssueForField(await app.request(`${nextURL}&languages=ja`, { headers }), 'cursor');
      expect(transport).toHaveBeenCalledTimes(2);
    },
  );

  integrationTest(
    'saves the selected artwork when the same name and number are ambiguous',
    async ({ createApp, user, db }) => {
      const alternate = {
        ...CHI_YU,
        id: 'sv2-alt-259',
        images: [{ type: 'front', large: 'https://images.example.com/other-chi-yu.png' }],
      };

      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: '!printed_number:"259/193"',
        cards: [alternate, CHI_YU],
      });

      const results = PricingSearchResponseSchema.parse(await (await search.request('259/193', '')).json());
      const expectedImage = proxyURLForOriginURL(CHI_YU_IMAGE, 'http://localhost:8080');
      const selected = results.entries.find(match => match.image_url === expectedImage);
      assert(selected != null);

      const saved = await createTestCard(search.app, user.sessionToken, {
        ...CHI_YU_PAYLOAD,
        priced_card_id: selected.id,
      });

      expect(saved.price).toMatchObject({ status: 'no_price', priced_card: { image_url: expectedImage } });
      expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
        pricingCardId: CHI_YU.id,
        pricingSource: 'scrydex_real',
      });

      const headers = sessionHeaders(user.sessionToken);
      const list = await search.app.request(LIST_CARDS_ROUTE_PATH, { headers });
      expect(CardsListResponseSchema.parse(await list.json()).entries).toMatchObject([
        { id: saved.id, artwork_url: saved.price.priced_card?.image_url },
      ]);
      expect(search.transport.queries).toEqual(['!printed_number:"259/193"']);

      const replacement = results.entries.find(match => match.id !== selected.id);
      assert(replacement != null);

      const update = await search.app.request(`${LIST_CARDS_ROUTE_PATH}/${saved.id}`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({ ...ownershipPayload(CHI_YU_PAYLOAD), priced_card_id: replacement.id }),
      });

      expect(update.status).toBe(400);
      expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
        pricingCardId: CHI_YU.id,
      });

      const wrongPrinting = await postCard(
        search.app,
        headers,
        JSON.stringify({
          ...ownershipPayload(CHI_YU_PAYLOAD),
          priced_card_id: selected.id,
          set_name: 'Other Set',
        }),
      );

      expect(wrongPrinting.status).toBe(400);

      const unknown = await postCard(
        search.app,
        headers,
        JSON.stringify({
          ...ownershipPayload(CHI_YU_PAYLOAD),
          priced_card_id: '550e8400-e29b-41d4-a716-446655440000',
        }),
      );

      expect(unknown.status).toBe(400);
      expect(await db.$count(card)).toBe(1);
    },
  );

  integrationTest('recovers an existing unlinked card after a number-only search', async ({ createApp, user, db }) => {
    const search = createSearchApp({
      game: 'pokemon',
      createApp,
      user,
      expectedQuery: '!printed_number:"259/193"',
      cards: [CHI_YU],
    });

    const [saved] = await db
      .insert(card)
      .values({
        userId: user.userId,
        game: CHI_YU_PAYLOAD.game,
        name: CHI_YU_PAYLOAD.name,
        setName: CHI_YU_PAYLOAD.set_name,
        cardNumber: CHI_YU_PAYLOAD.card_number,
      })
      .returning();

    assert(saved != null);

    const firstPrice = await requestOwnedPrices(search.app, sessionHeaders(user.sessionToken), [saved.id]);
    expect(OwnedCardPricesSchema.parse(await firstPrice.json()).prices[0]?.price.status).toBe('no_match');

    const results = PricingSearchResponseSchema.parse(await (await search.request('259/193', '')).json());
    expect(results.entries).toHaveLength(1);
    const list = await requestOwnedPrices(search.app, sessionHeaders(user.sessionToken), [saved.id]);
    expect(OwnedCardPricesSchema.parse(await list.json()).prices).toMatchObject([
      { id: saved.id, price: { status: 'no_price', priced_card: { image_url: results.entries[0]?.image_url } } },
    ]);
    expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({ pricingCardId: CHI_YU.id });
    expect(search.transport.queries).toEqual([
      '(name:"Chi-Yu ex" OR name:"Chi Yu ex" OR name:"Chi-Yu-ex" OR name:"Chi Yu-ex") AND !printed_number:"259/193"',
      '!printed_number:"259/193"',
    ]);
  });

  for (const { nameQuery, providerCard, status } of PRINTED_NUMBER_CASES) {
    integrationTest(
      `preserves artwork when saving and listing ${providerCard.printed_number} with ${status} pricing`,
      async ({ createApp, user, db }) => {
        const expectedQuery = `${nameQuery} AND !printed_number:"${providerCard.printed_number}"`;

        const search = createSearchApp({
          game: 'pokemon',
          createApp,
          user,
          expectedQuery: [nameQuery, expectedQuery],
          cards: [providerCard],
        });

        const first = await search.request(providerCard.name, '');

        expect(first.status).toBe(200);
        const searched = PricingSearchResponseSchema.parse(await first.json());
        expect(searched.entries).toHaveLength(1);
        const match = PricedCardSchema.parse(searched.entries[0]);

        const created = await createCardRequest(search.app, search.user.sessionToken, {
          game: 'pokemon',
          name: match.name,
          priced_card_id: match.id,
          set_name: providerCard.expansion.name,
          card_number: match.card_number,
          purchases: [{ condition: 'near_mint', quantity: 1, purchase_price: null, currency: null }],
        });

        expect(created.status).toBe(201);
        const saved = CardWithPriceSchema.parse(await created.json());
        const expectedImage = proxyURLForOriginURL(providerCard.images[0].large, 'http://localhost:8080');
        expect(match).toMatchObject({ card_number: providerCard.printed_number, image_url: expectedImage });
        expect(saved.price).toMatchObject({
          status,
          priced_card: { id: match.id, card_number: providerCard.printed_number, image_url: expectedImage },
        });
        expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
          pricingCardId: providerCard.id,
          pricingSource: 'scrydex_real',
        });

        const listed = await search.app.request(LIST_CARDS_ROUTE_PATH, {
          headers: sessionHeaders(search.user.sessionToken),
        });

        expect(listed.status).toBe(200);
        const collection = CardsListResponseSchema.parse(await listed.json());
        expect(collection.entries).toHaveLength(1);
        expect(collection.entries[0]).toMatchObject({ id: saved.id, artwork_url: saved.price.priced_card?.image_url });

        const repeated = await search.app.request(LIST_CARDS_ROUTE_PATH, {
          headers: sessionHeaders(search.user.sessionToken),
        });

        expect(repeated.status).toBe(200);
        expect(CardsListResponseSchema.parse(await repeated.json())).toEqual(collection);
        expect(search.transport.queries).toEqual([nameQuery]);
      },
    );

    integrationTest(
      `recovers an unlinked ${providerCard.printed_number} collection entry despite a v3 empty cache`,
      async ({ createApp, user, db }) => {
        const expectedQuery = `${nameQuery} AND !printed_number:"${providerCard.printed_number}"`;
        const search = createSearchApp({ game: 'pokemon', createApp, user, expectedQuery, cards: [providerCard] });

        const [owned] = await db
          .insert(card)
          .values({
            userId: search.user.userId,
            game: 'pokemon',
            name: providerCard.name,
            setName: providerCard.expansion.name,
            cardNumber: providerCard.printed_number,
          })
          .returning({ id: card.id });

        assert(owned != null);
        await db.insert(cardPriceSearch).values({
          game: 'pokemon',
          pricingSource: 'scrydex_real',
          queryKey: `pokemon|v3|${providerCard.name.toLowerCase()} ${providerCard.printed_number.toLowerCase()}`,
          pricedOn: todayUTC(),
          pricingCardIds: [],
        });

        const response = await requestOwnedPrices(search.app, sessionHeaders(search.user.sessionToken), [owned.id]);

        expect(response.status).toBe(200);
        expect(OwnedCardPricesSchema.parse(await response.json()).prices).toMatchObject([
          {
            id: owned.id,
            price: {
              status,
              priced_card: {
                image_url: proxyURLForOriginURL(providerCard.images[0].large, 'http://localhost:8080'),
              },
            },
          },
        ]);
        expect(await db.query.card.findFirst({ where: { userId: search.user.userId } })).toMatchObject({
          pricingCardId: providerCard.id,
          pricingSource: 'scrydex_real',
        });
        expect(search.transport.queries).toEqual([expectedQuery]);
      },
    );
  }

  for (const { languages, oldKey, expectedQuery } of [
    { languages: '', oldKey: 'pokemon|v3|gg69/gg70', expectedQuery: '!printed_number:"GG69/GG70"' },
    {
      languages: 'en',
      oldKey: 'pokemon|v3|languages-v1|en|gg69/gg70',
      expectedQuery: '(!printed_number:"GG69/GG70") AND (!language_code:EN)',
    },
  ]) {
    integrationTest(
      `finds lowercase prefixed printed numbers despite a v3 empty cache with languages=${languages}`,
      async ({ createApp, user, db }) => {
        await db.insert(cardPriceSearch).values({
          game: 'pokemon',
          pricingSource: 'scrydex_real',
          queryKey: oldKey,
          pricedOn: todayUTC(),
          pricingCardIds: [],
        });

        const search = createSearchApp({
          game: 'pokemon',
          createApp,
          user,
          expectedQuery,
          cards: [PRINTED_NUMBER_CASES[0].providerCard],
        });

        const response = await search.request('gg69/gg70', languages);
        expect(response.status).toBe(200);
        expect(PricingSearchResponseSchema.parse(await response.json()).entries).toMatchObject([
          { name: 'Giratina VSTAR', card_number: 'GG69/GG70', image_url: expect.any(String) },
        ]);
        expect(search.transport.queries).toEqual([expectedQuery]);
      },
    );
  }

  integrationTest('keeps prefixed printed denominators exact', async ({ createApp, user }) => {
    const search = createSearchApp({
      game: 'pokemon',
      createApp,
      user,
      expectedQuery: '!printed_number:"GG69/GG70"',
      cards: [PRINTED_NUMBER_CASES[0].providerCard],
    });

    const response = await search.request('GG69/GG71', '');
    expect(response.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await response.json())).toEqual({ entries: [], next_cursor: null });
    expect(search.transport.queries).toEqual(['!printed_number:"GG69/GG71"']);
  });

  for (const { query, expectedQuery } of [
    { query: 'p-110', expectedQuery: '!id:P-110' },
    { query: 'Monkey.D.Luffy P-110', expectedQuery: 'name:"Monkey.D.Luffy" AND !id:P-110' },
  ]) {
    integrationTest(
      `finds the anniversary promo using ${query} without requiring base-variant pricing`,
      async ({ createApp, user }) => {
        const search = createSearchApp({
          createApp,
          user,
          game: CARD_GAME_MAP.ONE_PIECE,
          expectedQuery,
          cards: [LUFFY_PROMO],
        });

        const response = await search.request(query, '');

        expect(response.status).toBe(200);

        const body = PricingSearchResponseSchema.parse(await response.json());
        expect(body.entries.map(match => match.variant_name)).toEqual([
          'fourthAnniversaryStamp',
          'fourthAnniversaryWinnerStamp',
        ]);
        expect(body.entries.every(match => match.card_number === 'P-110')).toBe(true);
        expect(body.entries[0]?.market?.market).toBe(20);
        expect(body.entries[1]).not.toHaveProperty('market');
        expect(body.entries[1]).not.toHaveProperty('headline');
        expect(search.transport.paths).toEqual(['/onepiece/v1/cards']);
        expect(search.transport.queries).toEqual([expectedQuery]);
      },
    );
  }

  integrationTest(
    'sums search ownership across collection locations for only the signed-in account and exact variant',
    async ({ createApp, createUser, user, authenticatedHeaders }) => {
      const other = await createUser({});
      const otherHeaders = sessionHeaders(other.sessionToken);

      const search = createSearchApp({
        createApp,
        user,
        game: CARD_GAME_MAP.ONE_PIECE,
        expectedQuery: '!id:P-110',
        cards: [LUFFY_PROMO],
      });

      const request = async (headers: Headers) => {
        const query = new URLSearchParams({ game: CARD_GAME_MAP.ONE_PIECE, query: 'p-110', search_by: 'card' });
        const response = await search.app.request(`${SEARCH_PRICING_ROUTE_PATH}?${query}`, { headers });

        expect(response.status).toBe(200);
        expect(response.headers.get('cache-control')).toBe('private, no-store');

        return PricingSearchResponseSchema.parse(await response.json()).entries;
      };

      const [stamp, winner] = await request(authenticatedHeaders);
      assert(stamp != null && winner != null);
      expect(stamp.owned_condition_quantities).toEqual([]);
      expect(winner.owned_condition_quantities).toEqual([]);

      const binder = await createTestCollection(search.app, authenticatedHeaders, {
        name: 'Promos',
        kind: COLLECTION_KIND_MAP.REGULAR,
      });

      const unfiled = await createTestCard(search.app, user.sessionToken, {
        ...validCardPayload,
        priced_card_id: stamp.id,
      });

      await createTestCard(search.app, user.sessionToken, {
        ...validCardPayload,
        priced_card_id: stamp.id,
        collection_id: binder.id,
        purchases: [{ condition: 'near_mint', quantity: 999, purchase_price: null, currency: null }],
      });

      await createTestCard(search.app, other.sessionToken, {
        ...validCardPayload,
        priced_card_id: winner.id,
        purchases: [{ condition: 'excellent', quantity: 7, purchase_price: null, currency: null }],
      });

      expect((await request(authenticatedHeaders)).map(card => card.owned_condition_quantities)).toEqual([
        [
          { condition: 'near_mint', quantity: 1001 },
          { condition: 'played', quantity: 1 },
        ],
        [],
      ]);
      expect((await request(otherHeaders)).map(card => card.owned_condition_quantities)).toEqual([
        [],
        [{ condition: 'excellent', quantity: 7 }],
      ]);

      const deleted = await search.app.request('/app-api/cards', {
        method: 'DELETE',
        headers: authenticatedHeaders,
        body: JSON.stringify({ card_ids: [unfiled.id] }),
      });

      expect(deleted.status).toBe(200);
      expect((await request(authenticatedHeaders)).map(card => card.owned_condition_quantities)).toEqual([
        [{ condition: 'near_mint', quantity: 999 }],
        [],
      ]);
      expect(search.transport.queries).toEqual(['!id:P-110']);
    },
  );

  integrationTest(
    'bypasses the old empty promo cache and reuses the corrected result',
    async ({ createApp, user, db }) => {
      await db.insert(cardPriceSearch).values({
        game: CARD_GAME_MAP.ONE_PIECE,
        pricingSource: 'scrydex_real',
        queryKey: searchPageKey('one_piece|v2|p-110', 0),
        pricedOn: todayUTC(),
        pricingCardIds: [],
      });

      const search = createSearchApp({
        createApp,
        user,
        game: CARD_GAME_MAP.ONE_PIECE,
        expectedQuery: '!id:P-110',
        cards: [LUFFY_PROMO],
      });

      const first = await search.request('p-110', '');

      expect(first.status).toBe(200);

      const body = PricingSearchResponseSchema.parse(await first.json());
      expect(body.entries).toHaveLength(2);
      expect(await db.query.cardPrice.findFirst({ where: { pricingCardId: 'P-110' } })).toBeUndefined();
      expect(
        await db.query.cardPriceSearch.findFirst({ where: { queryKey: searchPageKey('one_piece|v5|p-110', 0) } }),
      ).toMatchObject({
        pricingCardIds: ['P-110|variant|fourthanniversarystamp', 'P-110|variant|fourthanniversarywinnerstamp'],
      });

      const second = await search.request(' P-110 ', 'en');

      expect(second.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await second.json())).toEqual(body);
      expect(search.transport.queries).toEqual(['!id:P-110']);
      expect(await db.query.cardPriceSearch.findMany()).toHaveLength(2);
    },
  );

  integrationTest('keeps an empty provider promo search empty', async ({ createApp, user, db }) => {
    const search = createSearchApp({
      createApp,
      user,
      game: 'one_piece',
      expectedQuery: '!id:P-110',
      cards: [],
    });

    const response = await search.request('p-110', '');

    expect(response.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await response.json())).toEqual({ entries: [], next_cursor: null });
    expect(search.transport.queries).toEqual(['!id:P-110']);
    expect(await db.query.cardPrice.findMany()).toEqual([]);
  });

  for (const { languages, oldKey, expectedQuery } of [
    { languages: '', oldKey: 'pokemon|v2|mep 056', expectedQuery: MEP_AND_NUMBER },
    {
      languages: 'en',
      oldKey: 'pokemon|languages-v1|en|mep 056',
      expectedQuery: `(${MEP_AND_NUMBER}) AND (!language_code:EN)`,
    },
  ]) {
    integrationTest(
      `finds Torchic by MEP promo code despite an old empty cache with languages=${languages}`,
      async ({ createApp, user, db }) => {
        await db.insert(cardPriceSearch).values({
          game: 'pokemon',
          pricingSource: 'scrydex_real',
          queryKey: oldKey,
          pricedOn: todayUTC(),
          pricingCardIds: [],
        });
        const search = createSearchApp({ game: 'pokemon', createApp, user, expectedQuery, cards: [TORCHIC_PROMO] });
        const first = await search.request('mep 056', languages);

        expect(first.status).toBe(200);

        const body = PricingSearchResponseSchema.parse(await first.json());
        expect(body.entries).toMatchObject([
          { game: 'pokemon', name: 'Torchic', card_number: '056', set_name: 'Mega Evolution Black Star Promos' },
        ]);
        expect(await db.query.cardPrice.findFirst({ where: { pricingCardId: 'mep-56' } })).toMatchObject({
          name: 'Torchic',
          cardNumber: '056',
        });
        expect(
          await db.query.cardPriceSearch.findFirst({
            where: {
              queryKey: searchPageKey(
                queryKey('pokemon', 'mep 056', { languages: parseCardLanguages(languages), searchBy: 'card' }),
                0,
              ),
            },
          }),
        ).toMatchObject({ pricingCardIds: ['mep-56'] });

        const second = await search.request(' MEP   056 ', languages);

        expect(second.status).toBe(200);
        expect(PricingSearchResponseSchema.parse(await second.json())).toEqual(body);
        expect(search.transport.paths).toEqual(['/pokemon/v1/cards']);
        expect(search.transport.queries).toEqual([expectedQuery]);
      },
    );
  }

  integrationTest('applies the English filter before requesting provider results', async ({ createApp, user, db }) => {
    const card = { id: 'sv5-163', name: 'Shiftry', number: '163', language_code: 'EN' };
    const expectedQuery = '(name:"Shiftry") AND (!language_code:EN)';
    const search = createSearchApp({ game: 'pokemon', createApp, user, expectedQuery, cards: [card] });

    const response = await search.request('Shiftry', 'en');

    expect(response.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await response.json()).entries).toHaveLength(1);
    expect(search.transport.queries).toEqual([expectedQuery]);
    expect(
      await db.query.cardPriceSearch.findFirst({
        where: { queryKey: searchPageKey(queryKey('pokemon', 'Shiftry', { languages: ['en'], searchBy: 'card' }), 0) },
      }),
    ).toMatchObject({ pricingCardIds: [card.id] });
  });

  integrationTest('applies the Japanese filter before requesting provider results', async ({ createApp, user, db }) => {
    const card = SHIFTRY;
    const expectedQuery = '(name:"Shiftry") AND (!language_code:JA)';
    const search = createSearchApp({ game: 'pokemon', createApp, user, expectedQuery, cards: [card] });

    const response = await search.request('Shiftry', 'ja');

    expect(response.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await response.json()).entries).toHaveLength(1);
    expect(search.transport.queries).toEqual([expectedQuery]);
    expect(
      await db.query.cardPriceSearch.findFirst({
        where: { queryKey: searchPageKey(queryKey('pokemon', 'Shiftry', { languages: ['ja'], searchBy: 'card' }), 0) },
      }),
    ).toMatchObject({ pricingCardIds: [card.id] });
  });

  integrationTest(
    'finds Japanese Shiftry by set code and printed number and persists its identity',
    async ({ createApp, user, db }) => {
      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: SET_AND_PRINTED_NUMBER,
        cards: [SHIFTRY],
      });

      const response = await search.request('sv5m 072.071', '');

      expect(response.status).toBe(200);
      const { entries } = PricingSearchResponseSchema.parse(await response.json());
      expect(entries).toMatchObject([
        {
          game: 'pokemon',
          name: 'ダーテング',
          english_search_alias: 'Shiftry',
          set_name: 'Wild Force',
          card_number: '072/071',
          headline: { amount: 800, currency: 'JPY' },
        },
      ]);
      const canonical = await search.request('sv5m 072/071', '');
      expect(canonical.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await canonical.json()).entries.map(card => card.id)).toEqual(
        entries.map(card => card.id),
      );
      expect(search.transport.queries).toEqual([SET_AND_PRINTED_NUMBER]);
      expect(search.transport.paths).toEqual(['/pokemon/v1/cards']);
      expect(await db.query.cardPrice.findFirst({ where: { pricingCardId: 'sv5m_ja-72' } })).toMatchObject({
        pricingSource: 'scrydex_real',
        name: 'ダーテング',
        cardNumber: '072/071',
        prices: { setName: 'Wild Force' },
        raw: { ...SHIFTRY, expansion: { ...SHIFTRY.expansion, name: 'Wild Force' } },
      });
      expect(
        await db.query.cardPriceSearch.findFirst({
          where: {
            queryKey: searchPageKey(queryKey('pokemon', 'sv5m 072/071', { languages: [], searchBy: 'card' }), 0),
          },
        }),
      ).toMatchObject({
        pricingSource: 'scrydex_real',
        pricingCardIds: ['sv5m_ja-72'],
      });
    },
  );

  integrationTest('finds a Japanese card by explicit expansion ID and unpadded number', async ({ createApp, user }) => {
    const search = createSearchApp({
      game: 'pokemon',
      createApp,
      user,
      expectedQuery: '!expansion.id:sv5m_ja AND !number:72',
      cards: [SHIFTRY],
    });

    const response = await search.request('  SV5M_JA   072  ', '');

    expect(response.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await response.json()).entries).toMatchObject([
      { name: 'ダーテング', card_number: '072/071' },
    ]);
    expect(search.transport.queries).toEqual(['!expansion.id:sv5m_ja AND !number:72']);
  });

  integrationTest(
    'matches Japanese cards through their English translated name using the provider name index',
    async ({ createApp, user }) => {
      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: 'name:"Shiftry" AND !printed_number:"072/071"',
        cards: [SHIFTRY],
      });

      const response = await search.request('Shiftry 072/071', '');

      expect(response.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await response.json()).entries).toMatchObject([
        { name: 'ダーテング', card_number: '072/071' },
      ]);
      expect(search.transport.queries).toEqual(['name:"Shiftry" AND !printed_number:"072/071"']);
      expect(search.transport.paths).toEqual(['/pokemon/v1/cards']);
    },
  );

  integrationTest(
    'matches native names when the provider has no English translation or market price',
    async ({ createApp, user }) => {
      const nativeCard = { id: 'sv5m_ja-72', name: 'ダーテング', number: '72', printed_number: '072/071' };

      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: 'name:"ダーテング"',
        cards: [nativeCard],
      });

      const response = await search.request('ダーテング', '');

      expect(response.status).toBe(200);
      const body = PricingSearchResponseSchema.parse(await response.json());
      expect(body.entries).toMatchObject([{ name: 'ダーテング', card_number: '072/071' }]);
      expect(body.entries[0]).not.toHaveProperty('headline');
      expect(body.entries[0]).not.toHaveProperty('english_search_alias');
      expect(search.transport.queries).toEqual(['name:"ダーテング"']);
    },
  );

  integrationTest(
    'returns English and Japanese cards together for a name-only search',
    async ({ createApp, user, db }) => {
      const englishCard = {
        id: 'sv5-163',
        name: 'Shiftry',
        number: '163',
        printed_number: '163/162',
        language_code: 'EN',
      };

      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: 'name:"Shiftry"',
        cards: [englishCard, SHIFTRY],
      });

      const response = await search.request('Shiftry', '');

      expect(response.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await response.json()).entries).toMatchObject([
        { name: 'Shiftry', card_number: '163/162' },
        { name: 'ダーテング', card_number: '072/071' },
      ]);
      expect(search.transport.paths).toEqual(['/pokemon/v1/cards']);
      expect(search.transport.queries).toEqual(['name:"Shiftry"']);
      expect(await db.query.cardPrice.findMany()).toHaveLength(2);
    },
  );

  integrationTest('returns no matches when the printed denominator differs', async ({ createApp, user, db }) => {
    const search = createSearchApp({
      game: 'pokemon',
      createApp,
      user,
      expectedQuery: SET_AND_PRINTED_NUMBER,
      cards: [SHIFTRY],
    });

    const response = await search.request('sv5m 072/070', '');

    expect(response.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await response.json())).toEqual({ entries: [], next_cursor: null });
    expect(search.transport.queries).toEqual([
      '(!expansion.id:sv5m OR !expansion.id:sv5m_ja) AND !printed_number:"072/070"',
    ]);
    expect(await db.query.cardPrice.findMany()).toEqual([]);
  });

  integrationTest(
    'reuses persisted search results without another provider request',
    async ({ createApp, user, db }) => {
      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: SET_AND_PRINTED_NUMBER,
        cards: [SHIFTRY],
      });

      const first = await search.request('sv5m 072/071', '');
      expect(first.status).toBe(200);
      const firstBody = PricingSearchResponseSchema.parse(await first.json());
      expect(firstBody.entries[0]).toHaveProperty('set_name', 'Wild Force');

      const second = await search.request(' SV5M   072/071 ', '');

      expect(second.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await second.json())).toEqual(firstBody);
      expect(search.transport.queries).toEqual([SET_AND_PRINTED_NUMBER]);
      expect(await db.query.cardPriceSearch.findMany()).toHaveLength(1);
    },
  );

  integrationTest(
    'refreshes a cached Japanese promo miss using the printed suffix and expansion',
    async ({ createApp, user, db }) => {
      await db.insert(cardPriceSearch).values({
        game: 'pokemon',
        pricingSource: 'scrydex_real',
        queryKey: searchPageKey('pokemon|v4|265/s-p', 0),
        pricedOn: todayUTC(),
        pricingCardIds: [],
      });

      const expectedQuery = '(!printed_number:"265/S-P" OR (!expansion.id:swshp_ja AND !number:265))';

      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery,
        cards: [
          {
            id: 'swshp_ja-265',
            name: 'ピカチュウVMAX',
            number: '265',
            artist: 'AKIRA EGAWA',
            language_code: 'JA',
            expansion: { id: 'swshp_ja', name: 'Sword & Shield Promos' },
            translation: { en: { name: 'Pikachu VMAX' } },
          },
        ],
      });

      const response = await search.request('265/S-P', '');

      expect(response.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await response.json()).entries).toMatchObject([
        { name: 'ピカチュウVMAX', card_number: '265', illustrator: 'AKIRA EGAWA' },
      ]);
      expect(search.transport.queries).toEqual([expectedQuery]);
      expect(
        await db.query.cardPriceSearch.findFirst({ where: { queryKey: searchPageKey('pokemon|v6|265/s-p', 0) } }),
      ).toMatchObject({ pricingCardIds: ['swshp_ja-265'] });
    },
  );

  integrationTest(
    'ignores empty search results cached under the previous query version',
    async ({ createApp, user, db }) => {
      await db.insert(cardPriceSearch).values({
        game: 'pokemon',
        pricingSource: 'scrydex_real',
        queryKey: 'pokemon|sv5m 072/071',
        pricedOn: todayUTC(),
        pricingCardIds: [],
      });

      const search = createSearchApp({
        game: 'pokemon',
        createApp,
        user,
        expectedQuery: SET_AND_PRINTED_NUMBER,
        cards: [SHIFTRY],
      });

      const response = await search.request('sv5m 072/071', '');

      expect(response.status).toBe(200);
      expect(PricingSearchResponseSchema.parse(await response.json()).entries).toHaveLength(1);
      expect(search.transport.queries).toEqual([SET_AND_PRINTED_NUMBER]);
      expect(await db.query.cardPriceSearch.findMany()).toHaveLength(2);
    },
  );
});

interface SearchAppOptions {
  game: CardGame;
  createApp: (overrides: ConstructorParameters<typeof App>[0]) => App['app'];
  user: Awaited<ReturnType<typeof createTestUser>>;
  expectedQuery: string | string[];
  cards: ScrydexRawCard[];
}

function createSearchApp({ createApp, user, expectedQuery, cards, game }: SearchAppOptions) {
  const transport = new ScrydexSearchTransport(
    Array.isArray(expectedQuery) ? expectedQuery : [expectedQuery],
    cards,
    game,
  );

  const pricingClient = createTestScrydexClient(transport.fetch, { baseURL: 'https://scrydex.test' });

  const app = createApp({ pricingClient });

  return {
    app,
    user,
    transport,
    request: (query: string, languages: string) => {
      return app.request(
        `${SEARCH_PRICING_ROUTE_PATH}?${new URLSearchParams({ game, query, languages, search_by: 'card' })}`,
        {
          headers: sessionHeaders(user.sessionToken),
        },
      );
    },
  };
}

class ScrydexSearchTransport {
  readonly queries: string[] = [];
  readonly paths: string[] = [];

  constructor(
    private readonly expectedQueries: string[],
    private readonly cards: ScrydexRawCard[],
    private readonly game: CardGame,
  ) {}

  readonly fetch: typeof fetch = async input => {
    const url = new URL(input instanceof Request ? input.url : input.toString());
    const query = url.searchParams.get('q') ?? '';
    this.queries.push(query);
    this.paths.push(url.pathname);
    const expectedPath = this.game === 'pokemon' ? '/pokemon/v1/cards' : '/onepiece/v1/cards';
    const data = url.pathname === expectedPath && this.expectedQueries.includes(query) ? this.cards : [];

    return Response.json({ data, total_count: data.length });
  };
}
