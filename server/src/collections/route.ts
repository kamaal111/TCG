import { SERVER_MODES } from '@tcg/http/common';
import { openAPIRouterFactory } from '@tcg/http/open-api';

import type { HonoEnvironment } from '../context.ts';
import { allowedModes } from '../modes.ts';
import { createCollectionRoute } from './http/routes/create-collection.ts';
import { createDeleteCollectionRoute } from './http/routes/delete-collection.ts';
import { createExportCollectionsRoute } from './http/routes/export-collections.ts';
import { createGetCollectionRoute } from './http/routes/get-collection.ts';
import { createGetPageRoute } from './http/routes/get-page.ts';
import { createImportCollectionsRoute } from './http/routes/import-collections.ts';
import { createListCollectionsRoute } from './http/routes/list-collections.ts';
import { createPreviewImportRoute } from './http/routes/preview-import.ts';
import { createSaveLayoutRoute } from './http/routes/save-layout.ts';
import { createSaveSlotRoute } from './http/routes/save-slot.ts';
import { createUpdateCollectionRoute } from './http/routes/update-collection.ts';
import { createCollectionRouteDependencies } from './route-dependencies.ts';
import type { CollectionPolicy } from './types.ts';

export function createCollectionsRoute(policy: CollectionPolicy) {
  const collectionsRoute = openAPIRouterFactory<HonoEnvironment>();
  const dependencies = createCollectionRouteDependencies(policy);

  collectionsRoute.use(allowedModes(SERVER_MODES.SERVER));
  collectionsRoute.openapiRoutes([
    createPreviewImportRoute(dependencies),
    createListCollectionsRoute(dependencies),
    createCollectionRoute(dependencies),
    createExportCollectionsRoute(dependencies),
    createImportCollectionsRoute(dependencies),
    createUpdateCollectionRoute(dependencies),
    createSaveLayoutRoute(dependencies),
    createSaveSlotRoute(dependencies),
    createDeleteCollectionRoute(dependencies),
    createGetPageRoute(dependencies),
    createGetCollectionRoute(dependencies),
  ]);

  return collectionsRoute;
}
