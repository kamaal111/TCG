import { ForexError } from './forex-error.ts';

export class ForexRequestFailed extends ForexError {
  readonly reason = 'request_failed';
  readonly statusCode: number | undefined;

  constructor(message: string, options?: ErrorOptions & { statusCode?: number }) {
    super(message, options);
    this.statusCode = options?.statusCode;
  }
}
