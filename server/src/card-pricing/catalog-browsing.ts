import { InvalidValidation } from '@tcg/http/exceptions';

import { buildCatalogQuery } from './catalog-query.ts';
import type { CatalogPrintingDetails } from './catalog.ts';
import { PricingCatalogUnavailable } from './exceptions.ts';
import { normalizeCardLanguages } from './languages.ts';
import type { CatalogPrintingReference, PricedCardResponse } from './schemas/responses.ts';
import {
  CARD_GAME_MAP,
  PRICING_SEARCH_MODE_MAP,
  PRICING_SOURCES,
  type CardGame,
  type PricingSearchOptions,
} from './types.ts';
import { catalogPrintingUUID, printingKey } from './utils/printing-key.ts';
import { splitScrydexPricingId, variantGroupKey } from './utils/variant-identity.ts';
import { proxyURLForOriginURL } from '../card-images/keys.ts';
import type { HonoContext } from '../context.ts';

interface CatalogPageRequest {
  game: CardGame;
  query: string;
  options: PricingSearchOptions;
  offset: number;
  requestedGeneration?: string;
}

export function searchCatalogPage(
  c: HonoContext,
  { game, query, options, offset, requestedGeneration }: CatalogPageRequest,
) {
  const catalog = c.get('cardCatalog');
  const needsIllustrators = game === CARD_GAME_MAP.POKEMON && options.searchBy !== PRICING_SEARCH_MODE_MAP.CARD;

  if (catalog == null || (needsIllustrators && !catalog.supportsIllustratorSearch)) {
    throw new PricingCatalogUnavailable(c);
  }

  const generation = catalog.version;

  if (requestedGeneration != null && requestedGeneration !== generation) {
    throw new InvalidValidation(c, [{ path: ['cursor'], message: 'Search cursor has expired. Search again.' }]);
  }

  const languages = normalizeCardLanguages(game, options.languages);

  const page = catalog.search({
    game,
    query: buildCatalogQuery(game, query),
    searchBy: options.searchBy,
    languages,
    rarities: options.rarities,
    offset,
  });

  return { catalog, page, generation, languages };
}

export function lookupCatalogPrinting(c: HonoContext, reference: CatalogPrintingReference) {
  return c
    .get('cardCatalog')
    ?.printingDetails(reference.game, [reference.pricing_id])
    .find(printing => printing.setKey === reference.set_id);
}

export function catalogPrintingIdentity(game: CardGame, pricingCardId: string) {
  return { game, pricingCardId, pricingSource: PRICING_SOURCES.SCRYDEX_REAL };
}

export function serializeCatalogCard(
  game: CardGame,
  printing: CatalogPrintingDetails,
  baseURL: string,
): PricedCardResponse {
  const key = printingKey(catalogPrintingIdentity(game, printing.pricingId));

  return {
    id: catalogPrintingUUID(key),
    printing_key: key,
    catalog_printing: { game, pricing_id: printing.pricingId, set_id: printing.setKey },
    game,
    name: printing.name,
    set_name: printing.setName ?? undefined,
    card_number: printing.cardNumber,
    illustrator: printing.illustrator ?? undefined,
    rarity: printing.rarity ?? undefined,
    variant_name: splitScrydexPricingId(printing.pricingId).variantName,
    variant_group_key: variantGroupKey(game, printing.pricingId, printing.cardNumber),
    image_url: printing.image != null ? proxyURLForOriginURL(printing.image, baseURL) : undefined,
  };
}
