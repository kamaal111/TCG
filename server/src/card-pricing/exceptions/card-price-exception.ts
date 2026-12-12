import { APIException, type ExceptionContext } from '@tcg/http/exceptions';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import type { CARD_PRICING_EXCEPTION_CODES } from './pricing-exception-codes.ts';
import { RETRY_AFTER_SECONDS } from '../../constants/time.ts';

type CardPricingExceptionCode = (typeof CARD_PRICING_EXCEPTION_CODES)[keyof typeof CARD_PRICING_EXCEPTION_CODES];

const MESSAGE_BY_CODE: Record<CardPricingExceptionCode, string> = {
  PRICING_CATALOG_UNAVAILABLE: 'Card search is temporarily unavailable; try again shortly.',
  PRICING_LOCK_TIMEOUT: 'Pricing is busy; try again shortly.',
  PRICING_LOCK_UNAVAILABLE: 'Card pricing is temporarily unavailable; try again shortly.',
  PRICING_PROVIDER_UNAVAILABLE: 'Card pricing data is temporarily unavailable; try again shortly.',
};

export abstract class CardPriceException extends APIException {
  override readonly cause: Error | undefined;

  constructor(c: ExceptionContext, options: { code: CardPricingExceptionCode; cause?: Error }) {
    const headers = new Headers({ 'Retry-After': String(RETRY_AFTER_SECONDS) });
    super(c, CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE, {
      message: MESSAGE_BY_CODE[options.code],
      code: options.code,
      headers,
    });
    this.cause = options.cause;
  }
}
