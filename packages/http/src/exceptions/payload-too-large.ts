import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import type { ExceptionContext } from './api-exception.ts';
import { APIException } from './api-exception.ts';

export class PayloadTooLarge extends APIException {
  constructor(c: ExceptionContext | undefined, options: { message: string; code: string }) {
    super(c, CONTENTFUL_STATUS_CODES.PAYLOAD_TOO_LARGE, options);
  }
}
