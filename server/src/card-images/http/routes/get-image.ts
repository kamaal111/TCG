import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES, CONTENTLESS_STATUS_CODES } from '@tcg/http/status';

import type { HonoEnvironment } from '../../../context.ts';
import { limitImageWork } from '../../../request-security.ts';
import { IMAGES_OPENAPI_TAG } from '../../constants.ts';
import { GetImageParamsSchema } from '../../schemas/params.ts';

const routeConfig = createRoute({
  method: 'get',
  path: '/{imageKey}',
  tags: [IMAGES_OPENAPI_TAG],
  summary: 'Get a card image',
  description: 'Proxy a cached card image, materializing and persisting it from the origin on first request.',
  middleware: [limitImageWork] as const,
  request: { params: GetImageParamsSchema },
  responses: {
    [CONTENTFUL_STATUS_CODES.OK]: { description: 'Card image', content: { 'image/*': {} } },
    [CONTENTLESS_STATUS_CODES.NOT_MODIFIED]: { description: 'Card image not modified' },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid image key',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.NOT_FOUND]: {
      description: 'Card image not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE]: {
      description: 'Card image temporarily unavailable',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
  },
});

const getImageRoute = defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
  route: routeConfig,
  handler: c => {
    return c.get('cardImageService').get(c.req.valid('param').imageKey);
  },
});

export default getImageRoute;
