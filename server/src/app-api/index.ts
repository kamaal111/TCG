import { SERVER_MODES } from '@tcg/http/common';
import { openAPIRouterFactory } from '@tcg/http/open-api';

import { AUTH_ROUTE_NAME } from '../auth/constants.ts';
import type { ApplicationAuthModule } from '../auth/module.ts';
import { IMAGES_ROUTE_NAME } from '../card-images/constants.ts';
import imagesRoute from '../card-images/route.ts';
import { PRICING_ROUTE_NAME } from '../card-pricing/constants.ts';
import pricingRoute from '../card-pricing/route.ts';
import { CARDS_ROUTE_NAME } from '../cards/constants.ts';
import cardsRoute from '../cards/route.ts';
import { COLLECTIONS_ROUTE_NAME } from '../collections/constants.ts';
import { createCollectionsRoute } from '../collections/route.ts';
import type { ApplicationConfig } from '../config.ts';
import type { HonoEnvironment } from '../context.ts';
import { FOREX_ROUTE_NAME } from '../forex/constants.ts';
import forexRoute from '../forex/route.ts';
import { allowedModes } from '../modes.ts';
import { limitJsonBody } from '../request-security.ts';
import { SETS_ROUTE_NAME } from '../sets/constants.ts';
import setsRoute from '../sets/route.ts';
import { WISHLIST_ROUTE_NAME } from '../wishlist/constants.ts';
import wishlistRoute from '../wishlist/route.ts';

export function createAppApiRoute(authModule: ApplicationAuthModule, config: ApplicationConfig) {
  const appApiRoute = openAPIRouterFactory<HonoEnvironment>();

  appApiRoute
    .use(allowedModes(SERVER_MODES.SERVER))
    .route(AUTH_ROUTE_NAME, authModule.router)
    .route(FOREX_ROUTE_NAME, withJsonBodyLimit(forexRoute))
    .route(IMAGES_ROUTE_NAME, withJsonBodyLimit(imagesRoute))
    .route(CARDS_ROUTE_NAME, cardsRoute)
    .route(COLLECTIONS_ROUTE_NAME, createCollectionsRoute(config))
    .route(PRICING_ROUTE_NAME, withJsonBodyLimit(pricingRoute))
    .route(SETS_ROUTE_NAME, withJsonBodyLimit(setsRoute))
    .route(WISHLIST_ROUTE_NAME, withJsonBodyLimit(wishlistRoute));

  return appApiRoute;
}

function withJsonBodyLimit(router: ReturnType<typeof openAPIRouterFactory<HonoEnvironment>>) {
  const protectedRouter = openAPIRouterFactory<HonoEnvironment>();
  protectedRouter.use(limitJsonBody).route('/', router);

  return protectedRouter;
}
