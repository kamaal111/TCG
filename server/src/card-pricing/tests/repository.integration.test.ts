import assert from 'node:assert/strict';

import { APIException } from '@tcg/http/exceptions';
import { createRequestLogger } from '@tcg/http/logging';
import { Context } from 'hono';
import { ResultAsync } from 'neverthrow';
import { Client } from 'pg';

import type { HonoEnvironment } from '../../context.ts';
import type { Database } from '../../db/index.ts';
import env from '../../env.ts';
import { createPostgresPersistence } from '../../persistence/postgres/index.ts';
import { integrationTest as baseIntegrationTest } from '../../tests/fixtures.ts';
import { PricingOperation } from '../application/operation.ts';
import {
  PricingLockTimeout,
  PricingLockUnavailable,
  PricingProviderUnavailable,
  PricingOperationFailed,
  type PricingLockError,
} from '../exceptions.ts';
import { pricingLogger } from '../logging.ts';
import { todayUTC } from '../utils/query.ts';

function createRepository(db: Database, requestId: string) {
  const c = new Context<HonoEnvironment>(new Request('http://localhost'));
  c.set('persistence', createPostgresPersistence(db, env.PRICING_LOCK_TIMEOUT_MS));
  c.set('requestId', requestId);
  c.set(
    'logger',
    createRequestLogger({
      requestId,
      method: 'GET',
      path: '/test',
      url: 'http://localhost/test',
      mode: 'TEST',
      userAgent: undefined,
    }),
  );

  return {
    c,
    repository: new PricingOperation({
      exception: c,
      pricingLogger: pricingLogger(c),
      pricingCoordinator: c.get('persistence').pricingCoordinator,
    }),
  };
}

function pricingLock() {
  return {
    game: 'pokemon',
    key: `test:pricing:${crypto.randomUUID()}`,
    keyType: 'card',
    pricedOn: todayUTC(),
  } as const;
}

const integrationTest = baseIntegrationTest.extend('pricing', async ({ db, createTestRequestId }, { onCleanup }) => {
  const requestId = createTestRequestId();
  const fixture = createRepository(db, requestId);
  onCleanup(() => fixture.c.get('persistence').close());

  return { ...fixture, requestId };
});

describe('Pricing repository lock results', () => {
  integrationTest(
    'returns Ok after the locked operation succeeds',
    async ({ pricing: { requestId, repository }, getLogsForRequestId }) => {
      const value = { matched: true };
      const pending = repository.withPricingLock(pricingLock(), async () => value);
      expect(pending).toBeInstanceOf(ResultAsync);
      expectTypeOf(pending).toEqualTypeOf<ResultAsync<typeof value, PricingLockError>>();
      expectTypeOf<PricingLockError>().toExtend<APIException>();

      const result = await pending.map(value => ({ original: value }));

      assert(result.isOk());
      expect(result.value.original).toBe(value);
      expect(getLogsForRequestId(requestId)).toEqual(
        expect.arrayContaining([
          expect.objectContaining({ event: 'pricing.lock.completed', outcome: 'success', lock_status: 'acquired' }),
        ]),
      );
    },
  );

  integrationTest(
    'wraps unexpected failures in an API exception and releases the lock',
    async ({ pricing: { requestId, repository }, getLogsForRequestId }) => {
      const lock = pricingLock();
      const failure = new Error('Operation failed');

      const result = await repository.withPricingLock(lock, async () => {
        throw failure;
      });

      assert(result.isErr());
      expect(result.error).toBeInstanceOf(APIException);
      expect(result.error.cause).toBe(failure);
      expect(result.error).toBeInstanceOf(PricingOperationFailed);
      expect(result.error.status).toBe(500);
      expect(await result.error.getResponse().json()).toEqual({
        message: 'Something went wrong',
        code: 'INTERNAL_SERVER_ERROR',
      });
      expect(getLogsForRequestId(requestId)).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            event: 'pricing.lock.completed',
            outcome: 'failure',
            lock_status: 'acquired',
            error_code: 'PRICING_OPERATION_FAILED',
          }),
        ]),
      );

      const retry = await repository.withPricingLock(lock, async () => 'recovered');
      assert(retry.isOk());
      expect(retry.value).toBe('recovered');
    },
  );

  integrationTest(
    'returns a provider failure without replacing its identity',
    async ({ pricing: { c, requestId, repository }, getLogsForRequestId }) => {
      const failure = new PricingProviderUnavailable(c);

      const result = await repository.withPricingLock(pricingLock(), async () => {
        throw failure;
      });

      assert(result.isErr());
      expect(result.error).toBeInstanceOf(APIException);
      expect(result.error).toBe(failure);
      expect(getLogsForRequestId(requestId)).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            event: 'pricing.lock.completed',
            outcome: 'failure',
            lock_status: 'acquired',
            error_code: 'PRICING_PROVIDER_UNAVAILABLE',
          }),
        ]),
      );
    },
  );

  integrationTest(
    'returns a typed acquisition failure without running the operation',
    async ({ pricing: { c, requestId, repository }, getLogsForRequestId }) => {
      await c.get('persistence').close();
      let ran = false;

      const result = await repository.withPricingLock(pricingLock(), async () => {
        ran = true;

        return 'unexpected';
      });

      assert(result.isErr());
      expect(result.error).toBeInstanceOf(APIException);
      expect(result.error).toBeInstanceOf(PricingLockUnavailable);
      expect(result.error.status).toBe(503);
      expect(result.error.getResponse().headers.get('Retry-After')).toBe('1');
      expect(result.error.cause).toBeInstanceOf(Error);
      expect(ran).toBe(false);
      expect(getLogsForRequestId(requestId)).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            event: 'pricing.lock.completed',
            lock_status: 'failed',
            error_code: 'PRICING_LOCK_UNAVAILABLE',
          }),
        ]),
      );
    },
  );

  integrationTest(
    'returns Err for a lock timeout without running the operation',
    async ({ pricing: { requestId, repository }, connectionString, getLogsForRequestId }) => {
      const lock = pricingLock();
      const holder = new Client({ connectionString });
      await holder.connect();

      try {
        await holder.query('begin');
        await holder.query('select pg_advisory_xact_lock(hashtextextended($1, 0))', [lock.key]);

        let ran = false;

        const result = await repository.withPricingLock(lock, async () => {
          ran = true;

          return 'unexpected';
        });

        assert(result.isErr());
        expect(result.error).toBeInstanceOf(APIException);
        expect(result.error).toBeInstanceOf(PricingLockTimeout);
        expect(result.error.status).toBe(503);
        expect(result.error.getResponse().headers.get('Retry-After')).toBe('1');
        expect(result.error.cause).toBeInstanceOf(Error);
        expect(ran).toBe(false);
        expect(getLogsForRequestId(requestId)).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              event: 'pricing.lock.completed',
              outcome: 'failure',
              lock_status: 'timeout',
              error_code: 'PRICING_LOCK_TIMEOUT',
            }),
          ]),
        );
      } finally {
        await holder.query('rollback');
        await holder.end();
      }
    },
  );
});
