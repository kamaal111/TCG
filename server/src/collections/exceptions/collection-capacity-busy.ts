import { ServiceUnavailable } from '@tcg/http/exceptions';

import { RETRY_AFTER_SECONDS } from '../../constants/time.ts';

export class CollectionCapacityBusy extends ServiceUnavailable {
  constructor() {
    super(undefined, {
      code: 'COLLECTION_BUSY',
      message: 'Collection processing is busy. Please try again.',
      headers: new Headers({ 'Retry-After': String(RETRY_AFTER_SECONDS) }),
    });
  }
}
