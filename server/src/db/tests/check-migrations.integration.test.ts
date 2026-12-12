import childProcess from 'node:child_process';
import url from 'node:url';
import util from 'node:util';

import { z } from 'zod';

import { migrationFixture } from './migration-fixture.ts';
import { migrateDatabase } from '../migrate.ts';
import { squashMigrations } from '../migration-files.ts';

const execute = util.promisify(childProcess.execFile);
const script = url.fileURLToPath(new URL('../../../scripts/check-migrations.ts', import.meta.url));

function check(root: string, connectionString: string, args: string[]) {
  return execute(process.execPath, [script, ...args], {
    cwd: root,
    env: { ...process.env, DATABASE_URL: connectionString },
  });
}

test('an empty database reports pending migrations without creating the ledger', async t => {
  const fixture = await migrationFixture(t);
  const database = await fixture.database(0);
  const before = (await database.db.$client.query("SELECT to_regclass('drizzle.__drizzle_migrations') AS name")).rows;
  const result = await check(fixture.root, database.connectionString, ['--json']);
  expect(JSON.parse(result.stdout)).toEqual({ protocol: 1, status: 'pending', pending: 4 });
  expect((await database.db.$client.query("SELECT to_regclass('drizzle.__drizzle_migrations') AS name")).rows).toEqual(
    before,
  );
});

test('partial legacy history and squash compatibility are inspected without changing data or history', async t => {
  const fixture = await migrationFixture(t);
  const database = await fixture.database(2);
  await database.db.$client.query('ALTER TABLE drizzle.__drizzle_migrations DROP COLUMN name, DROP COLUMN applied_at');
  await squashMigrations({
    folder: fixture.folder,
    first: z.string().parse(fixture.names[0]),
    last: z.string().parse(fixture.names[3]),
  });
  const before = (await database.db.$client.query('SELECT * FROM drizzle.__drizzle_migrations ORDER BY id')).rows;
  const result = await check(fixture.root, database.connectionString, ['--json']);
  expect(JSON.parse(result.stdout)).toEqual({ protocol: 1, status: 'pending', pending: 3 });
  expect((await database.db.$client.query('SELECT * FROM drizzle.__drizzle_migrations ORDER BY id')).rows).toEqual(
    before,
  );
  expect((await database.db.$client.query('SELECT * FROM migration_probe')).rows).toEqual([{ id: 1, value: 10 }]);
});

test('a migrated database reports ready in JSON and preserves the plain-text readiness contract', async t => {
  const fixture = await migrationFixture(t);
  const database = await fixture.database(4);
  expect(JSON.parse((await check(fixture.root, database.connectionString, ['--json'])).stdout)).toEqual({
    protocol: 1,
    status: 'ready',
    pending: 0,
  });
  expect((await check(fixture.root, database.connectionString, [])).stdout.trim()).toBe(
    'Required database migrations are applied.',
  );
});

test('corrupted history fails without presenting migrations as safe to run', async t => {
  const fixture = await migrationFixture(t);
  const database = await fixture.database(2);
  await database.db.$client.query("UPDATE drizzle.__drizzle_migrations SET hash = 'changed'");
  await expect(check(fixture.root, database.connectionString, ['--json'])).rejects.toMatchObject({
    code: 1,
    stdout: '',
  });
  expect((await database.db.$client.query('SELECT * FROM migration_probe')).rows).toEqual([{ id: 1, value: 10 }]);
});

test('unreachable database errors fail without printing the private connection URL', async t => {
  const fixture = await migrationFixture(t);
  await expect(
    check(fixture.root, 'postgres://private-user:private-password@127.0.0.1:1/private-db', ['--json']),
  ).rejects.toMatchObject({
    code: 1,
    stdout: '',
    stderr: 'Migration readiness check failed. Verify database connectivity and migration history before retrying.\n',
  });
});

test('preview and history are read-only and only the approved plan may execute', async t => {
  const fixture = await migrationFixture(t);
  const database = await fixture.database(0);

  // The fixture initializes an empty ledger even with zero migrations.
  await database.db.$client.query('DROP TABLE drizzle.__drizzle_migrations');

  const inspect = async (flag: string) => {
    return JSON.parse((await check(fixture.root, database.connectionString, ['--json', flag])).stdout);
  };

  const { preview } = await inspect('--preview');
  expect(preview.steps.map((step: { name: string }) => step.name)).toEqual(fixture.names);
  expect(await inspect('--history')).toEqual({ protocol: 1, history: [] });
  const options = { folder: fixture.folder, connectionString: database.connectionString };
  await expect(migrateDatabase({ ...options, expectedPlan: 'a'.repeat(64) })).rejects.toThrow('changed after approval');
  expect((await database.db.$client.query("SELECT to_regclass('drizzle.__drizzle_migrations') AS name")).rows).toEqual([
    { name: null },
  ]);
  await migrateDatabase({ ...options, expectedPlan: preview.fingerprint });
  expect((await inspect('--history')).history).toHaveLength(4);
  expect(await inspect('--preview')).toEqual({ protocol: 1, status: 'ready', pending: 0 });
});
