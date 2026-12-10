import { inArray, sql, type SQL, type SQLWrapper } from 'drizzle-orm';
import type { SQLiteTable } from 'drizzle-orm/sqlite-core';

export { caseWhen, expression, scalarSubquery } from './expressions.ts';

export function ftsMatch(target: SQLiteTable | SQLWrapper, query: string): SQL<boolean> {
  return sql<boolean>`${target} MATCH ${query}`;
}

export function containsSpaceDelimitedTerm(expression: SQLWrapper, term: string): SQL<boolean> {
  return sql<boolean>`instr(' ' || ${expression} || ' ', ${` ${term} `}) > 0`;
}

export function concatWithSpace(left: SQLWrapper, right: SQLWrapper): SQL<string | null> {
  return sql<string | null>`${left} || ' ' || ${right}`;
}

export function jsonEachHasAny(expression: SQLWrapper, values: readonly string[]): SQL<boolean> {
  return sql<boolean>`exists (select 1 from json_each(${expression}) where ${inArray(sql`value`, values)})`;
}

export function integer(value: bigint): SQL<number> {
  return sql`${value}`.mapWith(Number);
}

export function sumExpressions(terms: readonly SQLWrapper[]): SQL<number> {
  if (terms.length === 0) {
    return integer(0n);
  }

  return sql`${sql.join(
    terms.map(term => sql`(${term})`),
    sql` + `,
  )}`.mapWith(Number);
}

export function rowNumber(partitionBy: SQLWrapper, orderBy: readonly [SQLWrapper, ...SQLWrapper[]]): SQL<number> {
  return sql`row_number() over (partition by ${partitionBy} order by ${sql.join([...orderBy], sql`, `)})`.mapWith(
    Number,
  );
}
