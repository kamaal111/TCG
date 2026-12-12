import { NotFound, type ExceptionContext } from '@tcg/http/exceptions';

export class CardTagNotFound extends NotFound {
  constructor(c: ExceptionContext) {
    super(c, { message: 'Tag not found', code: 'CARD_TAG_NOT_FOUND' });
  }
}
