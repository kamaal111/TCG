import { compactMap } from '@kamaalio/kamaal/arrays';
import { InvalidValidation } from '@tcg/http/exceptions';

import type { HonoContext } from '../../context.ts';
import { serializePage } from '../../schemas/pagination.ts';
import { searchCatalogPage, serializeCatalogCard } from '../catalog-browsing.ts';
import { PricingCatalogUnavailable } from '../exceptions.ts';
import { pricingSearchOptions, type PricingSearchQuery } from '../schemas/params.ts';
import { PRICING_SEARCH_MODE_MAP } from '../types.ts';
import { CATALOG_SEARCH_CURSOR_VERSION, encodeCatalogSearchCursor } from '../utils/pagination.ts';
import { queryKey } from '../utils/query.ts';

export async function searchWithoutPrices(c: HonoContext, input: PricingSearchQuery) {
  const { cursor, game, query, search_by } = input;
  const options = pricingSearchOptions(input);

  if (cursor != null && cursor.version !== CATALOG_SEARCH_CURSOR_VERSION) {
    throw new InvalidValidation(c, [{ path: ['cursor'], message: 'Search cursor has expired. Search again.' }]);
  }

  const { catalog, page, generation, languages } = searchCatalogPage(c, {
    game,
    query,
    options,
    offset: cursor?.offset ?? 0,
    requestedGeneration: cursor?.generation,
  });

  const ids = page.printings.map(printing => printing.pricingId);
  const details = Map.groupBy(catalog.printingDetails(game, ids), printing => printing.pricingId);

  const ordered = page.printings.map(match => {
    const printing = details.get(match.pricingId)?.find(entry => entry.setKey === match.setKey);

    if (printing == null) {
      throw new PricingCatalogUnavailable(c);
    }

    return printing;
  });

  const baseURL = c.get('config').PUBLIC_BASE_URL;

  const cards = ordered.map(printing => {
    const sets = compactMap(details.get(printing.pricingId) ?? [], membership => {
      return membership.setName != null ? { id: membership.setKey, name: membership.setName } : undefined;
    });

    return { ...serializeCatalogCard(game, printing, baseURL), catalog_sets: sets };
  });

  const [saved, ownership] = await Promise.all([
    c.get('wishlistRepository').savedPrintingKeys(compactMap(cards, card => card.printing_key)),
    c.get('cardRepository').listCatalogPrintingOwnership(game, ids),
    c.get('cardImageService').registerOrigins(compactMap(ordered, printing => printing.image ?? undefined)),
  ]);

  const entries = cards.map(card => {
    const id = card.catalog_printing?.pricing_id;

    return {
      ...card,
      is_wishlisted: card.printing_key != null && saved.has(card.printing_key),
      owned_condition_quantities: id != null ? (ownership.get(id) ?? []) : [],
    };
  });

  const next =
    page.nextOffset != null
      ? encodeCatalogSearchCursor(queryKey(game, query, options), generation, page.nextOffset)
      : null;

  const rarities =
    cursor == null && search_by !== PRICING_SEARCH_MODE_MAP.ILLUSTRATOR
      ? catalog.availableRarities(game, languages).slice()
      : undefined;

  return { ...serializePage(entries, next), available_rarities: rarities };
}
