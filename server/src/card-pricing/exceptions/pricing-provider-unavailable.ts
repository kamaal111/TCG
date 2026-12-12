import type { ExceptionContext } from '@tcg/http/exceptions';

import { CardPriceException } from './card-price-exception.ts';
import { CARD_PRICING_EXCEPTION_CODES } from './pricing-exception-codes.ts';

export class PricingProviderUnavailable extends CardPriceException {
  readonly reason = 'provider_unavailable';

  constructor(c: ExceptionContext, cause?: Error) {
    super(c, { code: CARD_PRICING_EXCEPTION_CODES.PRICING_PROVIDER_UNAVAILABLE, cause });
  }
}
