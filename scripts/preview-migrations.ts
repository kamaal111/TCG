import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import util from 'node:util';

import z from 'zod';

import { InfraFailure } from './infra/errors.ts';
import { inspectRelease } from './release/inspect.ts';
import { previewMigrations, renderPreview, terminalText } from './release/migration-preview.ts';
import { readMigrationCatalog } from '../server/src/db/migration-files.ts';
import { HistorySchema, pendingMigrations } from '../server/src/db/migration-plan.ts';

async function main() {
  let options;

  try {
    options = util.parseArgs({
      allowPositionals: true,
      options: { help: { type: 'boolean' }, sql: { type: 'boolean' }, 'config-dir': { type: 'string' } },
    });
  } catch {
    throw new InfraFailure('Invalid arguments. Use just preview-migrations --help.', 64);
  }

  if (options.values.help) {
    console.log(
      'Usage: just preview-migrations [REVISION] [--config-dir DIRECTORY] [--sql]\nCompare freshly fetched origin/main or a merged revision with live migration history. No build or deployment.',
    );

    return;
  }

  if (options.positionals.length > 1 || options.values['config-dir'] === '') {
    throw new InfraFailure('Supply one optional revision and a nonempty settings directory.', 64);
  }

  const { target, command, host, selected, root } = await inspectRelease(
    options.values['config-dir'],
    options.positionals[0],
  );

  if (host.busy) {
    throw new InfraFailure('The host is busy. Retry after the release finishes.', 1);
  }

  const unavailable =
    'Migration history requires updated deployment tools and a deployed migration image with history support.';

  if (!host.migrationPreview || !host.runtime) {
    throw new InfraFailure(unavailable, 1);
  }

  const output = await command('bash', [path.join(root, 'scripts/deployment-ssh.sh'), 'migration-history']);
  const result = z.object({ protocol: z.literal(1), history: HistorySchema }).safeParse(JSON.parse(output));

  if (!result.success) {
    throw new InfraFailure(unavailable, 1);
  }

  const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-preview-'));

  try {
    const archive = path.join(directory, 'catalog.tar');
    await command('git', ['archive', '--format=tar', '--output', archive, selected, 'server/drizzle']);
    await command('tar', ['-xf', archive, '-C', directory]);
    const catalog = await readMigrationCatalog(path.join(directory, 'server/drizzle'));
    const { preview, sql } = previewMigrations(pendingMigrations(catalog, result.data.history));
    const summary = preview.steps.length ? renderPreview(preview) : 'No pending migrations.';

    if (options.values.sql) {
      console.error(target + '\n' + summary);

      if (sql) {
        console.log(process.stdout.isTTY ? terminalText(sql) : sql);
      }
    } else {
      console.log(target + '\n' + summary);
    }
  } finally {
    await fs.rm(directory, { recursive: true, force: true });
  }
}

try {
  await main();
} catch (error) {
  console.error(
    error instanceof InfraFailure
      ? error.message
      : 'Cannot preview migrations. Check Git, SSH, deployment tools and migration history.',
  );
  process.exitCode = error instanceof InfraFailure ? error.exitCode : 1;
}
