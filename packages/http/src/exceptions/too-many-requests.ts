import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class TooManyRequests extends APIException {
  constructor(c: ExceptionContext | undefined, options: { message: string; code: string; headers?: Headers }) {
    super(c, CONTENTFUL_STATUS_CODES.TOO_MANY_REQUESTS, options);
  }
}
