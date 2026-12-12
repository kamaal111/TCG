import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import { requireSessionMiddleware } from '../../../auth/module.ts';
import type { HonoEnvironment } from '../../../context.ts';
import { CARDS_OPENAPI_TAG } from '../../constants.ts';
import { CardTagsQuerySchema, CardTagsResponseSchema } from '../../schemas/tags.ts';

const route = createRoute({
  method: 'get',
  path: '/tags',
  tags: [CARDS_OPENAPI_TAG],
  operationId: 'listCardTags',
  summary: 'List reusable owned-card tags',
  middleware: [requireSessionMiddleware] as const,
  security: [{ bearerAuth: [] }],
  request: { query: CardTagsQuerySchema },
  responses: {
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'One page of tags owned by the authenticated account',
      content: { [MIME_TYPES.JSON]: { schema: CardTagsResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid tag search or pagination parameters',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: {
      description: 'Authenticated session not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
  },
});

export default defineOpenAPIRoute<HonoEnvironment, typeof route>({
  route,
  handler: async c => {
    const page = await c.get('cardRepository').listTags(c.req.valid('query'));

    return c.json(page, CONTENTFUL_STATUS_CODES.OK);
  },
});
