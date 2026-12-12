import type { ExceptionContext } from '@tcg/http/exceptions';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import type { ForexError } from '../errors.ts';
import { ForexException } from './forex-exception.ts';

export class ExchangeRatesReadFailed extends ForexException {
  readonly reason = 'rates_read_failed';
  override readonly cause: ForexError;

  constructor(c: ExceptionContext, cause: ForexError) {
    super(c, CONTENTFUL_STATUS_CODES.INTERNAL_SERVER_ERROR, {
      code: 'INTERNAL_SERVER_ERROR',
      message: 'Something went wrong',
    });
    this.cause = cause;
  }
}
