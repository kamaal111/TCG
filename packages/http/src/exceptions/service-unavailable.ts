import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class ServiceUnavailable extends APIException {
  constructor(
    c: ExceptionContext | undefined,
    options: { message: string; code: string; headers?: Headers; cause?: unknown },
  ) {
    super(c, CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE, options);
  }
}
