import { ServiceUnavailable } from '@tcg/http/exceptions';

export class CollectionOperationTimeout extends ServiceUnavailable {
  constructor(cause?: Error) {
    super(undefined, {
      code: 'COLLECTION_OPERATION_TIMEOUT',
      message: 'The collection operation took too long. Please try again.',
      cause,
    });
  }
}
