import { RequestTimeout } from '@tcg/http/exceptions';

export class CollectionRequestTimeout extends RequestTimeout {
  constructor() {
    super(undefined, {
      code: 'COLLECTION_REQUEST_TIMEOUT',
      message: 'The collection request took too long to arrive.',
    });
  }
}
