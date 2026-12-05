import { aliasedTableColumn, sql, type SQL, type SQLWrapper } from 'drizzle-orm';
import type { AnyPgColumn, PgColumn } from 'drizzle-orm/pg-core';

export { caseOn, caseWhen, expression, scalarSubquery } from './expressions.ts';

type Scalar = string | number | bigint | boolean | null;

type JsonScalar = Exclude<Scalar, bigint>;

type JsonType = 'array' | 'boolean' | 'null' | 'number' | 'object' | 'string';

type JsonRecord = Readonly<Record<string, JsonScalar>>;

// Keep known keys in completions while allowing columns absent from the supplied records.
type RecordsetColumn<Row> =
  | (Row extends unknown ? `${Extract<keyof Row, string | number>}` : never)
  | (string & Record<never, never>);

type Operand = SQLWrapper | Scalar;

type RowComparison = '<' | '>';

type RowOperands = readonly [Operand, Operand, ...Operand[]];

type ArrayType = 'text' | 'uuid';

type CastType = 'text' | 'uuid' | 'integer' | 'numeric' | 'jsonb' | 'date' | 'timestamp';

type Setting = Readonly<{ name: string; value: string }>;

const ROW_COMPARISON = { '<': sql`<`, '>': sql`>` } as const;
const ARRAY_TYPE = { text: sql`text[]`, uuid: sql`uuid[]` } as const;

const CAST_TYPE = {
  text: sql`text`,
  uuid: sql`uuid`,
  integer: sql`integer`,
  numeric: sql`numeric`,
  jsonb: sql`jsonb`,
  date: sql`date`,
  timestamp: sql`timestamp`,
} as const;

export function compareRows<const Left extends RowOperands>(
  left: Left,
  operator: RowComparison,
  right: { readonly [Index in keyof Left]: Operand },
): SQL<boolean> {
  const leftRow = sql.join(
    left.map(value => sql`${value}`),
    sql`, `,
  );

  const rightRow = sql.join(
    right.map(value => sql`${value}`),
    sql`, `,
  );

  return sql<boolean>`(${leftRow}) ${ROW_COMPARISON[operator]} (${rightRow})`;
}

export function descNullsLast(expression: SQLWrapper): SQL {
  return sql`${expression} desc nulls last`;
}

export function alwaysTrue(): SQL<boolean> {
  return sql<boolean>`true`;
}

export function toChar(expression: AnyPgColumn<{ notNull: true }>, format: string): SQL<string>;
export function toChar(expression: SQLWrapper, format: string): SQL<string | null>;
export function toChar(expression: SQLWrapper, format: string): SQL<string | null> {
  return sql<string | null>`to_char(${expression}, ${format})`;
}

export function setLocalConfig(first: Setting, ...rest: readonly Setting[]): SQL {
  const settings = [first, ...rest].map(({ name, value }) => sql`set_config(${name}, ${value}, true)`);

  return sql`select ${sql.join(settings, sql`, `)}`;
}

function advisoryLockId(key: string): SQL {
  return sql`hashtextextended(${key}, 0)`;
}

export function advisoryTransactionLock(key: string): SQL {
  return sql`select pg_advisory_xact_lock(${advisoryLockId(key)})`;
}

export function tryAdvisoryTransactionLock(key: string): SQL {
  return sql`select pg_try_advisory_xact_lock(${advisoryLockId(key)}) as acquired`;
}

export function anyOf(expression: SQLWrapper, values: readonly string[], type: ArrayType): SQL<boolean> {
  return sql<boolean>`${expression} = any(${sql.param(values)}::${ARRAY_TYPE[type]})`;
}

export function cast<T>(expression: Operand, type: CastType): SQL<T> {
  return sql<T>`(${expression})::${CAST_TYPE[type]}`;
}

export function nullValue(): SQL<null> {
  return sql<null>`${null}`;
}

export function jsonValue(expression: SQLWrapper, key: string): SQL<unknown> {
  return sql`(${expression}->(${key}::text))`;
}

export function jsonText(expression: SQLWrapper, key: string | SQLWrapper): SQL<string | null> {
  return sql<string | null>`${expression}->>((${key})::text)`;
}

export function jsonFirstMatch(expression: SQLWrapper, path: string): SQL<unknown> {
  return sql`jsonb_path_query_first(${expression}, ${path}::jsonpath)`;
}

