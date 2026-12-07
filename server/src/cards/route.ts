import { SERVER_MODES } from '@tcg/http/common';
import { openAPIRouterFactory } from '@tcg/http/open-api';

import type { HonoEnvironment } from '../context.ts';
import { allowedModes } from '../modes.ts';
import { limitJsonBody } from '../request-security.ts';
import createCardRoute from './routes/create-card.ts';
import deleteCardRoute from './routes/delete-card.ts';
import exportCardsRoute from './routes/export-cards.ts';
import getCardRoute from './routes/get-card.ts';
import getOfflineManifestRoute from './routes/get-offline-manifest.ts';
import getOfflineRecordsRoute from './routes/get-offline-records.ts';
import importCardsRoute from './routes/import-cards.ts';
import listCardTagsRoute from './routes/list-card-tags.ts';
import listCardsRoute from './routes/list-cards.ts';
import prepareOfflineCardsRoute from './routes/prepare-offline-cards.ts';
import priceCardsRoute from './routes/price-cards.ts';
import replaceCardTagsRoute from './routes/replace-card-tags.ts';
import updateCardTagRoute from './routes/update-card-tag.ts';
import updateCardRoute from './routes/update-card.ts';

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
