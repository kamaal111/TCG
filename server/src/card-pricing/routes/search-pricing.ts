import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { InvalidValidation } from '@tcg/http/exceptions';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import { searchWithoutPrices } from './search-catalog.ts';
import { requireSessionMiddleware } from '../../auth/module.ts';
import { APP_API_ROUTE_NAME } from '../../constants/common.ts';
import type { HonoEnvironment } from '../../context.ts';
import { logDisplayPrices } from '../../forex/logging.ts';
import { serializePage } from '../../schemas/pagination.ts';
import { PRICING_OPENAPI_TAG, PRICING_ROUTE_NAME } from '../constants.ts';
import { displayPricingResults, displayVariantPriceRanges } from '../display-results.ts';
import { normalizeCardLanguages } from '../languages.ts';
import { PRICING_EVENT_MAP, pricingLogger } from '../logging.ts';
import { pricingSearchOptions, PricingSearchQuerySchema } from '../schemas/params.ts';
import { PricingSearchResponseSchema } from '../schemas/responses.ts';
import { PRICING_SEARCH_MODE_MAP, PRICING_SOURCES } from '../types.ts';
import {
  CATALOG_SEARCH_CURSOR_VERSION,
  encodeCatalogSearchCursor,
  encodeNextSearchCursor,
} from '../utils/pagination.ts';
import { queryKey } from '../utils/query.ts';

const routeConfig = createRoute({
  method: 'get',
  path: '/search',
  tags: [PRICING_OPENAPI_TAG],
  summary: 'Search card prices',
  description: 'Search cards and return globally cached daily pricing.',
  middleware: [requireSessionMiddleware] as const,
  security: [{ bearerAuth: [] }],
  request: { query: PricingSearchQuerySchema },
  responses: {
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'Pricing search completed',
      content: { [MIME_TYPES.JSON]: { schema: PricingSearchResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid search query',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: {
      description: 'Authenticated session not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE]: {
      description: 'Pricing is temporarily unavailable: the lock could not be acquired or the upstream failed',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
  },
});

export const SEARCH_PRICING_ROUTE_PATH = `${APP_API_ROUTE_NAME}${PRICING_ROUTE_NAME}/search` as const;

const searchPricingRoute = defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
  route: routeConfig,
  handler: async c => {
    const input = c.req.valid('query');

    if (input.include_prices === 'false') {
      const response = await searchWithoutPrices(c, input);
      c.header('Cache-Control', 'private, no-store');

      return c.json(response, CONTENTFUL_STATUS_CODES.OK);
    }

    const { cursor, game, query, search_by } = input;
    const options = pricingSearchOptions(input);
    const offset = cursor?.offset ?? 0;

    const service = c.get('cardPricingService');
    const key = queryKey(game, query, options);

    const catalogSearch = c.get('pricingClient').source === PRICING_SOURCES.SCRYDEX_REAL;

    if (cursor != null && (cursor.version === CATALOG_SEARCH_CURSOR_VERSION) !== catalogSearch) {
      throw new InvalidValidation(c, [{ path: ['cursor'], message: 'Search cursor has expired. Search again.' }]);
    }

    const results = async () => {
      if (catalogSearch) {
        const generation = cursor?.version === CATALOG_SEARCH_CURSOR_VERSION ? cursor.generation : undefined;
        const result = await service.searchCatalogAndPrice(game, query, options, offset, generation);

        return {
          matches: result.matches,
          rangeMatches: result.rangeMatches,
          nextCursor:
            result.nextOffset != null ? encodeCatalogSearchCursor(key, result.generation, result.nextOffset) : null,
        };
      }

      const result = await service.searchStaticAndPrice(game, query, options, offset);

      return {
        matches: result.matches,
        rangeMatches: result.matches,
        nextCursor: result.hasMore ? encodeNextSearchCursor(key, offset) : null,
      };
    };

    const [result, display] = await Promise.all([results(), c.get('forexService').displayContext()]);

    if (display.isErr()) {
      throw display.error;
    }

    const [pricedEntries, ownership] = await Promise.all([
      displayPricingResults(c, result.matches, display.value),
      c.get('cardRepository').listPrintingOwnership(result.matches.map(card => card.id)),
    ]);

    const displayedEntries = displayVariantPriceRanges(pricedEntries, result.rangeMatches, display.value);

    const entries = displayedEntries.map(card => ({
      ...card,
      owned_condition_quantities: ownership.get(card.id) ?? [],
    }));

    const availableRarities =
      cursor == null && search_by !== PRICING_SEARCH_MODE_MAP.ILLUSTRATOR
        ? service.availableRarities(game, normalizeCardLanguages(game, options.languages))
        : undefined;

    const response = {
      ...serializePage(entries, result.nextCursor),
      available_rarities: availableRarities?.slice(),
    };

    logDisplayPrices(c, display.value, response.entries);
    pricingLogger(c).info(
      { event: PRICING_EVENT_MAP.SEARCH_COMPLETED, outcome: 'success', result_count: response.entries.length, game },
      'Completed a card pricing search.',
    );

    c.header('Cache-Control', 'private, no-store');

    return c.json(response, { status: CONTENTFUL_STATUS_CODES.OK });
  },
});

export default searchPricingRoute;