export function jsonPathText(expression: SQLWrapper, path: readonly string[]): SQL<string | null> {
  return sql<string | null>`${expression} #>> ${sql.param(path)}::text[]`;
}

export function jsonPath(expression: SQLWrapper, path: readonly string[]): SQL<unknown> {
  return sql<unknown>`${expression} #> ${sql.param(path)}::text[]`;
}

export function jsonType(expression: SQLWrapper): SQL<JsonType | null> {
  return sql<JsonType | null>`jsonb_typeof(${expression})`;
}

export function jsonbToTextRecordset<const Rows extends readonly JsonRecord[]>(
  records: Rows,
  alias: string,
  columns: readonly [RecordsetColumn<Rows[number]>, ...RecordsetColumn<Rows[number]>[]],
): SQL {
  const fields = columns.map(name => sql`${sql.identifier(name)} text`);

  return sql`jsonb_to_recordset(${JSON.stringify(records)}::jsonb) as ${sql.identifier(alias)}(${sql.join(fields, sql`, `)})`;
}

export function qualifiedColumn<T>(alias: string, name: string): SQL<T> {
  return sql<T>`${sql.identifier(alias)}.${sql.identifier(name)}`;
}

export function orderedDistinctArray<T>(column: PgColumn, predicate: SQLWrapper | undefined): SQL<T[] | null> {
  return sql<T[] | null>`array_agg(distinct ${column} order by ${column}) filter (where ${predicate ?? alwaysTrue()})`;
}

export function excluded(column: PgColumn): SQL {
  return sql`${aliasedTableColumn(column, 'excluded')}`;
}

export function isDistinctFrom(left: SQLWrapper, right: Operand): SQL<boolean> {
  return sql<boolean>`${left} is distinct from ${right}`;
}

export function isNotDistinctFrom(left: SQLWrapper, right: Operand): SQL<boolean> {
  return sql<boolean>`${left} is not distinct from ${right}`;
}

export function coalesce<T>(first: SQLWrapper, second: SQLWrapper, ...rest: readonly SQLWrapper[]): SQL<T> {
  return sql<T>`coalesce(${sql.join([first, second, ...rest], sql`, `)})`;
}

export function lower(expression: SQLWrapper): SQL<string | null> {
  return sql<string | null>`lower(${expression})`;
}

export function upper(expression: SQLWrapper): SQL<string | null> {
  return sql<string | null>`upper(${expression})`;
}

export function trim(expression: SQLWrapper): SQL<string | null> {
  return sql<string | null>`btrim(${expression})`;
}

export function regexpReplaceAll(expression: SQLWrapper, pattern: string, replacement: string): SQL<string | null> {
  return sql<string | null>`regexp_replace(${expression}, ${pattern}, ${replacement}, 'g')`;
}

export function normalizeNFKC(expression: SQLWrapper): SQL<string | null> {
  return sql<string | null>`normalize(${expression}, NFKC)`;
}

export function splitPart(expression: SQLWrapper, separator: string, index: number): SQL<string | null> {
  return sql<string | null>`split_part(${expression}, ${separator}, ${index})`;
}

export function stringPosition(expression: SQLWrapper, substring: string): SQL<number | null> {
  return sql<number | null>`strpos(${expression}, ${substring})`;
}

export function nullIf<T>(expression: SQLWrapper, value: Scalar): SQL<T | null> {
  return sql<T | null>`nullif(${expression}, ${value})`;
}

export function increment(expression: SQLWrapper): SQL<number> {
  return sql<number>`${expression} + 1`;
}

export function decrementToZero(expression: SQLWrapper): SQL<number> {
  return sql<number>`greatest(${expression} - 1, 0)`;
}

export function now(): SQL {
  return sql`now()`;
}

export function collate<T>(expression: SQL<T>, collation: string): SQL<T> {
  return sql<T>`(${expression}) collate ${sql.identifier(collation)}`;
}

export function roundNumeric(expression: SQLWrapper, scale: number): SQL<string | null> {
  return sql<string | null>`round(${expression}, ${scale})`;
}

export function multiplyNumeric(left: SQLWrapper, right: SQLWrapper): SQL<string | null> {
  return sql<string | null>`((${left}) * (${right}))`;
}

export function divideNumeric(left: SQLWrapper, right: SQLWrapper): SQL<string | null> {
  return sql<string | null>`((${left}) / (${right}))`;
}
