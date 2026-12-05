import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import url from 'node:url';

import '../server/src/card-search/rules.ts';

const root = url.fileURLToPath(new URL('../', import.meta.url));
const canonical = path.join(root, 'config/card-search-rules.json');

assert(fs.lstatSync(canonical).isFile(), 'The shared card-search config must be a regular file.');

for (const consumer of [
  'server/src/card-search/card-search-rules.json',
  'app/Modules/TCGClient/Sources/TCGClient/Search/card-search-rules.json',
]) {
  const link = path.join(root, consumer);

  assert(fs.lstatSync(link).isSymbolicLink(), `${consumer} must be a symlink.`);
  assert(!path.isAbsolute(fs.readlinkSync(link)), `${consumer} must use a relative target.`);
  assert.equal(fs.realpathSync(link), fs.realpathSync(canonical), `${consumer} must resolve to the shared config.`);
}
