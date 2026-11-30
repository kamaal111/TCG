import { InternalServerError } from '@tcg/http/exceptions';
import { SCRYDEX_FIRST_PAGE, type ScrydexClient, type ScrydexRawCard, type ScrydexSearchResult } from '@tcg/scrydex';
import { z } from 'zod';

const CatalogRecordIdSchema = z.string().trim().nonempty();

export interface CatalogPageCheckpoint {
  read(page: number): Promise<ScrydexSearchResult | undefined>;
  reserve(budget: number): Promise<void>;
  save(page: number, result: ScrydexSearchResult): Promise<void>;
}

type RequestPage = (page: number) => ReturnType<ScrydexClient['listCatalog']>;

export function catalogPages(budget: number) {
  let requests = 0;

  async function requestPage(request: RequestPage, page: number, checkpoint?: CatalogPageCheckpoint) {
    if (requests >= budget) {
      throw new InternalServerError(undefined, {
        diagnosticMessage:
          checkpoint != null && budget === 0
            ? 'Catalog archive is missing a page. Supply a request limit to fetch missing pages.'
            : 'Catalog request budget exhausted',
      });
    }

    await checkpoint?.reserve(budget);
    requests += 1;
    const result = await request(page);

    if (result.isErr()) {
      throw new InternalServerError(undefined, { diagnosticMessage: result.error.message });
    }

    return result.value;
  }

  async function forEachPage(
    request: RequestPage,
    visit: (records: readonly ScrydexRawCard[]) => void,
    checkpoint?: CatalogPageCheckpoint,
  ) {
    const seen = new Set<string>();
    let total: number | undefined;

    for (let page = SCRYDEX_FIRST_PAGE; ; page += 1) {
      const saved = await checkpoint?.read(page);
      const result = saved ?? (await requestPage(request, page, checkpoint));
      const { catalogTotal, rejectedCount, cards: records, hasMore } = result;

      total ??= catalogTotal;

      if (catalogTotal == null || catalogTotal !== total || records.length === 0 || rejectedCount !== 0) {
        throw new InternalServerError(undefined, { diagnosticMessage: 'Incomplete scoped catalog response' });
      }

      for (const record of records) {
        const id = CatalogRecordIdSchema.parse(record.id);

        if (seen.has(id)) {
          throw new InternalServerError(undefined, { diagnosticMessage: 'Duplicate ID in scoped catalog response' });
        }

        seen.add(id);
      }

      if (hasMore ? seen.size >= catalogTotal : seen.size !== catalogTotal) {
        throw new InternalServerError(undefined, {
          diagnosticMessage: 'Scoped catalog count does not match the response pages',
        });
      }

      if (saved == null) {
        await checkpoint?.save(page, result);
      }

      visit(records);

      if (!hasMore) {
        return;
      }
    }
  }

  async function fetchScope(request: RequestPage, checkpoint?: CatalogPageCheckpoint) {
    const collected: ScrydexRawCard[] = [];

    await forEachPage(
      request,
      records => {
        collected.push(...records);
      },
      checkpoint,
    );

    return collected;
  }

  return {
    fetchScope,
    forEachPage,
    get requests() {
      return requests;
    },
  };
}
