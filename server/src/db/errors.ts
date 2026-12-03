import { toError } from '../utils/results.ts';
import type { GetRecordValues } from '../utils/type-utils.ts';

const POSTGRES_ERROR_CODES = {
  '55P03': 'lock_not_available',
  '57014': 'query_canceled',
  '25P04': 'transaction_timeout',
} as const;

type PostgresErrorCode = GetRecordValues<typeof POSTGRES_ERROR_CODES>;

export function classifyPostgresError(error: Error): PostgresErrorCode | undefined {
  const code = postgresErrorCode(error);

  if (code === '55P03' || code === '57014' || code === '25P04') {
    return POSTGRES_ERROR_CODES[code];
  }

  return undefined;
}

export function isPostgresUniqueViolation(error: Error, constraint: string): boolean {
  for (let cause: unknown = error; cause instanceof Error; cause = cause.cause) {
    if (hasPostgresErrorCode(cause) && cause.code === '23505' && 'constraint' in cause) {
      return cause.constraint === constraint;
    }
  }

  return false;
}

function postgresErrorCode(error: Error): string | undefined {
  if (hasPostgresErrorCode(error)) {
    return error.code;
  }

  if (error.cause != null) {
    return postgresErrorCode(toError(error.cause));
  }

  return undefined;
}

function hasPostgresErrorCode(error: Error): error is Error & { code: string } {
  if (!('code' in error)) {
    return false;
  }

  return typeof error.code === 'string';
}
