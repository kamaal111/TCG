import fs from 'node:fs/promises';
import path from 'node:path';
import url from 'node:url';

import { z } from 'zod';

import { imports } from './imports.ts';

const SOURCE_ROOT = url.fileURLToPath(new URL('../../', import.meta.url));

function forbiddenLayer(file: string, target: string) {
  if (target.startsWith('@tcg/')) {
    return undefined;
  }

  const application = /(?:^|\/)(?:application|domain)\//.test(file) || /\/(?:service|operation)\.ts$/.test(file);
  const http = /^hono(?:\/|$)|^@hono\/|^context\.ts$|\/(?:routes|http)\//.test(target);

  if (application && http) {
    return 'Inject the required capabilities from context.ts';
  }

  if (file.includes('/domain/') && /\/(?:application|service\.ts|repository\.ts)/.test(target)) {
    return 'Pass domain values into the policy';
  }

  if (
    file !== 'context.ts' &&
    file.split('/')[0] !== target.split('/')[0] &&
    /\/(?:application|routes|http)\//.test(target)
  ) {
    return 'Use the public feature contract';
  }

  return undefined;
}

const PERSISTENCE_PROVIDER = /^persistence\/(?:postgres|sqlite)\//;

async function boundaryViolations(): Promise<string[]> {
  const files = await fs.readdir(SOURCE_ROOT, { recursive: true });
  const violations: string[] = [];

  for (const file of files.filter(
    file => file.endsWith('.ts') && !file.includes('tests/') && !file.endsWith('.test.ts'),
  )) {
    const source = await fs.readFile(path.join(SOURCE_ROOT, file), 'utf8');

    const provider = PERSISTENCE_PROVIDER.test(file) || file.startsWith('db/') || file === 'storage/s3-client.ts';

    const runtime = file.startsWith('runtime/node/');

    for (const dependency of imports(source)) {
      const target = dependency.startsWith('.')
        ? path.relative(SOURCE_ROOT, path.resolve(SOURCE_ROOT, path.dirname(file), dependency))
        : dependency;

      const layer = forbiddenLayer(file, target);

      if (layer != null) {
        violations.push(file + ' imports ' + dependency + '. ' + layer);
      }

      const databaseDependency =
        /^(drizzle-orm|pg)(\/|$)/.test(target) ||
        target === 'node:sqlite' ||
        target.startsWith('db/') ||
        PERSISTENCE_PROVIDER.test(target);

      if (!provider && !runtime && databaseDependency) {
        violations.push(`${file} imports provider ${dependency}`);
      }

      if (PERSISTENCE_PROVIDER.test(file) && (/^hono(\/|$)/.test(target) || target === 'context.ts')) {
        violations.push(`${file} imports HTTP boundary ${dependency}`);
      }

      if (!runtime && target === '@hono/node-server') {
        violations.push(`${file} imports Node serving`);
      }

      if (!runtime && file !== 'env.ts' && file !== 'index.ts' && target === 'env.ts') {
        violations.push(`${file} imports process configuration`);
      }
    }

    if (!runtime && file !== 'env.ts' && /process\.(on|exit|env)\b/.test(source)) {
      violations.push(`${file} uses process lifecycle or environment`);
    }
  }

  return violations;
}

test('application and domain modules cannot import persistence providers or Node lifecycle', async () => {
  expect(await boundaryViolations()).toEqual([]);
});

test.each([
  ['cards/application/list.ts', 'context.ts', true],
  ['sets/service.ts', 'hono', true],
  ['wishlist/domain/rule.ts', 'wishlist/repository.ts', true],
  ['cards/routes/list.ts', 'wishlist/application/list.ts', true],
  ['cards/routes/list.ts', 'cards/application/list.ts', false],
  ['forex/service.ts', 'forex/repository.ts', false],
] as const)('layer access from %s to %s', (file, target, forbidden) => {
  expect(forbiddenLayer(file, target) != null).toBe(forbidden);
});

const packageSchema = z.object({
  name: z.string(),
  exports: z.union([
    z.string().transform(() => ['.']),
    z.record(z.string(), z.unknown()).transform(value => Object.keys(value)),
  ]),
  dependencies: z.record(z.string(), z.string()).optional(),
});

test('workspace sources use declared exports and keep a cycle-free package graph', async () => {
  const root = path.resolve(SOURCE_ROOT, '../../packages');
  const folders = await fs.readdir(root, { withFileTypes: true });

  const packages = folders
    .filter(entry => entry.isDirectory() && !entry.name.startsWith('.') && entry.name !== 'node_modules')
    .map(entry => entry.name);

  const names = new Map<string, string>();
  const graph = new Map<string, Set<string>>();
  const publicNames = new Set<string>();

  for (const folder of packages) {
    const contents = await fs.readFile(path.join(root, folder, 'package.json'), 'utf8');
    const manifest = packageSchema.parse(JSON.parse(contents));
    const name = manifest.name;
    names.set(folder, name);
    const keys = manifest.exports;

    for (const key of keys) {
      publicNames.add(name + key.slice(1));
    }

    graph.set(name, new Set(Object.keys(manifest.dependencies ?? {}).filter(dep => dep.startsWith('@tcg/'))));
  }

  expect(graph.size).toBe(packages.length);

  for (const folder of packages) {
    const directory = path.join(root, folder);
    const files = await fs.readdir(path.join(directory, 'src'), { recursive: true });

    for (const file of files.filter(item => item.endsWith('.ts'))) {
      const source = path.join(directory, 'src', file);
      const contents = await fs.readFile(source, 'utf8');

      for (const dependency of imports(contents)) {
        if (dependency.startsWith('.')) {
          const resolved = path.resolve(path.dirname(source), dependency);
          assert(resolved.startsWith(directory + path.sep), source + ' imports ' + dependency);
        } else if (dependency.startsWith('@tcg/')) {
          assert(publicNames.has(dependency), source + ' imports private path ' + dependency);
          const owner = dependency.split('/').slice(0, 2).join('/');
          assert(graph.get(names.get(folder) ?? '')?.has(owner), source + ' must declare ' + owner);
        }
      }
    }
  }

  const visited = new Set<string>();

  function check(name: string, ancestors: readonly string[]): void {
    assert(!ancestors.includes(name), 'Dependency cycle through ' + name);

    if (visited.has(name)) {
      return;
    }

    visited.add(name);

    for (const next of graph.get(name) ?? []) {
      check(next, [...ancestors, name]);
    }
  }

  for (const name of graph.keys()) {
    check(name, []);
  }
});
