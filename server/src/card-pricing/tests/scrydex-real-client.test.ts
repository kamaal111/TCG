import assert from 'node:assert/strict';

import { z } from 'zod';

import { createTestScrydexClient } from './utils.ts';
import { RealScrydexClient } from '../scrydex/real-client.ts';
import { CARD_GAME_MAP } from '../types.ts';

describe('RealScrydexClient', () => {
  const nearMintPrice = { type: 'raw', condition: 'NM', currency: 'JPY', low: 25_000, market: 25_000 };
  const nearMintMarket = { condition: 'near_mint', currency: 'JPY', low: 25_000, market: 25_000 };

  it('hydrates ordinary catalog IDs in one exact batch and routes punctuation through card lookup', async () => {
    const cards = [
      { id: 'ex4-91', name: 'Entei ex', number: '91' },
      { id: 'swsh12a_ja-19', name: 'エンテイV', number: '19' },
    ];

    const punctuationCard = { id: 'ex10-?', name: 'Unown', number: '?' };

    const fetcher = vi.fn<typeof fetch>(async input => {
      const url = new URL(stringifyRequestURL(input));

      return url.pathname.endsWith('/cards')
        ? jsonResponse({ data: cards, totalCount: cards.length }, 200)
        : jsonResponse({ data: punctuationCard }, 200);
    });

    const client = makeClient(fetcher);
    const result = await client.priceCatalogCards(CARD_GAME_MAP.POKEMON, ['ex4-91', 'swsh12a_ja-19', 'ex10-?']);
    assert(result.isOk());
    expect(result.value.records.map(row => row.card.id)).toEqual(['ex4-91', 'swsh12a_ja-19', 'ex10-?']);

    const urls = fetcher.mock.calls.map(([input]) => new URL(stringifyRequestURL(input)));

    expect(urls.map(url => ({ path: url.pathname, query: url.searchParams.get('q') }))).toEqual([
      { path: '/pokemon/v1/cards', query: '!id:ex4-91 OR !id:swsh12a_ja-19' },
      { path: '/pokemon/v1/cards/ex10-%3F', query: null },
    ]);
  });

  it('rejects a successful provider response that omits requested catalog cards', async () => {
    const client = makeClient(async () => jsonResponse({ data: [], totalCount: 0 }, 200));
    const result = await client.priceCatalogCards(CARD_GAME_MAP.POKEMON, ['ex4-91']);

    assert(result.isErr());
    expect(result.error).toMatchObject({ reason: 'invalid_response', isRetryable: true });
  });

  it.each([
    {
      scenario: 'sole first edition',
      variants: [
        {
          name: 'firstEdition',
          prices: [nearMintPrice, { ...nearMintPrice, currency: 'USD', low: 999.99, market: 999.99 }],
        },
      ],
      market: nearMintMarket,
      searchVariantIds: [''],
    },
    {
      scenario: 'sole first edition holofoil',
      variants: [{ name: 'firstEditionHolofoil', prices: [nearMintPrice] }],
      market: nearMintMarket,
      searchVariantIds: [''],
    },
    {
      scenario: 'sole reverse holofoil',
      variants: [{ name: 'reverseHolofoil', prices: [nearMintPrice] }],
      market: nearMintMarket,
      searchVariantIds: [''],
    },
    {
      scenario: 'sole unfamiliar finish',
      variants: [{ name: 'futureFoil', prices: [nearMintPrice] }],
      market: nearMintMarket,
      searchVariantIds: [''],
    },
    {
      scenario: 'multi-variant card with a recognized default',
      variants: [
        { name: 'firstEditionHolofoil', prices: [{ ...nearMintPrice, low: 50_000, market: 50_000 }] },
        { name: 'unlimitedHolofoil', prices: [nearMintPrice] },
      ],
      market: nearMintMarket,
      searchVariantIds: ['', '|variant|firsteditionholofoil'],
    },
    {
      scenario: 'multi-variant card without a recognized default',
      variants: [
        { name: 'firstEditionHolofoil', prices: [nearMintPrice] },
        { name: 'reverseHolofoil', prices: [] },
      ],
      market: undefined,
      searchVariantIds: ['|variant|firsteditionholofoil', '|variant|reverseholofoil'],
    },
    {
      scenario: 'blank variant name',
      variants: [{ name: ' ', prices: [nearMintPrice] }],
      market: undefined,
      searchVariantIds: [''],
    },
    {
      scenario: 'sole variant without a usable quote',
      variants: [{ name: 'futureFoil', prices: [{ ...nearMintPrice, type: 'graded' }] }],
      market: undefined,
      searchVariantIds: [''],
    },
  ])(
    'normalizes Pokémon pricing for $scenario in search and lookup',
    async ({ variants, market, searchVariantIds }) => {
      const card = {
        id: 'vs1_ja-95',
        name: 'R団のエンテイ',
        number: '95',
        printed_number: '095/141',
        variants,
      };

      const client = makeClient(async input => {
        return jsonResponse(
          new URL(stringifyRequestURL(input)).pathname.endsWith('/cards') ? { data: [card] } : { data: card },
          200,
        );
      });

      const search = await client.searchCards('pokemon', 'Rocket’s Entei', { languages: [], searchBy: 'card' }, 1);
      assert(search.isOk());
      expect(search.value.records.map(({ card }) => card.id)).toEqual(searchVariantIds.map(suffix => card.id + suffix));

      const lookup = await client.getCardById('pokemon', card.id);
      assert(lookup.isOk());
      expect(lookup.value?.card.id).toBe(card.id);
      expect(lookup.value?.card.pricing.market).toEqual(market);
    },
  );

  it('searches lowercase promo numbers without escaping the provider identity', async () => {
    const requestedURLs: string[] = [];

    const client = makeClient(async input => {
      requestedURLs.push(stringifyRequestURL(input));

      return jsonResponse(
        {
          data: [{ id: 'P-110', name: 'Monkey.D.Luffy', number: '110', printed_number: 'P-110' }],
        },
        200,
      );
    });

    const result = await client.searchCards('one_piece', 'p-110', { languages: [], searchBy: 'card' }, 1);
    assert(result.isOk());

    expect(result.value.records.map(record => record.card)).toEqual([
      { id: 'P-110', name: 'Monkey.D.Luffy', cardNumber: 'P-110', pricing: {} },
    ]);
    expect(requestedURLs).toHaveLength(1);
    const requestURL = new URL(requestedURLs[0] ?? 'invalid:');
    expect(requestURL.pathname).toBe('/onepiece/v1/cards');
    expect(requestURL.searchParams.get('q')).toBe('!id:P-110');
  });

  it('constructs an authenticated One Piece search and decodes pricing', async () => {
    const requests: { url: string; headers: Headers }[] = [];

    const client = makeClient(async (input, init) => {
      requests.push({ url: stringifyRequestURL(input), headers: new Headers(init?.headers) });

      return jsonResponse(
        {
          status: 'success',
          data: [onePieceCard()],
          page: 1,
          pageSize: 20,
          totalCount: 1,
        },
        200,
      );
    });

    const result = await client.searchCards('one_piece', 'OP14-069', { languages: [], searchBy: 'card' }, 1);
    assert(result.isOk());

    expect(result.value).toMatchObject({ providerResultCount: 1, rejectedCount: 0, missingBaseVariantCount: 0 });
    expect(result.value.records[0]?.card).toMatchObject({
      id: 'OP14-069',
      cardNumber: 'OP14-069',
      pricing: { market: { condition: 'near_mint', currency: 'USD', low: 12.45, market: 14.2 } },
    });
    expect(requests).toHaveLength(1);
    const requestURL = new URL(requests[0]?.url ?? 'invalid:');
    expect(requestURL.pathname).toBe('/onepiece/v1/cards');
    expect(requestURL.searchParams.get('q')).toBe('!id:OP14-069');
    expect(requestURL.searchParams.get('include')).toBe('prices');
    expect(requestURL.searchParams.get('page')).toBe('1');
    expect(requestURL.searchParams.get('page_size')).toBe('100');
    expect(requests[0]?.headers.get('X-Api-Key')).toBe('test-api-key');
    expect(requests[0]?.headers.get('X-Team-ID')).toBe('test-team-id');
  });

  it.each<{ expansion: z.input<typeof JsonValueSchema> | undefined; expectedSetName: string | undefined }>([
    { expansion: { name: '  Wild Force  ' }, expectedSetName: 'Wild Force' },
    { expansion: undefined, expectedSetName: undefined },
    { expansion: null, expectedSetName: undefined },
    { expansion: {}, expectedSetName: undefined },
    { expansion: { name: 123 }, expectedSetName: undefined },
    { expansion: { name: '   ' }, expectedSetName: undefined },
  ])(
    'normalizes optional expansion metadata for search and lookup: $expansion',
    async ({ expansion, expectedSetName }) => {
      const card = expansion === undefined ? onePieceCard() : { ...onePieceCard(), expansion };

      const client = makeClient(async input => {
        return jsonResponse(
          new URL(stringifyRequestURL(input)).pathname.endsWith('/cards') ? { data: [card] } : { data: card },
          200,
        );
      });

      const search = await client.searchCards('one_piece', 'OP14-069', { languages: [], searchBy: 'card' }, 1);
      assert(search.isOk());
      expect(search.value.rejectedCount).toBe(0);
      expect(search.value.records).toHaveLength(1);
      expect(search.value.records[0]?.card.pricing.setName).toBe(expectedSetName);

      const lookup = await client.getCardById('one_piece', 'OP14-069');
      assert(lookup.isOk());
      expect(lookup.value).not.toBeNull();
      expect(lookup.value?.card.pricing.setName).toBe(expectedSetName);
    },
  );

  it('treats an empty Scrydex envelope as a successful search', async () => {
    const client = makeClient(async () => jsonResponse({ status: 'success', data: [], totalCount: 0 }, 200));

    const result = await client.searchCards('one_piece', 'OP99-999', { languages: [], searchBy: 'card' }, 1);
    assert(result.isOk());

    expect(result.value).toEqual({
      records: [],
      providerResultCount: 0,
      hasMore: false,
      rejectedCount: 0,
      missingBaseVariantCount: 0,
    });
  });

  it('uses the multilingual Pokémon endpoint and encoded query', async () => {
    const requestedURLs: string[] = [];

    const client = makeClient(async input => {
      requestedURLs.push(stringifyRequestURL(input));

      return jsonResponse({ data: [], total_count: 0 }, 200);
    });

    const result = await client.searchCards('pokemon', 'Charizard ex 199', { languages: [], searchBy: 'card' }, 1);
    assert(result.isOk());

    const requestURL = new URL(requestedURLs[0] ?? 'invalid:');
    expect(requestURL.pathname).toBe('/pokemon/v1/cards');
    expect(requestURL.searchParams.get('q')).toBe('(name:"Charizard ex" OR name:"Charizard-ex") AND !number:199');
  });

  it('looks up Japanese provider identities through the multilingual endpoint', async () => {
    const requestedURLs: string[] = [];

    const client = makeClient(async input => {
      requestedURLs.push(stringifyRequestURL(input));

      return jsonResponse(
        { data: { id: 'sv5m_ja-72', name: 'ダーテング', number: '72', printed_number: '072/071' } },
        200,
      );
    });

    const result = await client.getCardById('pokemon', 'sv5m_ja-72');
    assert(result.isOk());

    expect(new URL(requestedURLs[0] ?? 'invalid:').pathname).toBe('/pokemon/v1/cards/sv5m_ja-72');
    expect(result.value?.card).toEqual({ id: 'sv5m_ja-72', name: 'ダーテング', cardNumber: '072/071', pricing: {} });
  });

  it.each(['pokemon', 'one_piece'] as const)('decodes wrapped lookup pricing for %s', async game => {
    const client = makeClient(async () => jsonResponse({ status: 'success', data: onePieceCard() }, 200));
    const result = await client.getCardById(game, 'OP14-069');
    assert(result.isOk());
    expect(result.value?.card.pricing.market).toMatchObject({ currency: 'USD', low: 12.45, market: 14.2 });
  });

  it.each<z.input<typeof JsonValueSchema>>([
    {},
    { data: null },
    { data: [] },
    { data: 'invalid' },
    { data: {} },
    { data: { id: 'card', name: 'Card' } },
    onePieceCard(),
  ])('rejects unusable lookup envelopes: %j', async body => {
    const client = makeClient(async () => jsonResponse(body, 200));
    const result = await client.getCardById('pokemon', 'card');
    assert(result.isErr());
    expect(result.error).toMatchObject({ reason: 'invalid_response', statusCode: 200, isRetryable: false });
  });

  it('returns null for a missing provider card', async () => {
    const client = makeClient(async () => new Response(null, { status: 404 }));

    const result = await client.getCardById('one_piece', 'OP14-999');
    assert(result.isOk());

    expect(result.value).toBeNull();
  });

  it('reports HTTP failures without exposing response bodies', async () => {
    const client = makeClient(async () => jsonResponse({ secret: 'provider-body' }, 429));

    const result = await client.searchCards('pokemon', 'Charizard', { languages: [], searchBy: 'card' }, 1);
    assert(result.isErr());

    expect(result.error).toEqual({
      reason: 'http_error',
      message: 'Scrydex search failed with status 429',
      statusCode: 429,
      isRetryable: true,
    });
    expect(result.error.message).not.toContain('provider-body');
  });

  it('reports malformed successful responses', async () => {
    const client = makeClient(async () => jsonResponse({ data: 'not-an-array' }, 200));

    const result = await client.searchCards('pokemon', 'Charizard', { languages: [], searchBy: 'card' }, 1);
    assert(result.isErr());

    expect(result.error).toMatchObject({ reason: 'invalid_response', isRetryable: false });
  });

  it('combines schema and normalization rejections while counting accepted cards without base variants', async () => {
    const withoutBaseVariant = { id: 'alt', name: 'Alternate', number: '2', variants: [{ name: 'mangaAltArt' }] };
    const client = makeClient(async () => jsonResponse({ data: [onePieceCard(), null, {}, withoutBaseVariant] }, 200));
    const result = await client.searchCards(CARD_GAME_MAP.ONE_PIECE, 'query', { languages: [], searchBy: 'card' }, 1);
    assert(result.isOk());
    expect(result.value).toMatchObject({ providerResultCount: 4, rejectedCount: 2, missingBaseVariantCount: 1 });
    expect(result.value.records.map(record => record.card.id)).toEqual(['OP14-069', 'alt|variant|mangaaltart']);
    expect(result.value.records[1]?.raw).toEqual(withoutBaseVariant);
  });

  it('keeps a card-level One Piece result when variant names are unusable', async () => {
    const card = { id: 'OP18-092', name: 'Roronoa Zoro', number: '92', variants: [{ name: ' ' }, { name: 42 }] };
    const client = makeClient(async () => jsonResponse({ data: [card] }, 200));

    const result = await client.searchCards(
      CARD_GAME_MAP.ONE_PIECE,
      'OP18-092',
      { languages: [], searchBy: 'card' },
      1,
    );

    assert(result.isOk());
    expect(result.value.missingBaseVariantCount).toBe(1);
    expect(result.value.records.map(record => record.card)).toEqual([
      { id: 'OP18-092', name: 'Roronoa Zoro', cardNumber: '92', pricing: {} },
    ]);
  });

  it('retains the successful provider HTTP status when a lookup cannot be normalized', async () => {
    const client = makeClient(async () => jsonResponse({ data: {} }, 201));
    const result = await client.getCardById('pokemon', 'card');
    assert(result.isErr());
    expect(result.error).toEqual({
      reason: 'invalid_response',
      message: 'Scrydex card lookup returned an unusable card',
      statusCode: 201,
      isRetryable: false,
    });
  });

  it('propagates retryable lookup transport errors from the package', async () => {
    const client = makeClient(async () => Promise.reject(new Error('private transport details')));
    const result = await client.getCardById('pokemon', 'card');
    assert(result.isErr());
    expect(result.error).toEqual({
      reason: 'network_error',
      message: 'Scrydex request failed before a response was received',
      isRetryable: true,
    });
  });

  it('requires both Scrydex credentials', async () => {
    const client = new RealScrydexClient({
      apiKey: 'test-api-key',
      baseURL: 'https://api.scrydex.test',
      fetch: async () => jsonResponse({ data: [] }, 200),
      requestTimeoutMs: 100,
    });

    const result = await client.searchCards('pokemon', 'Charizard', { languages: [], searchBy: 'card' }, 1);
    assert(result.isErr());

    expect(result.error).toMatchObject({ reason: 'missing_credentials', isRetryable: false });
  });
});

function jsonResponse(body: z.input<typeof JsonValueSchema>, status: number): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
}

function onePieceCard() {
  return {
    id: 'OP14-069',
    name: 'One Piece Card',
    number: '069',
    printed_number: 'OP14-069',
    variants: [
      {
        name: 'normal',
        prices: [
          {
            condition: 'NM',
            type: 'raw',
            currency: 'USD',
            low: 12.45,
            market: 14.2,
            trends: {
              days_7: { price_change: 0.7, percent_change: 5.19 },
              days_30: { price_change: -0.3, percent_change: -2.07 },
            },
          },
        ],
      },
    ],
  };
}

const JsonValueSchema = z.json();

function stringifyRequestURL(input: string | URL | Request): string {
  if (input instanceof URL) {
    return input.href;
  }

  return input instanceof Request ? input.url : input;
}

function makeClient(fetchImplementation: typeof fetch) {
  return createTestScrydexClient(fetchImplementation, { requestTimeoutMs: 100 });
}
