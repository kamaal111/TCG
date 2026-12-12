import buffer from 'node:buffer';
import crypto from 'node:crypto';

import { InvalidValidation } from '@tcg/http/exceptions';
import type { MiddlewareHandler } from 'hono';
import { z } from 'zod';

import type { HonoContext, HonoEnvironment } from '../context.ts';
import type { ForexDisplayContext } from '../forex/display.ts';
import type { ForexService } from '../forex/service.ts';

export const SEARCH_SORT_MAP = {
  PRICE_ASCENDING: 'price_asc',
  PRICE_DESCENDING: 'price_desc',
  NAME_ASCENDING: 'name_asc',
  NAME_DESCENDING: 'name_desc',
  COLLECTOR_NUMBER_ASCENDING: 'collector_number_asc',
  COLLECTOR_NUMBER_DESCENDING: 'collector_number_desc',
} as const;

export const SORT_FIELD_MAP = {
  PRICE: 'price',
  NAME: 'name',
  COLLECTOR_NUMBER: 'collector_number',
} as const;

export const SORT_DIRECTION_MAP = { ASCENDING: 'asc', DESCENDING: 'desc' } as const;

export type SearchSort = (typeof SEARCH_SORT_MAP)[keyof typeof SEARCH_SORT_MAP];

// The wire values encode the field and the direction. Each direction shares the same field rules.
const SortFieldSchema = z.enum(SORT_FIELD_MAP);

export function searchSortField(sort: SearchSort) {
  return SortFieldSchema.parse(sort.slice(0, sort.lastIndexOf('_')));
}

export function searchSortSchema<Choice extends string>(choices: readonly Choice[], defaultOrder?: string) {
  return z
    .enum(choices)
    .optional()
    .meta({ description: `One result order. Omit for ${defaultOrder ?? 'the default order'}.` });
}

export function validateSearchSort(otherOrderParameter?: string): MiddlewareHandler<HonoEnvironment> {
  return async (c, next) => {
    const values = c.req.queries('sort') ?? [];

    if (
      values.length > 1 ||
      (values.length > 0 && otherOrderParameter != null && c.req.query(otherOrderParameter) != null)
    ) {
      throw new InvalidValidation(c, [{ path: ['sort'], message: 'Select at most one sort order' }]);
    }

    await next();
  };
}

function isPriceSort(sort: string | undefined): boolean {
  return sort?.startsWith(`${SORT_FIELD_MAP.PRICE}_`) ?? false;
}

export function isDescendingSort(sort: string): boolean {
  return sort.endsWith(`_${SORT_DIRECTION_MAP.DESCENDING}`);
}

export async function searchSortDisplay(c: HonoContext, sort: string | undefined) {
  if (!isPriceSort(sort)) {
    return undefined;
  }

  return priceSortDisplay(c.get('forexService'));
}

export async function priceSortDisplay(service: Pick<ForexService, 'displayContext'>) {
  const result = await service.displayContext();

  if (result.isErr()) {
    throw result.error;
  }

  return result.value;
}

export const sortCursorFields = {
  sortScope: z
    .string()
    .regex(/^[a-f0-9]{64}$/)
    .optional(),
  sortValue: z.string().optional(),
};

export function searchSortScope(
  sort: string | undefined,
  display: ForexDisplayContext | undefined,
  filters: readonly unknown[],
) {
  // Price cursors also depend on the exchange-rate snapshot.
  return sort != null
    ? crypto.hash('sha256', JSON.stringify([sort, display?.currency, display?.snapshot?.date, filters]))
    : undefined;
}

export function validateSortCursor(
  cursor: { sortScope?: string; sortValue?: string } | undefined,
  scope: string | undefined,
  accepts: (value: string | undefined) => boolean,
) {
  if (cursor == null) {
    return;
  }

  if (cursor.sortScope !== scope || !accepts(cursor.sortValue)) {
    throw new InvalidValidation(undefined, [{ path: ['cursor'], message: 'Invalid pagination cursor' }]);
  }
}

// The input supplies the tie order. Compute each sort key once and leave missing keys last.
export function orderBySortKey<Row, Key>(
  rows: readonly Row[],
  key: (row: Row) => Key | undefined,
  compare: (a: Key, b: Key) => number,
  descending: boolean,
) {
  return rows
    .map(row => ({ row, key: key(row) }))
    .sort((a, b) => {
      if (a.key == null) {
        return b.key == null ? 0 : 1;
      }

      if (b.key == null) {
        return -1;
      }

      const result = compare(a.key, b.key);

      return descending ? -result : result;
    })
    .map(({ row }) => row);
}

// Match the C collation used by ordered card queries.
export const nameSortKey = (name: string) => buffer.Buffer.from(name.toLowerCase());
export const compareNameSortKeys = (a: Uint8Array, b: Uint8Array) => buffer.Buffer.compare(a, b);

export function comparePriceSortKeys(a: bigint, b: bigint) {
  if (a === b) {
    return 0;
  }

  return a < b ? -1 : 1;
}
