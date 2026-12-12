import type { ExceptionContext } from '@tcg/http/exceptions';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import { ForexException } from './forex-exception.ts';

export class ExchangeRatesUnavailable extends ForexException {
  readonly reason = 'rates_unavailable';

  constructor(c: ExceptionContext) {
    super(c, CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE, {
      code: 'EXCHANGE_RATES_UNAVAILABLE',
      message: 'No exchange rates available',
    });
  }
}
