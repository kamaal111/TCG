import { TooManyRequests } from '@tcg/http/exceptions';

import { RETRY_AFTER_SECONDS } from '../../constants/time.ts';

export class CollectionAccountBusy extends TooManyRequests {
  constructor() {
    super(undefined, {
      code: 'COLLECTION_BUSY',
      message: 'Another collection operation is in progress.',
      headers: new Headers({ 'Retry-After': String(RETRY_AFTER_SECONDS) }),
    });
  }
}
