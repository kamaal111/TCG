import { setLocalConfig, tryAdvisoryTransactionLock } from 'drizzle-extensions/postgres';
import { z } from 'zod';

import { collectionAccountLockKey, type Transaction } from './collection-transactions.ts';
import {
  CollectionAccountBusy,
  CollectionCapacityBusy,
  CollectionOperationTimeout,
} from '../../collections/exceptions.ts';
import type { CollectionPolicy } from '../../collections/types.ts';
import { classifyPostgresError } from '../../db/errors.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

const LockResultSchema = z.object({ rows: z.tuple([z.object({ acquired: z.boolean() })]) });

export async function admitCollectionOperation(
  tx: Transaction,
  identity: AuthenticatedIdentity,
  policy: CollectionPolicy,
) {
  await tx.execute(
    setLocalConfig(
      { name: 'statement_timeout', value: String(policy.COLLECTION_STATEMENT_TIMEOUT_MS) },
      { name: 'lock_timeout', value: String(policy.COLLECTION_LOCK_TIMEOUT_MS) },
      { name: 'transaction_timeout', value: String(policy.COLLECTION_OPERATION_TIMEOUT_MS) },
    ),
  );

  const account = LockResultSchema.parse(
    await tx.execute(tryAdvisoryTransactionLock(collectionAccountLockKey(identity))),
  );

  if (!account.rows[0].acquired) {
    throw new CollectionAccountBusy();
  }

  for (let slot = 0; slot < policy.COLLECTION_CONCURRENCY; slot += 1) {
    const permit = LockResultSchema.parse(await tx.execute(tryAdvisoryTransactionLock('collections.capacity:' + slot)));

    if (permit.rows[0].acquired) {
      return;
    }
  }

  throw new CollectionCapacityBusy();
}

export function collectionOperationError(error: Error): Error {
  const code = classifyPostgresError(error);

  if (code === 'query_canceled' || code === 'transaction_timeout' || code === 'lock_not_available') {
    return new CollectionOperationTimeout(error);
  }

  return error;
}
