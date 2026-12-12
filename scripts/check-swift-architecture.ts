import childProcess from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

import z from 'zod';

import { forbidden } from './swift-dependencies.ts';

const reference = z.tuple([z.string()]).rest(z.unknown());

const dependency = z.union([
  z.object({ byName: reference }).transform(value => value.byName[0]),
  z.object({ target: reference }).transform(value => value.target[0]),
  z.object({ product: reference }).transform(value => value.product[0]),
]);

const manifest = z.object({
  targets: z.array(z.object({ name: z.string(), type: z.string(), dependencies: z.array(dependency) })),
});

const root = 'app/Modules';
const failures: string[] = [];

for (const folder of fs.readdirSync(root)) {
  const directory = path.join(root, folder);

  if (!fs.existsSync(path.join(directory, 'Package.swift'))) {
    continue;
  }

  const output = childProcess.execFileSync('swift', ['package', '--package-path', directory, 'dump-package'], {
    encoding: 'utf8',
  });

  const parsed = manifest.parse(JSON.parse(output));

  for (const target of parsed.targets) {
    if (target.type !== 'regular') {
      continue;
    }

    for (const name of target.dependencies) {
      if (forbidden(target.name, name)) {
        failures.push(directory + '/Package.swift: ' + target.name + ' cannot depend on ' + name);
      }
    }
  }
}

if (failures.length > 0) {
  console.error(failures.join('\n'));
  console.error('See docs/architecture/swift.md for the allowed dependency direction.');
  process.exitCode = 1;
}
