import { ServiceUnavailable } from '@tcg/http/exceptions';
import type { ExceptionContext } from '@tcg/http/exceptions';

import { retryHeaders } from './retry-headers.ts';

export class CardImageBusy extends ServiceUnavailable {
  constructor(c: ExceptionContext, message: string) {
    super(c, {
      message,
      code: 'CARD_IMAGE_BUSY',
      headers: retryHeaders(),
    });
  }
}
