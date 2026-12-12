import path from 'node:path';

import z from 'zod';

import { withDeploymentDatabase } from './deployment-database.ts';
import { migrationFailure, readMigrationCatalog } from '../src/db/migration-files.ts';
import { HistorySchema, pendingMigrations, migrationFingerprint } from '../src/db/migration-plan.ts';

// This operation never creates or updates the migration ledger.
try {
  const connectionString = z.string().nonempty().parse(process.env.DATABASE_URL);
  const catalog = await readMigrationCatalog(path.resolve('drizzle'));

  const status = await withDeploymentDatabase(connectionString, async client => {
    await client.query('BEGIN READ ONLY');
    const table = await client.query("SELECT to_regclass('drizzle.__drizzle_migrations') AS name");
    const exists = z.array(z.object({ name: z.string().nullable() })).parse(table.rows)[0]?.name != null;

    const history = exists
      ? HistorySchema.parse(
          (await client.query('SELECT to_jsonb(m) AS entry FROM drizzle.__drizzle_migrations m ORDER BY id')).rows.map(
            row => z.object({ entry: z.unknown() }).parse(row).entry,
          ),
        )
      : [];

    if (process.argv.includes('--history')) {
      return { protocol: 1, history };
    }

    const steps = pendingMigrations(catalog, history);
    const pending = steps.length;

    const preview =
      process.argv.includes('--preview') && pending
        ? { preview: { fingerprint: migrationFingerprint(steps), steps } }
        : {};

    return { protocol: 1, status: pending ? 'pending' : 'ready', pending, ...preview };
  });

  if (process.argv.includes('--json')) {
    console.log(JSON.stringify(status));
  } else if ('status' in status && status.status === 'ready') {
    console.log('Required database migrations are applied.');
  } else {
    migrationFailure('Migrations are pending.');
  }
} catch {
  console.error(
    'Migration readiness check failed. Verify database connectivity and migration history before retrying.',
  );
  process.exitCode = 1;
}
