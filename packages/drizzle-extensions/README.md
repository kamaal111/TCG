# Drizzle Extensions

Composable PostgreSQL and SQLite expressions for Drizzle ORM. The functions return Drizzle SQL fragments that fit into `select`, `where`, `orderBy`, and write queries. The caller supplies the schema, connection, and transaction.

## Install

Version 0.1 supports `drizzle-orm@1.0.0-rc.4`. Install the tarball into an ESM project.

```sh
npm install drizzle-orm@1.0.0-rc.4 ./drizzle-extensions-0.1.0.tgz
```

Build the tarball from the workspace with `pnpm --filter drizzle-extensions pack`. pnpm resolves the workspace catalog versions in the tarball manifest and includes compiled JavaScript and TypeScript declarations. The resulting archive can be installed from any ESM project with the matching Drizzle peer.

## PostgreSQL

```ts
import { pgTable, text } from 'drizzle-orm/pg-core';
import { anyOf, descNullsLast } from 'drizzle-extensions/postgres';

const products = pgTable('products', { id: text('id').notNull(), name: text('name') });

const rows = await db
  .select()
  .from(products)
  .where(anyOf(products.id, ['p1', 'p2'], 'text'))
  .orderBy(descNullsLast(products.name));
```

`anyOf` binds a single array parameter, including for an empty list. `compareRows` accepts equally sized tuples in database ordering. Use `cast` with a supported type when the database needs an explicit conversion. `jsonbToTextRecordset` binds a JSON array of records with scalar values and suggests known record keys when you enter column names. You can also declare columns that PostgreSQL fills with null when a record lacks the key. Supply schema-owned names for identifier arguments.

Call `setLocalConfig`, `advisoryTransactionLock`, and `tryAdvisoryTransactionLock` through the active PostgreSQL transaction. The lock helpers hash the provided key with PostgreSQL's `hashtextextended` and seed `0`. The try-lock query returns one boolean column named `acquired`.

## SQLite

```ts
import { sqliteTable, text } from 'drizzle-orm/sqlite-core';
import { ftsMatch } from 'drizzle-extensions/sqlite';

const documents = sqliteTable('documents', { body: text('body').notNull() });
const rows = db.select().from(documents).where(ftsMatch(documents, '"alpha"*')).all();
```

The table in this example is an existing FTS virtual table. `ftsMatch` binds the query as a parameter. SQLite interprets the parameter using FTS query syntax. `containsSpaceDelimitedTerm` matches a whole term in space-delimited text, and `jsonEachHasAny` checks JSON array membership.

The helpers that accept a result type parameter, such as `cast` and `scalarSubquery`, describe the expected driver value for TypeScript callers. Use Drizzle's `.mapWith(...)` when the driver value needs conversion.
