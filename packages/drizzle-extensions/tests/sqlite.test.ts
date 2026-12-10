import sqlite from 'node:sqlite';

import {
  caseWhen,
  concatWithSpace,
  containsSpaceDelimitedTerm,
  ftsMatch,
  integer,
  jsonEachHasAny,
  rowNumber,
  sumExpressions,
} from 'drizzle-extensions/sqlite';
import { desc } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-sqlite';
import { integer as columnInteger, sqliteTable, SQLiteDialect, text } from 'drizzle-orm/sqlite-core';

const documents = sqliteTable('documents', { body: text().notNull() });

const items = sqliteTable('items', {
  id: columnInteger().notNull(),
  title: text().notNull(),
  subtitle: text().notNull(),
  tags: text().notNull(),
});

test('binds the FTS query as a single value', () => {
  expect(new SQLiteDialect().sqlToQuery(ftsMatch(documents, '"alpha"*'))).toMatchObject({
    sql: '"documents" MATCH ?',
    params: ['"alpha"*'],
  });
});

test('composes FTS with the Drizzle query builder', () => {
  using client = new sqlite.DatabaseSync(':memory:');
  client.exec("create virtual table documents using fts5(body); insert into documents values ('alphabet'), ('beta');");
  const db = drizzle({ client });

  expect(db.select().from(documents).where(ftsMatch(documents, '"alpha"*')).all()).toEqual([{ body: 'alphabet' }]);
});

test('combines token and JSON membership scores with a window rank', () => {
  using client = new sqlite.DatabaseSync(':memory:');
  client.exec(
    "create table items(id integer, title text, subtitle text, tags text); insert into items values (1, 'alpha beta', 'delta', '[\"owner\"]'), (2, 'alphabet', 'beta', '[]');",
  );
  const db = drizzle({ client });
  const titleAndSubtitle = concatWithSpace(items.title, items.subtitle);
  const hits = sumExpressions(['alpha', 'beta'].map(term => containsSpaceDelimitedTerm(titleAndSubtitle, term)));

  const tier = caseWhen([{ when: jsonEachHasAny(items.tags, ['owner']), result: integer(2n) }], integer(0n)).mapWith(
    Number,
  );

  expect(
    db
      .select({ id: items.id, hits, tier, rank: rowNumber(integer(1n), [desc(hits), items.id]) })
      .from(items)
      .orderBy(items.id)
      .all(),
  ).toEqual([
    { id: 1, hits: 2, tier: 2, rank: 1 },
    { id: 2, hits: 1, tier: 0, rank: 2 },
  ]);

  expect(
    db
      .select({ score: sumExpressions([]) })
      .from(items)
      .where(jsonEachHasAny(items.tags, []))
      .all(),
  ).toEqual([]);
  expect(
    db
      .select({ score: sumExpressions([]) })
      .from(items)
      .limit(1)
      .get(),
  ).toEqual({ score: 0 });
});
