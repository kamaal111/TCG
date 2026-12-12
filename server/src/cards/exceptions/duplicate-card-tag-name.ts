import { InvalidValidation } from '@tcg/http/exceptions';

export class DuplicateCardTagName extends InvalidValidation {
  constructor() {
    const issue = { code: 'duplicate_tag_name', path: ['name'], message: 'A tag with this name already exists' };
    super(undefined, [issue]);
  }
}
