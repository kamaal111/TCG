import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { z } from 'zod';

import type { HonoEnvironment } from '../../../context.ts';
import { serializeCollectionPage } from '../../application/page-cards.ts';
import type { CollectionRouteDependencies } from '../../route-dependencies.ts';
import { CollectionParamsSchema } from '../../schemas/params.ts';
import { CollectionReadSchema } from '../../schemas/responses.ts';

export function createGetCollectionRoute({ common, errors }: CollectionRouteDependencies) {
  const routeConfig = createRoute({
    ...common,
    method: 'get',
    path: '/{collectionId}',
    summary: 'Get a collection for browsing or layout editing',
    request: {
      params: CollectionParamsSchema,
      query: z.object({
        include_layout: z.enum(['true', 'false']).optional().meta({
          description: 'Omit or use true to load the full layout. Use false for browsing with a page directory.',
          example: 'false',
        }),
      }),
    },
    responses: {
      ...errors,
      [CONTENTFUL_STATUS_CODES.OK]: {
        description: 'Collection and binder layout',
        content: { [MIME_TYPES.JSON]: { schema: CollectionReadSchema } },
      },
    },
  });

  return defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
    route: routeConfig,
    handler: async c => {
      const { collection, initialPage } = await c
        .get('collectionRepository')
        .get(c.req.valid('param').collectionId, c.req.valid('query').include_layout !== 'false');

      const initial_page =
        initialPage != null ? await serializeCollectionPage(c.get('cardPresentation'), initialPage) : undefined;

      return c.json({ ...collection, initial_page }, { status: CONTENTFUL_STATUS_CODES.OK });
    },
  });
}
