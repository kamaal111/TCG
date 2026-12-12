import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class InternalServerError extends APIException {
  constructor(c?: ExceptionContext, options?: { cause?: unknown; diagnosticMessage?: string }) {
    super(c, CONTENTFUL_STATUS_CODES.INTERNAL_SERVER_ERROR, {
      message: 'Something went wrong',
      code: 'INTERNAL_SERVER_ERROR',
      cause: options?.cause,
      diagnosticMessage: options?.diagnosticMessage,
    });
  }
}
