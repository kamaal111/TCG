import { anyOf, caseOn } from 'drizzle-extensions/postgres';
import { caseWhen, ftsMatch } from 'drizzle-extensions/sqlite';
import type { SQL } from 'drizzle-orm';
import { PgDialect, pgTable, text } from 'drizzle-orm/pg-core';
import { SQLiteDialect, sqliteTable } from 'drizzle-orm/sqlite-core';

const products = pgTable('products', { id: text('id').notNull() });
const documents = sqliteTable('documents', {});
const ids: SQL<boolean> = anyOf(products.id, ['p1'], 'text');
const search: SQL<boolean> = ftsMatch(documents, '"alpha"*');

const postgres = new PgDialect();
const sqlite = new SQLiteDialect();

const result = {
  postgres: {
    ids: postgres.sqlToQuery(ids).params,
    fallback: postgres.sqlToQuery(caseOn(products.id, [], 'none')).params,
    resolved: import.meta.resolve('drizzle-extensions/postgres'),
  },
  sqlite: {
    search: sqlite.sqlToQuery(search).params,
    fallback: sqlite.sqlToQuery(caseWhen([], 'none')).params,
    resolved: import.meta.resolve('drizzle-extensions/sqlite'),
  },
};

console.log(JSON.stringify(result));
