import childProcess from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import url from 'node:url';

import { InternalServerError } from '@tcg/http/exceptions';

import { CardCatalogManifestSchema, cardCatalogSha256, readCardCatalogManifest } from './card-catalog-manifest.ts';
import { writeCatalog } from '../server/scripts/card-catalog-file.ts';
import { fetchChangedCatalogSets } from '../server/scripts/card-catalog-refresh.ts';
import { catalogArchive } from '../server/scripts/catalog-archive.ts';
import { catalogProvider } from '../server/scripts/catalog-client.ts';
import { SQLiteCardCatalog } from '../server/src/persistence/sqlite/card-catalog.ts';

const root = url.fileURLToPath(new URL('../', import.meta.url));
const manifestFile = path.join(root, 'server/card-catalog.json');
const config = path.join(os.homedir(), '.config/tcg');
const manifest = await readCardCatalogManifest();
const state = path.join(config, 'catalog-updates', manifest.version);
const output = path.join(state, 'next.sqlite');
const archiveDirectory = path.join(state, 'archive');

function run(args: readonly string[], capture?: boolean) {
  return childProcess.execFileSync(process.execPath, args, {
    cwd: root,
    encoding: 'utf8',
    stdio: ['ignore', capture ? 'pipe' : 'inherit', 'inherit'],
  });
}

await fs.mkdir(state, { recursive: true, mode: 0o700 });

const ready = await fs.stat(output, { throwIfNoEntry: false });

if (ready == null) {
  const { client, requestLimit } = catalogProvider(process.argv[2]);

  run(['scripts/stage-card-catalog.ts', 'pinned', state]);
  const parent = path.join(state, 'catalog.sqlite');
  const archive = catalogArchive(archiveDirectory);
  const { rows, inventory, requests } = await fetchChangedCatalogSets(parent, client, requestLimit, archive);

  if (inventory.expansions.length === 0) {
    await fs.rename(archiveDirectory, path.join(state, `checked-${crypto.randomUUID()}`));
    console.log(`No new or expanded sets. Checked with ${requests} Scrydex requests.`);
  } else {
    await writeCatalog(output, rows, parent, { scopedInventory: inventory });
    console.log(`Catalog updated across ${inventory.expansions.length} sets with ${requests} Scrydex requests.`);
  }
}

if ((await fs.stat(output, { throwIfNoEntry: false })) != null) {
  using catalog = new SQLiteCardCatalog(output);
  const published = run(['scripts/publish-card-catalog.ts', output, `catalog-${catalog.version}`], true);
  const pin = CardCatalogManifestSchema.parse(JSON.parse(published));

  if (pin.version !== catalog.version || pin.sha256 !== (await cardCatalogSha256(output))) {
    throw new InternalServerError(undefined, { diagnosticMessage: 'Published catalog pin does not match the build' });
  }

  if ((await readCardCatalogManifest()).version !== manifest.version) {
    throw new InternalServerError(undefined, { diagnosticMessage: 'Catalog pin changed during update' });
  }

  const temporary = path.join(path.dirname(manifestFile), `.catalog-pin-${crypto.randomUUID()}.tmp`);

  try {
    await fs.writeFile(temporary, JSON.stringify(pin, null, 2) + '\n');
    await fs.rename(temporary, manifestFile);
  } finally {
    await fs.rm(temporary, { force: true });
  }

  console.log('Updated server/card-catalog.json to the published catalog.');
}
