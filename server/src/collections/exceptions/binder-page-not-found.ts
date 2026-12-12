import { NotFound } from '@tcg/http/exceptions';

export class BinderPageNotFound extends NotFound {
  constructor() {
    super(undefined, { code: 'BINDER_PAGE_NOT_FOUND', message: 'Binder page not found' });
  }
}
