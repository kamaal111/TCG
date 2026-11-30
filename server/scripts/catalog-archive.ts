import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';

import { sha256Hex } from '@tcg/crypto/sha256';
import { InternalServerError } from '@tcg/http/exceptions';
import {
  SCRYDEX_CATALOG_COLLECTION_MAP,
  ScrydexExpansionRecordSchema,
  ScrydexRawCardSchema,
  type ScrydexCatalogCollection,
  type ScrydexClient,
  type ScrydexGame,
} from '@tcg/scrydex';
import { z } from 'zod';

import type { CatalogPageCheckpoint } from './catalog-pages.ts';

const ArchivePageSchema = z.object({
  cards: z.array(z.unknown()),
  catalogTotal: z.int().positive(),
  providerResultCount: z.int().nonnegative(),
  hasMore: z.boolean(),
  rejectedCount: z.int().nonnegative(),
});

export function catalogArchive(root: string) {
  const requestDirectory = path.join(root, 'requests-v1');
  let nextRequest = 1;

  async function reserve(budget: number) {
    await fs.mkdir(requestDirectory, { recursive: true, mode: 0o700 });

    while (nextRequest <= budget) {
      const slot = path.join(requestDirectory, String(nextRequest));
      nextRequest += 1;

      try {
        await fs.writeFile(slot, '', { flag: 'wx', mode: 0o600 });

        return;
      } catch (error) {
        if (!(error instanceof Error && 'code' in error && error.code === 'EEXIST')) {
          throw error;
        }
      }
    }

    throw new InternalServerError(undefined, { diagnosticMessage: 'Catalog archive request budget exhausted' });
  }

  function scope(game: ScrydexGame, collection: ScrydexCatalogCollection, query?: string): CatalogPageCheckpoint {
    const scopeKey = query != null ? sha256Hex(query) : 'all';
    const directory = path.join(root, 'full-metadata-v1', game, collection, scopeKey);

    const recordSchema =
      collection === SCRYDEX_CATALOG_COLLECTION_MAP.EXPANSIONS ? ScrydexExpansionRecordSchema : ScrydexRawCardSchema;

    return {
      reserve,
      async read(page) {
        let data: string;

        try {
          data = await fs.readFile(path.join(directory, String(page) + '.json'), 'utf8');
        } catch (error) {
          if (error instanceof Error && 'code' in error && error.code === 'ENOENT') {
            return undefined;
          }

          throw error;
        }

        const result = ArchivePageSchema.parse(JSON.parse(data));

        return { ...result, cards: result.cards.map(record => recordSchema.parse(record)) };
      },
      async save(page, result) {
        await fs.mkdir(directory, { recursive: true, mode: 0o700 });
        const temporary = path.join(directory, crypto.randomUUID() + '.tmp');

        try {
          await fs.writeFile(temporary, JSON.stringify(result), { flag: 'wx', mode: 0o600 });
          await fs.link(temporary, path.join(directory, String(page) + '.json'));
        } finally {
          await fs.rm(temporary, { force: true });
        }
      },
    };
  }

  return { scope };
}

export type CatalogArchive = ReturnType<typeof catalogArchive>;

export function setCatalogRequest(
  client: ScrydexClient,
  game: ScrydexGame,
  collection: ScrydexCatalogCollection,
  query: string | undefined,
  archive: CatalogArchive | undefined,
) {
  const request = (page: number) => {
    return archive == null
      ? client.listSetCatalog(game, collection, page, query)
      : client.listFullCatalog(game, collection, page, query);
  };

  return { request, checkpoint: archive?.scope(game, collection, query) };
}
