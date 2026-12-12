import { SERVER_MODES } from '@tcg/http/common';
import { openAPIRouterFactory } from '@tcg/http/open-api';

import type { HonoEnvironment } from '../context.ts';
import { allowedModes } from '../modes.ts';
import { limitJsonBody } from '../request-security.ts';
import createCardRoute from './http/routes/create-card.ts';
import deleteCardRoute from './http/routes/delete-card.ts';
import exportCardsRoute from './http/routes/export-cards.ts';
import getCardRoute from './http/routes/get-card.ts';
import getOfflineManifestRoute from './http/routes/get-offline-manifest.ts';
import getOfflineRecordsRoute from './http/routes/get-offline-records.ts';
import importCardsRoute from './http/routes/import-cards.ts';
import listCardTagsRoute from './http/routes/list-card-tags.ts';
import listCardsRoute from './http/routes/list-cards.ts';
import prepareOfflineCardsRoute from './http/routes/prepare-offline-cards.ts';
import priceCardsRoute from './http/routes/price-cards.ts';
import replaceCardTagsRoute from './http/routes/replace-card-tags.ts';
import updateCardTagRoute from './http/routes/update-card-tag.ts';
import updateCardRoute from './http/routes/update-card.ts';

const cardsRoute = openAPIRouterFactory<HonoEnvironment>();

cardsRoute.use(allowedModes(SERVER_MODES.SERVER));

// Register the CSV route first so its own larger body limit runs instead of the JSON default.
cardsRoute.openapiRoutes([exportCardsRoute, importCardsRoute]);

cardsRoute.use(limitJsonBody);

cardsRoute.openapiRoutes([
  createCardRoute,
  listCardsRoute,
  listCardTagsRoute,
  updateCardTagRoute,
  updateCardRoute,
  replaceCardTagsRoute,
  deleteCardRoute,
  getOfflineManifestRoute,
  getOfflineRecordsRoute,
  prepareOfflineCardsRoute,
  priceCardsRoute,
  getCardRoute,
]);

export default cardsRoute;
