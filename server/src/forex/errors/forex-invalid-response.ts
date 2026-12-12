import { ForexError } from './forex-error.ts';

export class ForexInvalidResponse extends ForexError {
  readonly reason = 'invalid_response';
}
