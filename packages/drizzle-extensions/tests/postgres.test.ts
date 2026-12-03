import {
  advisoryTransactionLock,
  anyOf,
  caseOn,
  cast,
  compareRows,
  collate,
  excluded,
  jsonbToTextRecordset,
  jsonFirstMatch,
  jsonPathText,
  jsonText,
  jsonType,
  jsonValue,
  lower,
  orderedDistinctArray,
  qualifiedColumn,
  setLocalConfig,
  tryAdvisoryTransactionLock,
} from 'drizzle-extensions/postgres';
import { eq } from 'drizzle-orm';
import { jsonb, PgDialect, pgTable, text, timestamp } from 'drizzle-orm/pg-core';

const items = pgTable('items', {
  id: text('id').notNull(),
  addedAt: timestamp('added_at').notNull(),
  label: text('display"label'),
  data: jsonb('data'),
});

const dialect = new PgDialect();

test.each([
  { ids: ["O'Reilly"], type: 'text', sql: '"items"."id" = any($1::text[])' },
  { ids: [], type: 'uuid', sql: '"items"."id" = any($1::uuid[])' },
] as const)('binds $ids as one $type array', ({ ids, type, sql }) => {
  expect(dialect.sqlToQuery(anyOf(items.id, ids, type))).toMatchObject({ sql, params: [ids] });
});

test('composes a tuple cursor without routing its microseconds through a JavaScript Date', () => {
  const cursor = '2026-07-20T10:30:00.000001Z';
  const fragment = compareRows([items.addedAt, items.id], '<', [cast<string>(cursor, 'timestamp'), 'next']);

  expect(dialect.sqlToQuery(fragment)).toMatchObject({
    sql: '("items"."added_at", "items"."id") < (($1)::timestamp, $2)',
    params: [cursor, 'next'],
  });
});

test('binds JSON path segments individually in a single array parameter', () => {
  const path = ['a,b', 'display"name'];
  const fragment = eq(jsonPathText(items.label, path), 'some value');

  expect(dialect.sqlToQuery(fragment)).toMatchObject({
    sql: '"items"."display""label" #>> $1::text[] = $2',
    params: [path, 'some value'],
  });
});

test('quotes recordset identifiers separately from its JSON data', () => {
  const fragment = jsonbToTextRecordset([{ 'display"name': "O'Reilly" }], 'select', ['display"name', 'missing']);

  expect(dialect.sqlToQuery(fragment)).toMatchObject({
    sql: 'jsonb_to_recordset($1::jsonb) as "select"("display""name" text, "missing" text)',
    params: [JSON.stringify([{ 'display"name': "O'Reilly" }])],
  });
  expect(dialect.sqlToQuery(qualifiedColumn('select', 'display"name')).sql).toBe('"select"."display""name"');
  expect(dialect.sqlToQuery(excluded(items.label)).sql).toBe('"excluded"."display""label"');
});

test('keeps CASE branch order and uses the fallback alone when there are no branches', () => {
  const branches = [
    { when: 'old', result: "O'Reilly" },
    { when: 'later', result: 'Later' },
  ];

  expect(dialect.sqlToQuery(caseOn(items.id, branches, items.label))).toMatchObject({
    sql: 'case "items"."id" when $1 then $2 when $3 then $4 else "items"."display""label" end',
    params: ['old', "O'Reilly", 'later', 'Later'],
  });
  expect(dialect.sqlToQuery(caseOn(items.id, [], items.label)).sql).toBe('"items"."display""label"');
});

test('binds ordered local settings and a lock key with its result alias', () => {
  expect(
    dialect.sqlToQuery(
      setLocalConfig({ name: 'statement_timeout', value: '800' }, { name: 'lock_timeout', value: '300' }),
    ),
  ).toMatchObject({
    sql: 'select set_config($1, $2, true), set_config($3, $4, true)',
    params: ['statement_timeout', '800', 'lock_timeout', '300'],
  });
  expect(dialect.sqlToQuery(advisoryTransactionLock('account:someone'))).toMatchObject({
    sql: 'select pg_advisory_xact_lock(hashtextextended($1, 0))',
    params: ['account:someone'],
  });
  expect(dialect.sqlToQuery(tryAdvisoryTransactionLock('account:someone'))).toMatchObject({
    sql: 'select pg_try_advisory_xact_lock(hashtextextended($1, 0)) as acquired',
    params: ['account:someone'],
  });
});

test('orders distinct values by the selected column and binds the filter', () => {
  const predicate = eq(items.label, 'visible');

  expect(dialect.sqlToQuery(orderedDistinctArray<string>(items.id, predicate))).toMatchObject({
    sql: 'array_agg(distinct "items"."id" order by "items"."id") filter (where "items"."display""label" = $1)',
    params: ['visible'],
  });
});

test('binds a JSON path and both object keys when extracting a nested field', () => {
  const path = '$[*] ? (@.active == true)';
  const first = jsonFirstMatch(jsonValue(items.data, 'choices'), path);

  expect(dialect.sqlToQuery(jsonText(first, 'name'))).toMatchObject({
    sql: 'jsonb_path_query_first(("items"."data"->($1::text)), $2::jsonpath)->>(($3)::text)',
    params: ['choices', path, 'name'],
  });
});

test('reads the JSON type from the supplied expression', () => {
  expect(dialect.sqlToQuery(jsonType(items.data)).sql).toBe('jsonb_typeof("items"."data")');
});

test('composes a collated ordering with a quoted collation name', () => {
  expect(dialect.sqlToQuery(collate(lower(items.label), 'C')).sql).toBe(
    '(lower("items"."display""label")) collate "C"',
  );
});
