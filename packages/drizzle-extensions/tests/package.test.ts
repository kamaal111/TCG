import childProcess from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

import { z } from 'zod';

const PackedManifestSchema = z.object({
  dependencies: z.never().optional(),
  peerDependencies: z.strictObject({ 'drizzle-orm': z.string() }),
  devDependencies: z.object({ '@types/node': z.string(), typescript: z.string() }),
  exports: z.strictObject({
    './postgres': z.strictObject({ types: z.literal('./dist/postgres.d.ts'), import: z.literal('./dist/postgres.js') }),
    './sqlite': z.strictObject({ types: z.literal('./dist/sqlite.d.ts'), import: z.literal('./dist/sqlite.js') }),
  }),
});

test('packs compiled exports that an isolated TypeScript consumer can type-check and run natively', async () => {
  await using directory = await fs.mkdtempDisposable(path.join(os.tmpdir(), 'drizzle-extensions-'));
  const tarballName = 'drizzle-extensions.tgz';
  const tarball = path.join(directory.path, tarballName);
  childProcess.execFileSync('pnpm', ['pack', '--out', tarball], { stdio: 'inherit' });

  const packedManifest = childProcess.execFileSync('tar', ['-xOf', tarball, 'package/package.json'], {
    encoding: 'utf8',
  });

  expect(packedManifest).not.toMatch(/(?:workspace|catalog):/);
  const { peerDependencies, devDependencies } = PackedManifestSchema.parse(JSON.parse(packedManifest));

  const manifest = {
    name: 'consumer',
    private: true,
    type: 'module',
    dependencies: { ...peerDependencies, 'drizzle-extensions': `file:./${tarballName}` },
    devDependencies,
  };

  await fs.writeFile(path.join(directory.path, 'package.json'), JSON.stringify(manifest));

  const fixture = new URL('./fixtures/consumer.ts', import.meta.url);
  await fs.copyFile(fixture, path.join(directory.path, 'consumer.ts'));
  const options = { cwd: directory.path, stdio: 'inherit' } as const;

  childProcess.execFileSync('pnpm', ['install', '--ignore-scripts', '--strict-peer-dependencies'], options);
  childProcess.execFileSync(
    'pnpm',
    [
      'exec',
      'tsc',
      '--strict',
      '--skipLibCheck',
      '--module',
      'NodeNext',
      '--target',
      'ES2022',
      '--types',
      'node',
      '--noEmit',
      'consumer.ts',
    ],
    options,
  );

  const output = childProcess.execFileSync(process.execPath, ['consumer.ts'], {
    cwd: directory.path,
    encoding: 'utf8',
  });

  expect(JSON.parse(output)).toEqual({
    postgres: {
      ids: [['p1']],
      fallback: ['none'],
      resolved: expect.stringMatching(/\/dist\/postgres\.js$/),
    },
    sqlite: {
      search: ['"alpha"*'],
      fallback: ['none'],
      resolved: expect.stringMatching(/\/dist\/sqlite\.js$/),
    },
  });
}, 60_000);
