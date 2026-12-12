import { CONTENTFUL_STATUS_CODES } from '../status.ts';
import { APIException } from './api-exception.ts';

export class Conflict extends APIException {
  constructor(options: { message: string; code: string }) {
    super(undefined, CONTENTFUL_STATUS_CODES.CONFLICT, options);
  }
}
