import { ScrydexRawCardSchema } from '@tcg/scrydex';

import type { CardPriceRow } from '../repository.ts';
import type { NormalizedPricing, PricingSource } from '../types.ts';
import { normalizeScrydexLookup } from './normalize.ts';
import { isScrydexPricingSource, splitScrydexPricingId } from './printing-id.ts';

export function recoverLegacyPrice(row: CardPriceRow): NormalizedPricing | undefined {
  if (!isScrydexPricingSource(row.pricingSource)) {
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

export function legacyParentPricingId(source: PricingSource, pricingId: string): string | undefined {
  if (!isScrydexPricingSource(source)) {
    return undefined;
  }

  const identity = splitScrydexPricingId(pricingId);

  return identity.variantName != null ? identity.providerId : undefined;
}
