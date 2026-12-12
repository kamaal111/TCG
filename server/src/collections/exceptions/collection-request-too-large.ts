import { PayloadTooLarge } from '@tcg/http/exceptions';

export class CollectionRequestTooLarge extends PayloadTooLarge {
  constructor() {
    super(undefined, {
      code: 'COLLECTION_REQUEST_TOO_LARGE',
      message: 'The collection request exceeds the server limits.',
    });
  }
}
