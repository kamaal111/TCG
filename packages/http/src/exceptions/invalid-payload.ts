import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class InvalidPayload<TContext = unknown> extends APIException<TContext> {
  constructor(c: ExceptionContext | undefined, options?: { message?: string; context?: TContext }) {
    super(c, CONTENTFUL_STATUS_CODES.BAD_REQUEST, {
      message: options?.message ?? 'Invalid payload',
      code: 'INVALID_PAYLOAD',
      context: options?.context,
    });
  }
}
