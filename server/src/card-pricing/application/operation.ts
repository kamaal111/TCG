import type { ExceptionContext } from '@tcg/http/exceptions';
import type { ResultAsync } from 'neverthrow';

import { toError } from '../../utils/results.ts';
import type { PricingCoordinator } from '../coordinator.ts';
import type { PricingIdentity as PricingLock } from '../coordinator.ts';
import {
  CARD_PRICING_EXCEPTION_CODES,
  PricingLockTimeout,
  PricingLockUnavailable,
  PricingProviderUnavailable,
  PricingOperationFailed,
  type PricingLockError,
} from '../exceptions.ts';
import { PRICING_EVENT_MAP, type pricingLogger } from '../logging.ts';

export interface PricingOperationDependencies {
  exception: ExceptionContext;
  pricingCoordinator: PricingCoordinator;
  pricingLogger: ReturnType<typeof pricingLogger>;
}

export class PricingOperation {
  private readonly dependencies: PricingOperationDependencies;

  constructor(c: PricingOperationDependencies) {
    this.dependencies = c;
  }

  withPricingLock<T>(lock: PricingLock, operation: () => Promise<T>): ResultAsync<T, PricingLockError> {
    const lockStartedAt = performance.now();
    let lockWaitMs = 0;
    let acquired = false;

    return this.dependencies.pricingCoordinator
      .runExclusive(lock, async () => {
        lockWaitMs = Math.round(performance.now() - lockStartedAt);
        acquired = true;

        return operation();
      })
      .map(value => {
        this.logLock({ lock, lockStatus: 'acquired', lockWaitMs, outcome: 'success' });

        return value;
      })
      .mapErr((error): PricingLockError => {
        if (!acquired) {
          lockWaitMs = Math.round(performance.now() - lockStartedAt);
        }

        const cause = toError(error.cause);
        const timedOut = error.reason === 'timeout';

        let failure: PricingLockError;
        let errorCode: string;
        let lockStatus: 'acquired' | 'failed' | 'timeout';

        if (timedOut) {
          failure = new PricingLockTimeout(this.dependencies.exception, cause);
          errorCode = CARD_PRICING_EXCEPTION_CODES.PRICING_LOCK_TIMEOUT;
          lockStatus = 'timeout';
        } else if (!acquired) {
          failure = new PricingLockUnavailable(this.dependencies.exception, cause);
          errorCode = CARD_PRICING_EXCEPTION_CODES.PRICING_LOCK_UNAVAILABLE;
          lockStatus = 'failed';
        } else if (cause instanceof PricingProviderUnavailable) {
          failure = cause;
          errorCode = CARD_PRICING_EXCEPTION_CODES.PRICING_PROVIDER_UNAVAILABLE;
          lockStatus = 'acquired';
        } else {
          failure = new PricingOperationFailed(this.dependencies.exception, cause);
          errorCode = 'PRICING_OPERATION_FAILED';
          lockStatus = 'acquired';
        }

        this.logLock({
          lock,
          lockStatus,
          lockWaitMs,
          outcome: 'failure',
          errorCode,
          failure,
        });

        return failure;
      });
  }

  private logLock({
    lock,
    lockStatus,
    lockWaitMs,
    outcome,
    errorCode,
    failure,
  }: {
    lock: PricingLock;
    lockStatus: 'acquired' | 'failed' | 'timeout';
    lockWaitMs: number;
  } & (
    | { outcome: 'success'; errorCode?: never; failure?: never }
    | { outcome: 'failure'; errorCode: string; failure: PricingLockError }
  )) {
    const fields = {
      event: PRICING_EVENT_MAP.LOCK_COMPLETED,
      game: lock.game,
      lock_key_type: lock.keyType,
      lock_status: lockStatus,
      lock_wait_ms: lockWaitMs,
      priced_on: lock.pricedOn,
    } as const;

    const logger = this.dependencies.pricingLogger;

    if (outcome === 'success') {
      logger.info({ ...fields, outcome }, 'Completed a card pricing lock operation.');

      return;
    }

    if (failure instanceof PricingOperationFailed) {
      logger.error(
        { ...fields, outcome, error_code: errorCode, err: failure },
        'Failed a card pricing lock operation unexpectedly.',
      );

      return;
    }

    logger.warn({ ...fields, outcome, error_code: errorCode }, 'Completed a card pricing lock operation.');
  }
}
