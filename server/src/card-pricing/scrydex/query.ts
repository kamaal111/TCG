import { SCRYDEX_SEARCH_PAGE_SIZE } from '@tcg/scrydex';

const MAX_ENCODED_SCRYDEX_QUERY_LENGTH = 3500;

export function buildScrydexIdBatches(providerIds: readonly string[]) {
  const batches: { query: string; ids: ReadonlySet<string> }[] = [];
  let query = '';
  let ids = new Set<string>();

  for (const id of providerIds) {
    const clause = `!id:${id}`;
    const combined = query.length > 0 ? `${query} OR ${clause}` : clause;

    if (
      ids.size === SCRYDEX_SEARCH_PAGE_SIZE ||
      new URLSearchParams({ q: combined }).toString().length > MAX_ENCODED_SCRYDEX_QUERY_LENGTH
    ) {
      if (new URLSearchParams({ q: clause }).toString().length > MAX_ENCODED_SCRYDEX_QUERY_LENGTH) {
        return undefined;
      }

      batches.push({ query, ids });
      query = clause;
      ids = new Set([id]);
    } else {
      query = combined;
      ids.add(id);
    }
  }

  if (ids.size > 0) {
    batches.push({ query, ids });
  }

  return batches;
}
