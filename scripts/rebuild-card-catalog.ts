import fs from 'node:fs/promises';
import path from 'node:path';

import { InternalServerError } from '@tcg/http/exceptions';
import { z } from 'zod';

import { writeCatalog } from '../server/scripts/card-catalog-file.ts';
import { catalogArchive } from '../server/scripts/catalog-archive.ts';
import { catalogProvider } from '../server/scripts/catalog-client.ts';
import { fetchSetInventory } from '../server/scripts/set-catalog-refresh.ts';

const directory = z.string().nonempty().parse(process.argv[2]);
const output = path.join(directory, 'catalog.sqlite');

if ((await fs.stat(output, { throwIfNoEntry: false })) != null) {
  throw new InternalServerError(undefined, { diagnosticMessage: 'Move the existing catalog before rebuilding' });
}

const { client, requestLimit } = catalogProvider(process.argv[3]);

const { inventory, searchPrintings, requests, numberless, coverage } = await fetchSetInventory(
  client,
  requestLimit,
  catalogArchive(directory),
);

await writeCatalog(output, searchPrintings, undefined, inventory);

console.log(`Wrote ${output} with ${requests} Scrydex requests. Cards without collector numbers: ${numberless}.`);

for (const { game, cards, printings, rarity, illustrator } of coverage) {
  console.log(
    `${game}: ${cards} provider cards, ${printings} search rows, ${rarity} with rarity, ${illustrator} with illustrator.`,
  );
}
