import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { InvalidValidation } from '@tcg/http/exceptions';
import { MIME_TYPES } from '@tcg/http/mime';
import { serializePage } from '@tcg/http/pagination';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { SCRYDEX_SEARCH_PAGE_SIZE } from '@tcg/scrydex';

import { requireSessionMiddleware } from '../../../auth/module.ts';
import { CARD_GAMES } from '../../../cards/types.ts';
import { APP_API_ROUTE_NAME } from '../../../constants/common.ts';
import type { HonoEnvironment } from '../../../context.ts';
import { logDisplayPrices } from '../../../forex/logging.ts';
import { limitAccountWork } from '../../../request-security.ts';
import { PRICING_OPENAPI_TAG, PRICING_ROUTE_NAME } from '../../constants.ts';
import { displayPricingResults, displayVariantPriceRanges } from '../../display-results.ts';
import { normalizeCardLanguages } from '../../languages.ts';
import { PRICING_EVENT_MAP, pricingLogger } from '../../logging.ts';
import { pricingSearchOptions, PricingSearchQuerySchema } from '../../schemas/params.ts';
import { PricingSearchResponseSchema } from '../../schemas/responses.ts';
import { PRICING_SEARCH_MODE_MAP, PRICING_SOURCES } from '../../types.ts';
import {
  ALL_GAMES_SEARCH_CURSOR_VERSION,
  CATALOG_SEARCH_CURSOR_VERSION,
  encodeAllGamesSearchCursor,
  encodeCatalogSearchCursor,
  encodeNextSearchCursor,
} from '../../utils/pagination.ts';
import { searchScopeKey } from '../../utils/query.ts';

const routeConfig = createRoute({
  method: 'get',
  path: '/search',
  tags: [PRICING_OPENAPI_TAG],
  summary: 'Search card prices',
  description: 'Search cards and return globally cached daily pricing.',
  middleware: [requireSessionMiddleware, limitAccountWork] as const,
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
    const { cursor, game, query, search_by } = input;
    const options = pricingSearchOptions(input);
    const service = c.get('cardPricingService');
    const key = searchScopeKey(game, query, options);

    const catalogSearch = c.get('pricingClient').source === PRICING_SOURCES.SCRYDEX_REAL;

    const results = async () => {
      if (game == null) {
        if (
          cursor != null &&
          (cursor.version !== ALL_GAMES_SEARCH_CURSOR_VERSION ||
            (cursor.generation != null) !== catalogSearch ||
            (cursor.pokemon == null && cursor.one_piece == null) ||
            (!catalogSearch &&
              [cursor.pokemon, cursor.one_piece].some(
                offset => offset != null && offset % SCRYDEX_SEARCH_PAGE_SIZE !== 0,
              )))
        ) {
          throw new InvalidValidation(c, [{ path: ['cursor'], message: 'Search cursor has expired. Search again.' }]);
        }

        const offsets =
          cursor == null
            ? { pokemon: 0, one_piece: 0 }
            : { pokemon: cursor.pokemon ?? null, one_piece: cursor.one_piece ?? null };

        const result = catalogSearch
          ? await service.searchAllGamesCatalogAndPrice(query, options, offsets, cursor?.generation)
          : await service.searchAllGamesStaticAndPrice(query, options, offsets);

        return {
          matches: result.matches,
          rangeMatches: result.rangeMatches,
          nextCursor: encodeAllGamesSearchCursor(key, result.offsets, result.generation),
        };
      }

      if (
        cursor != null &&
        (cursor.version === ALL_GAMES_SEARCH_CURSOR_VERSION ||
          (cursor.version === CATALOG_SEARCH_CURSOR_VERSION) !== catalogSearch)
      ) {
        throw new InvalidValidation(c, [{ path: ['cursor'], message: 'Search cursor has expired. Search again.' }]);
      }

      const offset = cursor?.offset ?? 0;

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
      displayPricingResults(c.get('wishlistRepository'), result.matches, display.value),
      c.get('cardRepository').listPrintingOwnership(result.matches.map(card => card.id)),
    ]);

    const displayedEntries = displayVariantPriceRanges(pricedEntries, result.rangeMatches, display.value);

    const entries = displayedEntries.map(card => ({
      ...card,
      owned_condition_quantities: ownership.get(card.id) ?? [],
    }));

    const raritiesFor = (selectedGame: (typeof CARD_GAMES)[number]) => {
      return service.availableRarities(selectedGame, normalizeCardLanguages(selectedGame, options.languages));
    };

    const searchRarities = () => {
      if (game != null) {
        return raritiesFor(game);
      }

      return [...new Set(CARD_GAMES.flatMap(selectedGame => raritiesFor(selectedGame) ?? []))].toSorted();
    };

    const availableRarities =
      cursor == null && search_by !== PRICING_SEARCH_MODE_MAP.ILLUSTRATOR ? searchRarities() : undefined;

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
