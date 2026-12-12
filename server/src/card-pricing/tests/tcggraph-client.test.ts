import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { TCGGraphClient } from '@tcg/tcggraph';
import { eq } from 'drizzle-orm';

import { writeCatalog } from '../../../scripts/card-catalog-file.ts';
import { OwnedCardPricesSchema } from '../../cards/schemas/responses.ts';
import { createTestCard, requestOwnedPrices, validCardPayload } from '../../cards/tests/utils.ts';
import { card } from '../../db/schema/cards.ts';
import { SQLiteCardCatalog } from '../../persistence/sqlite/card-catalog.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { expectResultValue } from '../../tests/result.ts';
import type { CatalogPrinting } from '../catalog.ts';
import { SEARCH_PRICING_ROUTE_PATH } from '../http/routes/search-pricing.ts';
import { TCGGRAPH_GAMES } from '../tcggraph/client.ts';
import { TCGGraphPricingClient } from '../tcggraph/client.ts';
import { CARD_GAME_MAP, PRICING_SOURCES } from '../types.ts';

const id = 'op_op05_119_p1';

const luffy = {
  id,
  game: TCGGRAPH_GAMES[CARD_GAME_MAP.ONE_PIECE],
  name: 'Monkey.D.Luffy',
  printedName: null,
  language: 'en',
  collectorNumber: 'OP05-119_p1',
  set: { code: 'OP05', name: 'Awakening of the New Era', language: 'en' },
  images: { large: 'https://cards.tcggraph.io/op/luffy.webp' },
  pricesFrom: 'own',
  gameData: { variant: 'Parallel' },
  prices: [{ source: 'cardmarket', finish: 'foil', currency: 'EUR', market: 125, low: 99 }],
  gradedPrices: [{ grader: 'psa', grade: '10', currency: 'USD', price: 250 }],
};

describe('TCGGraph pricing', () => {
  it('keeps the printed name and exposes the English name for search', async () => {
    const game = CARD_GAME_MAP.POKEMON;

    const card = {
      ...luffy,
      game: TCGGRAPH_GAMES[game],
      id: 'sv5m_ja-72',
      name: 'Shiftry',
      printedName: 'ダーテング',
      language: 'ja',
      collectorNumber: '72',
      set: { code: 'sv5m', name: 'Cyber Judge', language: 'ja' },
    };

    const transport = vi.fn<typeof fetch>().mockResolvedValue(Response.json({ data: card }));
    const client = new TCGGraphPricingClient(new TCGGraphClient({ apiKey: 'fixture-key', transport }));
    expect(expectResultValue(await client.getCardById(game, card.id))?.card).toMatchObject({
      name: card.printedName,
      pricing: { englishSearchAlias: card.name },
    });
  });

  it('fetches the exact variant and maps its prices and image', async () => {
    const transport = vi.fn<typeof fetch>().mockResolvedValue(Response.json({ data: luffy }));

    const result = await new TCGGraphPricingClient(
      new TCGGraphClient({ apiKey: 'fixture-key', transport }),
    ).getCardById(CARD_GAME_MAP.ONE_PIECE, id);

    expect(expectResultValue(result)?.card).toMatchObject({
      id,
      name: 'Monkey.D.Luffy',
      cardNumber: 'OP05-119',
      pricing: {
        image: 'https://cards.tcggraph.io/op/luffy.webp',
        variantName: 'Parallel',
        market: { currency: 'EUR', market: 125 },
        gradedPrices: [{ company: 'PSA', grade: 10, currency: 'USD', market: 250 }],
      },
    });
    expect(expectResultValue(result)?.card.pricing.gradedPrices?.[0]?.population).toBeUndefined();
  });

  it('leaves prices unavailable when TCGGraph returns a different language’s quote', async () => {
    const transport = vi
      .fn<typeof fetch>()
      .mockResolvedValue(Response.json({ data: { ...luffy, pricesFrom: 'localizedTwin' } }));

    const result = await new TCGGraphPricingClient(
      new TCGGraphClient({ apiKey: 'fixture-key', transport }),
    ).getCardById(CARD_GAME_MAP.ONE_PIECE, id);

    expect(expectResultValue(result)?.card.pricing.market).toBeUndefined();
    expect(expectResultValue(result)?.card.pricing.gradedPrices).toEqual([]);
  });
});

