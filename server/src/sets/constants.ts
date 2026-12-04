export const SETS_ROUTE_NAME = '/sets';
export const SETS_OPENAPI_TAG = 'Sets';

export const SET_LIST_SECTION_MAP = {
  ALL: 'all',
  IN_PROGRESS: 'in_progress',
  ALL_SETS: 'all_sets',
} as const;

export const SET_LIST_SORT_MAP = {
  OWNED_COUNT_ASCENDING: 'owned_count_asc',
  OWNED_COUNT_DESCENDING: 'owned_count_desc',
} as const;

export const SET_CHECKLIST_FILTER_MAP = {
  ALL: 'all',
  MISSING: 'missing',
  OWNED: 'owned',
} as const;
