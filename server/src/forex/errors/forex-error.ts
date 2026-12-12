import { InternalServerError } from '@tcg/http/exceptions';

export abstract class ForexError extends InternalServerError {
  abstract readonly reason: string;

  constructor(message: string, options?: ErrorOptions) {
    super(undefined, { diagnosticMessage: message, cause: options?.cause });
  }
}
