import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { z } from 'zod';

import type { HonoEnvironment } from '../../../context.ts';
import { logDisplayPrices } from '../../../forex/logging.ts';
import { limitAccountWork } from '../../../request-security.ts';
import { UuidSchema } from '../../../schemas/common.ts';
import { authenticated, invalid, unauthorized } from '../../offline-route-dependencies.ts';
import { IMPORT_CARD_EXAMPLE } from '../../schemas/examples.ts';
import { OwnedCardPricesSchema } from '../../schemas/responses.ts';

const MAX_PRICE_REFRESH_BATCH_SIZE = 100;

const request = z
  .object({
    card_ids: z
      .array(UuidSchema)
      .nonempty()
      .max(MAX_PRICE_REFRESH_BATCH_SIZE)
      .refine(ids => new Set(ids.map(id => id.toLowerCase())).size === ids.length, 'Card IDs must be distinct'),
  })
  .meta({
    $id: 'OwnedCardPricesRequest',
    description: 'Distinct owned-card IDs for a price refresh.',
    example: { card_ids: [IMPORT_CARD_EXAMPLE.id] },
  });

const route = createRoute({
  ...authenticated,
  middleware: [...authenticated.middleware, limitAccountWork] as const,
  method: 'post',
  path: '/prices',
  operationId: 'getOwnedCardPrices',
  summary: 'Refresh prices for owned cards',
  request: { body: { required: true, content: { [MIME_TYPES.JSON]: { schema: request } } } },
  responses: {
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'Price results for accessible cards',
      content: { [MIME_TYPES.JSON]: { schema: OwnedCardPricesSchema } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: invalid,
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: unauthorized,
  },
});

export default defineOpenAPIRoute<HonoEnvironment, typeof route>({
  route,
  handler: async c => {
    const result = await c.get('cardMutations').refreshPrices(c.req.valid('json').card_ids);

    if (result == null) {
      return c.json({ prices: [] }, CONTENTFUL_STATUS_CODES.OK);
    }

    const { updates, display } = result;
    logDisplayPrices(c, display, updates);

    return c.json({ prices: updates }, CONTENTFUL_STATUS_CODES.OK);
  },
});
