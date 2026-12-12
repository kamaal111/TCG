import { ForexError } from './forex-error.ts';

export class ForexReadFailed extends ForexError {
  readonly reason = 'read_failed';

  constructor(cause: unknown) {
    super('Could not read stored exchange rates', { cause });
  }
}
