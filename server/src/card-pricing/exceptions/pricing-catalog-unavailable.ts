import type { ExceptionContext } from '@tcg/http/exceptions';

import { CardPriceException } from './card-price-exception.ts';
import { CARD_PRICING_EXCEPTION_CODES } from './pricing-exception-codes.ts';

export class PricingCatalogUnavailable extends CardPriceException {
  constructor(c: ExceptionContext) {
    super(c, { code: CARD_PRICING_EXCEPTION_CODES.PRICING_CATALOG_UNAVAILABLE });
  }
}
