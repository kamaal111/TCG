import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { z } from 'zod';

import { requireSessionMiddleware } from '../../../auth/module.ts';
import type { HonoEnvironment } from '../../../context.ts';
import { UuidSchema } from '../../../schemas/common.ts';
import { CARDS_OPENAPI_TAG } from '../../constants.ts';
import { CardTagNotFound } from '../../exceptions.ts';
import { CardTagSchema, NewCardTagSchema } from '../../schemas/tags.ts';

const route = createRoute({
  method: 'put',
  path: '/tags/{tagId}',
  operationId: 'updateCardTag',
  tags: [CARDS_OPENAPI_TAG],
  summary: 'Update the name and color of a reusable owned-card tag',
  middleware: [requireSessionMiddleware] as const,
  security: [{ bearerAuth: [] }],
  request: {
    params: z.object({ tagId: UuidSchema }),
    body: { content: { [MIME_TYPES.JSON]: { schema: NewCardTagSchema } } },
  },
  responses: {
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'Updated tag',
      content: { [MIME_TYPES.JSON]: { schema: CardTagSchema } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid tag ID, name, or color',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: {
      description: 'Authenticated session not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.NOT_FOUND]: {
      description: 'Tag not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
  },
});

export default defineOpenAPIRoute<HonoEnvironment, typeof route>({
  route,
  handler: async c => {
    const { tagId } = c.req.valid('param');
    const tag = await c.get('cardRepository').updateTag(tagId, c.req.valid('json'));

    if (tag == null) {
      throw new CardTagNotFound(c);
    }

    return c.json(tag, CONTENTFUL_STATUS_CODES.OK);
  },
});
