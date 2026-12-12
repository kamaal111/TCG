import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class NotFound extends APIException {
  constructor(c: ExceptionContext | undefined, options?: { message?: string; code?: string }) {
    super(c, CONTENTFUL_STATUS_CODES.NOT_FOUND, {
      message: options?.message ?? 'Not found',
      code: options?.code ?? 'NOT_FOUND',
    });
  }
}