integrationTest(
  'prices a verified Scrydex alias without modifying the saved printing',
  async ({ app, createApp, db, user, authenticatedHeaders }) => {
    const saved = await createTestCard(app, user.sessionToken, validCardPayload);
    await db
      .update(card)
      .set({
        game: CARD_GAME_MAP.ONE_PIECE,
        pricingCardId: 'scrydex-printing',
        pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
      })
      .where(eq(card.id, saved.id));

    const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcggraph-owned-'));
    onTestFinished(() => fs.rm(directory, { recursive: true, force: true }));

    const output = path.join(directory, 'catalog.sqlite');

    const printing = {
      game: CARD_GAME_MAP.ONE_PIECE,
      pricingId: id,
      providerId: id,
      language: 'en',
      names: ['monkey d luffy'],
      nameTokens: ['monkey', 'd', 'luffy'],
      setTokens: ['op05'],
      setIds: ['op05_en'],
      setKey: 'op05_en',
      primarySet: true,
      collectorNumber: 'OP05-119',
      printedNumber: 'OP05-119',
    } satisfies CatalogPrinting;

    await writeCatalog(
      output,
      [printing, { ...printing, game: CARD_GAME_MAP.POKEMON, pricingId: 'pkm_base1_1' }],
      undefined,
      undefined,
      undefined,
      {
        source: PRICING_SOURCES.TCGGRAPH,
        aliases: [
          {
            game: CARD_GAME_MAP.ONE_PIECE,
            source: PRICING_SOURCES.SCRYDEX_REAL,
            sourceId: 'scrydex-printing',
            pricingId: id,
          },
        ],
      },
    );

    using catalog = new SQLiteCardCatalog(output, PRICING_SOURCES.TCGGRAPH);
    const transport = vi.fn<typeof fetch>().mockImplementation(async () => Response.json({ data: luffy }));

    const tcgGraphApp = createApp({
      pricingClient: new TCGGraphPricingClient(new TCGGraphClient({ apiKey: 'fixture-key', transport })),
      cardCatalog: catalog,
    });

    const unsupportedLanguage = await tcgGraphApp.request(
      `${SEARCH_PRICING_ROUTE_PATH}?game=${CARD_GAME_MAP.ONE_PIECE}&query=Luffy&search_by=card&languages=ja`,
      { headers: authenticatedHeaders },
    );

    expect(unsupportedLanguage.status).toBe(CONTENTFUL_STATUS_CODES.BAD_REQUEST);
    expect(transport).not.toHaveBeenCalled();

    const response = await requestOwnedPrices(tcgGraphApp, authenticatedHeaders, [saved.id]);
    expect(response.status).toBe(200);
    expect(OwnedCardPricesSchema.parse(await response.json()).prices[0]?.price).toMatchObject({
      status: 'priced',
      priced_card: { market: { market: 125, currency: 'EUR' } },
    });
    expect(await db.query.card.findFirst({ where: { id: saved.id } })).toMatchObject({
      pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
      pricingCardId: 'scrydex-printing',
    });

    await db.update(card).set({ pricingCardId: 'unverified-printing' }).where(eq(card.id, saved.id));
    const missing = await requestOwnedPrices(tcgGraphApp, authenticatedHeaders, [saved.id]);
    expect(OwnedCardPricesSchema.parse(await missing.json()).prices[0]?.price).toMatchObject({ status: 'no_match' });
    expect(transport).toHaveBeenCalledOnce();
  },
);
