import { z } from 'zod';

import { SET_LIST_SECTION_MAP } from './constants.ts';
import type { setChecklists } from './domain/checklist.ts';
import { listSortRegistry } from '../schemas/list-options.ts';
import { orderBySortKey, searchSortSchema } from '../schemas/search-sort.ts';

type SetListRow = ReturnType<typeof setChecklists>['ordered'][number];

export interface SetListContext {
  readonly collected: (row: SetListRow) => number;
  readonly total: (row: SetListRow) => number;
}

interface SetListOrder {
  readonly rows: readonly SetListRow[];
  readonly context: SetListContext;
  readonly descending: boolean;
}

function orderSetsBy<Key>(key: (row: SetListRow, context: SetListContext) => Key, compare: (a: Key, b: Key) => number) {
  return ({ rows, context, descending }: SetListOrder) => {
    return orderBySortKey(rows, row => key(row, context), compare, descending);
  };
}

export const SetListSectionSchema = z.enum(SET_LIST_SECTION_MAP).optional().meta({
  description:
    'Use all for untouched sets, in_progress for sets with owned cards (including completed sets), or all_sets for both. Defaults to all.',
  example: SET_LIST_SECTION_MAP.IN_PROGRESS,
});

export const setListSectionMatches = {
  [SET_LIST_SECTION_MAP.ALL]: (row, context) => context.collected(row) === 0,
  [SET_LIST_SECTION_MAP.IN_PROGRESS]: (row, context) => context.collected(row) > 0,
  [SET_LIST_SECTION_MAP.ALL_SETS]: () => true,
} satisfies Record<
  NonNullable<z.output<typeof SetListSectionSchema>>,
  (row: SetListRow, context: SetListContext) => boolean
>;

export const setListSorts = listSortRegistry({
  owned_count: orderSetsBy(
    (row, context) => context.collected(row),
    (a, b) => a - b,
  ),
});

export const SetListSortSchema = searchSortSchema(setListSorts.keys, 'catalog order');
