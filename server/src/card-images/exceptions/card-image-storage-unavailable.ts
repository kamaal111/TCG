import { ServiceUnavailable } from '@tcg/http/exceptions';
import type { ExceptionContext } from '@tcg/http/exceptions';

import { retryHeaders } from './retry-headers.ts';

export class CardImageStorageUnavailable extends ServiceUnavailable {
  constructor(c: ExceptionContext) {
    super(c, {
      message: 'Card image storage is unavailable',
      code: 'CARD_IMAGE_STORAGE_UNAVAILABLE',
      headers: retryHeaders(),
    });
  }
}
