import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { z } from 'zod';

import type { HonoEnvironment } from '../../context.ts';
import type { CollectionRouteDependencies } from '../route-dependencies.ts';
import { CollectionParamsSchema } from '../schemas/params.ts';
import { CollectionSchema } from '../schemas/responses.ts';

export function createGetCollectionRoute({ common, errors }: CollectionRouteDependencies) {
  const routeConfig = createRoute({
    ...common,
    method: 'get',
    path: '/{collectionId}',
    summary: 'Get one collection and its binder layout',
    request: {
      params: CollectionParamsSchema,
      query: z.object({ include_layout: z.enum(['true', 'false']).optional() }),
    },
    responses: {
      ...errors,
      [CONTENTFUL_STATUS_CODES.OK]: {
        description: 'Collection and binder layout',
        content: { [MIME_TYPES.JSON]: { schema: CollectionSchema } },
      },
    },
  });

  return defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
    route: routeConfig,
    handler: async c => {
      return c.json(
        await c
          .get('collectionRepository')
          .get(c.req.valid('param').collectionId, c.req.valid('query').include_layout !== 'false'),
        {
          status: CONTENTFUL_STATUS_CODES.OK,
        },
      );
    },
  });
}
