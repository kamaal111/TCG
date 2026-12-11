import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { compactMap } from '@kamaalio/kamaal/arrays';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { ok } from 'neverthrow';

import { cardLanguageFilter } from '../../card-pricing/languages.ts';
import { printingLanguageFilter, resolvePrintingLanguages } from '../../card-pricing/printing-languages.ts';
import { serializeCardListPage } from '../../cards/list-page.ts';
import type { HonoEnvironment } from '../../context.ts';
import { displayPricedCard } from '../../forex/display.ts';
import { logDisplayPrices } from '../../forex/logging.ts';
import { searchSortDisplay, validateSearchSort } from '../../schemas/search-sort.ts';
import { authenticated, invalid, unauthorized } from '../route-dependencies.ts';
import { WishlistQuerySchema } from '../schemas/params.ts';
import { WishlistPageSchema } from '../schemas/responses.ts';

const routeConfig = createRoute({
  ...authenticated,
  middleware: [...authenticated.middleware, validateSearchSort()] as const,
  method: 'get',
  path: '/',
  summary: 'List saved wishlist printings',
  request: { query: WishlistQuerySchema },
  responses: {
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: invalid,
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: unauthorized,
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'Page of saved printings',
      content: {
        [MIME_TYPES.JSON]: {
          schema: WishlistPageSchema,
        },
      },
    },
  },
});

const listWishlistRoute = defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
  route: routeConfig,
  handler: async c => {
    const query = c.req.valid('query');
    const sortDisplay = await searchSortDisplay(c, query.sort);

    const catalog = c.get('cardCatalog');
    const languageFilter = printingLanguageFilter(catalog, cardLanguageFilter(query.game, query.languages));

    const { entries, ...pageInfo } = await c
      .get('wishlistRepository')
      .list(query, c.get('config').PUBLIC_BASE_URL, sortDisplay, languageFilter);

    const languages = resolvePrintingLanguages(
      catalog,
      compactMap(entries, entry => entry.pricingIdentity),
    );

    const savedEntries = entries.map(entry => ({
      ...entry,
      card: { ...entry.card, language: languages.get(entry.card.printing_key) },
    }));

    const prices = await c.get('cardPricingService').priceWishlistEntries(savedEntries, sortDisplay != null);

    if (prices.size === 0) {
      return c.json(
        serializeCardListPage(
          savedEntries.map(({ card }) => card),
          pageInfo,
        ),
        CONTENTFUL_STATUS_CODES.OK,
      );
    }

    const display = sortDisplay == null ? await c.get('forexService').displayContext() : ok(sortDisplay);

    if (display.isErr()) {
      throw display.error;
    }

    const displayedEntries = savedEntries.map(({ card }) => {
      const price = prices.get(card.printing_key);

      if (price == null) {
        return card;
      }

      return displayPricedCard(
        {
          ...card,
          english_search_alias: card.english_search_alias ?? price.english_search_alias,
          headline: price.headline,
          market: price.market,
          condition_prices: price.condition_prices,
          condition_values: price.condition_values,
          graded_prices: price.graded_prices,
          priced_on: price.priced_on,
          fetched_at: price.fetched_at,
        },
        display.value,
      );
    });

    logDisplayPrices(c, display.value, displayedEntries);

    return c.json(serializeCardListPage(displayedEntries, pageInfo), CONTENTFUL_STATUS_CODES.OK);
  },
});

export default listWishlistRoute;
