import { NotFound } from '@tcg/http/exceptions';

export class CollectionNotFound extends NotFound {
  constructor() {
    super(undefined, { code: 'COLLECTION_NOT_FOUND', message: 'Collection not found' });
  }
}
