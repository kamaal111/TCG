import { InternalServerError, type ExceptionContext } from '@tcg/http/exceptions';

class PricingInternalFailure extends InternalServerError {
  override readonly cause: Error;

  constructor(c: ExceptionContext, cause: Error) {
    super(c, { cause });
    this.cause = cause;
  }
}

export class PricingOperationFailed extends PricingInternalFailure {
  readonly reason = 'operation_failed';
}
