import { NotFound } from '@tcg/http/exceptions';
import type { ExceptionContext } from '@tcg/http/exceptions';

export class CardImageNotFound extends NotFound {
  constructor(c: ExceptionContext) {
    super(c, { message: 'Card image not found', code: 'CARD_IMAGE_NOT_FOUND' });
  }
}
