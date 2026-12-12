import { APIException } from '@tcg/http/exceptions';

export abstract class ForexException extends APIException {
  abstract readonly reason: string;
}
