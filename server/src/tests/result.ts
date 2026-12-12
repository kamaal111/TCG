import assert from 'node:assert/strict';

import type { Result } from 'neverthrow';

export function expectResultValue<T, E>(result: Result<T, E>): T {
  assert(result.isOk(), 'Expected a successful result');

  return result.value;
}

export function expectResultError<T, E>(result: Result<T, E>): E {
  assert(result.isErr(), 'Expected an error result');

  return result.error;
}
