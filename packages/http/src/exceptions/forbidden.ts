import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import { APIException } from './api-exception.ts';

export class Forbidden extends APIException {
  constructor() {
    super(undefined, CONTENTFUL_STATUS_CODES.FORBIDDEN, { message: 'Forbidden', code: 'FORBIDDEN' });
  }
}
