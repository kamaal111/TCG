import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { z } from 'zod';

import { requireSessionMiddleware } from '../../../auth/module.ts';
import type { HonoEnvironment } from '../../../context.ts';
import { CardNotFoundErrorResponseSchema } from '../../../schemas/errors.ts';
import { CARDS_OPENAPI_TAG } from '../../constants.ts';
import { CardNotFound } from '../../exceptions.ts';
import { CardIdParamsSchema } from '../../schemas/params.ts';
import { OwnedCardDetailsSchema } from '../../schemas/responses.ts';
import { CardTagSelectionsSchema } from '../../schemas/tags.ts';
import { serializeOwnedCardDetails } from '../../utils/cards.ts';

const route = createRoute({
  method: 'put',
  path: '/{cardId}/tags',
  operationId: 'replaceCardTags',
  tags: [CARDS_OPENAPI_TAG],
  summary: 'Replace the tags on an owned card',
  middleware: [requireSessionMiddleware] as const,
  security: [{ bearerAuth: [] }],
  request: {
    params: CardIdParamsSchema,
    body: { content: { [MIME_TYPES.JSON]: { schema: z.strictObject({ tags: CardTagSelectionsSchema }) } } },
  },
  responses: {
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'Updated owned card with its tags',
      content: { [MIME_TYPES.JSON]: { schema: OwnedCardDetailsSchema } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid tag selections',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: {
      description: 'Authenticated session not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.NOT_FOUND]: {
      description: 'Owned card not found',
      content: { [MIME_TYPES.JSON]: { schema: CardNotFoundErrorResponseSchema } },
    },
  },
});

export default defineOpenAPIRoute<HonoEnvironment, typeof route>({
  route,
  handler: async c => {
    const { cardId } = c.req.valid('param');
    const { tags } = c.req.valid('json');
    const card = await c.get('cardRepository').replaceTags(cardId, tags);

    if (card == null) {
      throw new CardNotFound(c);
    }

    const [details] = await serializeOwnedCardDetails(c.get('cardPresentation'), [card]);

    if (details == null) {
      throw new CardNotFound(c);
    }

    return c.json(details, CONTENTFUL_STATUS_CODES.OK);
  },
});
