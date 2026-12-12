import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class Unauthorized extends APIException {
  constructor(c: ExceptionContext | undefined, options?: { message?: string; code?: string }) {
    super(c, CONTENTFUL_STATUS_CODES.UNAUTHORIZED, {
      message: options?.message ?? 'Unauthorized',
      code: options?.code ?? 'UNAUTHORIZED',
    });
  }
}
