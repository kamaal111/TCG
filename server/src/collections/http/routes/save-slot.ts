import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import type { HonoEnvironment } from '../../../context.ts';
import type { CollectionRouteDependencies } from '../../route-dependencies.ts';
import { PageParamsSchema } from '../../schemas/params.ts';
import { SaveSlotSchema } from '../../schemas/payloads.ts';
import { CollectionSchema } from '../../schemas/responses.ts';

export function createSaveSlotRoute({ common, errors }: CollectionRouteDependencies) {
  const route = createRoute({
    ...common,
    method: 'put',
    path: '/{collectionId}/pages/{pageId}/slot',
    summary: 'Save one collection slot',
    request: { params: PageParamsSchema, body: { content: { [MIME_TYPES.JSON]: { schema: SaveSlotSchema } } } },
    responses: {
      ...errors,
      [CONTENTFUL_STATUS_CODES.OK]: {
        description: 'Updated collection directory',
        content: { [MIME_TYPES.JSON]: { schema: CollectionSchema } },
      },
    },
  });

  return defineOpenAPIRoute<HonoEnvironment, typeof route>({
    route,
    handler: async c => {
      const { collectionId, pageId } = c.req.valid('param');

      const collection = await c
        .get('collectionRepository')
        .saveSlot({ id: collectionId, pageId, values: c.req.valid('json') });

      return c.json(collection, { status: CONTENTFUL_STATUS_CODES.OK });
    },
  });
}
