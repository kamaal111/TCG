import { InvalidValidation, type ExceptionContext } from '@tcg/http/exceptions';

import type { ALL_GAMES_SEARCH_CURSOR_VERSION, decodeSearchCursor } from '../utils/pagination.ts';

type AllGamesCursor = Extract<
  ReturnType<typeof decodeSearchCursor>,
  { version: typeof ALL_GAMES_SEARCH_CURSOR_VERSION }
>;

export function allGamesOffsets(cursor: AllGamesCursor | undefined) {
  return cursor == null
    ? { pokemon: 0, one_piece: 0 }
    : { pokemon: cursor.pokemon ?? null, one_piece: cursor.one_piece ?? null };
}

export function expiredCursor(context: ExceptionContext) {
  return new InvalidValidation(context, [{ path: ['cursor'], message: 'Search cursor has expired. Search again.' }]);
}
