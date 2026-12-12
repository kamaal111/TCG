import { ScrydexRawCardSchema } from '@tcg/scrydex';

import type { CardPriceRow } from '../repository.ts';
import type { NormalizedPricing } from '../types.ts';
import { normalizeScrydexLookup } from './normalize.ts';
import { SCRYDEX_PRICING_SOURCES, splitScrydexPricingId } from './printing-id.ts';

export function recoverScrydexPricing(row: CardPriceRow): NormalizedPricing | undefined {
  if (!SCRYDEX_PRICING_SOURCES.includes(row.pricingSource)) {
    return undefined;
  }

  const raw = ScrydexRawCardSchema.safeParse(row.raw);

  if (!raw.success) {
    return undefined;
  }

  const { providerId, variantName } = splitScrydexPricingId(row.pricingCardId);
  const recovered = normalizeScrydexLookup(row.game, raw.data, variantName)?.card;

  return recovered?.id === row.pricingCardId && String(raw.data.id) === providerId ? recovered.pricing : undefined;
}
