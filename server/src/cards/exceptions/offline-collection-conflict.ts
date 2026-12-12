import { Conflict } from '@tcg/http/exceptions';

export class OfflineCollectionConflict extends Conflict {
  constructor() {
    super({ code: 'OFFLINE_COLLECTION_CHANGED', message: 'The offline collection changed. Refresh and try again.' });
  }
}
