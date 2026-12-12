import { InvalidValidation } from '@tcg/http/exceptions';

export class BinderFull extends InvalidValidation {
  constructor() {
    const issue = {
      code: 'binder_full',
      path: ['collection_id'],
      message: 'This binder is full. Choose another collection or increase its page dimensions.',
    };

    super(undefined, [issue]);
  }
}
