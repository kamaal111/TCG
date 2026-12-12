import { ForexError } from './forex-error.ts';

export class ForexStoredSnapshotInvalid extends ForexError {
  readonly reason = 'invalid_stored_snapshot';

  constructor(cause: unknown) {
    super('Stored exchange rates are invalid', { cause });
  }
}
