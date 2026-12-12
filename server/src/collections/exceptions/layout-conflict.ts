import { Conflict } from '@tcg/http/exceptions';

export class LayoutConflict extends Conflict {
  constructor(message: string) {
    super({ code: 'COLLECTION_CONFLICT', message });
  }
}
