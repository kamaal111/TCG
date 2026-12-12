import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import { serializeCardListPage } from '../../../cards/list-page.ts';
import type { HonoEnvironment } from '../../../context.ts';
import { logDisplayPrices } from '../../../forex/logging.ts';
import { searchSortDisplay, validateSearchSort } from '../../../schemas/search-sort.ts';
import { listWishlist } from '../../application/list-wishlist.ts';
import { authenticated, invalid, unauthorized } from '../../route-dependencies.ts';
import { WishlistQuerySchema } from '../../schemas/params.ts';
import { WishlistPageSchema } from '../../schemas/responses.ts';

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

    const { entries, pageInfo, display } = await listWishlist(query, sortDisplay, {
      catalog: c.get('cardCatalog'),
      repository: c.get('wishlistRepository'),
      pricing: c.get('cardPricingService'),
      forex: c.get('forexService'),
      baseURL: c.get('config').PUBLIC_BASE_URL,
    });

    if (display != null) {
      logDisplayPrices(c, display, entries);
    }

    return c.json(serializeCardListPage(entries, pageInfo), CONTENTFUL_STATUS_CODES.OK);
  },
});

export default listWishlistRoute;
