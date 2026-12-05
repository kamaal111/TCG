import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import { requireSessionMiddleware } from '../../auth/module.ts';
import { catalogPrintingIdentity, lookupCatalogPrinting } from '../../card-pricing/catalog-browsing.ts';
import { OWNED_CARD_PRICE_STATUSES } from '../../card-pricing/schemas/responses.ts';
import { APP_API_ROUTE_NAME } from '../../constants/common.ts';
import type { HonoEnvironment } from '../../context.ts';
import { logDisplayPrices } from '../../forex/logging.ts';
import { CARDS_OPENAPI_TAG, CARDS_ROUTE_NAME } from '../constants.ts';
import { InvalidCatalogPrinting } from '../exceptions.ts';
import { cardsLogger } from '../logging.ts';
import { CreateCardSchema } from '../schemas/payloads.ts';
import { CardWithPriceSchema } from '../schemas/responses.ts';
import { serializeCard, serializeCardWithPrice } from '../utils/cards.ts';

const CREATE_CARD_PATH = '/';

const routeConfig = createRoute({
  method: 'post',
  path: CREATE_CARD_PATH,
  tags: [CARDS_OPENAPI_TAG],
  summary: 'Add an owned card',
  description:
    "Add an owned trading card entry to the authenticated user's collection and place its copies after the last occupied binder slot, creating a page if needed. If placement would exceed the page limit, the request returns a collection_id validation issue without saving the card.",
  middleware: [requireSessionMiddleware] as const,
  security: [{ bearerAuth: [] }],
  request: { body: { content: { [MIME_TYPES.JSON]: { schema: CreateCardSchema } } } },
  responses: {
    [CONTENTFUL_STATUS_CODES.CREATED]: {
      description: 'Card added successfully',
      content: { [MIME_TYPES.JSON]: { schema: CardWithPriceSchema } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid card details',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.UNAUTHORIZED]: {
      description: 'Authenticated session not found',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE]: {
      description: 'Pricing is temporarily unavailable: the lock could not be acquired or the upstream failed',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
  },
});

export const CREATE_CARD_ROUTE_PATH = `${APP_API_ROUTE_NAME}${CARDS_ROUTE_NAME}` as const;

const createCardRoute = defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
  route: routeConfig,
  handler: async c => {
    const { priced_card_id, catalog_printing, automatic_placement, ...values } = c.req.valid('json');

    if (catalog_printing != null) {
      const details = lookupCatalogPrinting(c, catalog_printing);

      if (details == null) {
        throw new InvalidCatalogPrinting([['catalog_printing']], 'create');
      }

      const created = await c.get('cardRepository').create(
        values,
        {
          ...catalogPrintingIdentity(catalog_printing.game, details.pricingId),
          name: details.name,
          setName: details.setName ?? '',
          cardNumber: details.cardNumber,
          illustrator: details.illustrator,
        },
        automatic_placement,
      );

      await c.get('cardImageService').registerOrigins(details.image != null ? [details.image] : []);

      const response = {
        ...serializeCard(created),
        rarity: details.rarity ?? undefined,
        price: { card_id: created.id, status: OWNED_CARD_PRICE_STATUSES.NO_PRICE },
      };

      return c.json(response, CONTENTFUL_STATUS_CODES.CREATED);
    }

    const printings =
      priced_card_id != null ? await c.get('cardPricingService').catalogPrintings([priced_card_id]) : undefined;

    const printing = priced_card_id != null ? printings?.get(priced_card_id) : undefined;

    if (printing == null) {
      throw new InvalidCatalogPrinting([['priced_card_id']], 'create');
    }

    const [createdCard, display] = await Promise.all([
      c.get('cardRepository').create(values, printing, automatic_placement),
      c.get('forexService').displayContext(),
    ]);

    if (display.isErr()) {
      throw display.error;
    }

    const [price] = await c.get('cardPricingService').priceOwnedCards([createdCard], {});

    await c.get('cardRepository').backfillPurchasePrices([createdCard], [price]);

    const response = serializeCardWithPrice(createdCard, price, display.value);
    logDisplayPrices(c, display.value, [response]);
    cardsLogger(c).info(
      { event: 'cards.create', outcome: 'success', card_id: response.id },
      'Added an owned card to the collection.',
    );

    return c.json(response, { status: CONTENTFUL_STATUS_CODES.CREATED });
  },
});

export default createCardRoute;
