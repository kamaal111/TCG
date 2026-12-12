import { ForexError } from './forex-error.ts';

export class ForexWriteFailed extends ForexError {
  readonly reason = 'write_failed';

  constructor(cause: unknown) {
    super('Could not store exchange rates', { cause });
  }
}
