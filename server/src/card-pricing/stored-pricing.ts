import type { CardPriceRow } from './repository.ts';
import { legacyParentPricingId, recoverLegacyPrice } from './scrydex/persisted-price.ts';

export function parentPricingId(row: CardPriceRow) {
  return row.prices.parentPricingId ?? legacyParentPricingId(row.pricingSource, row.pricingCardId);
}

export function recoverStoredPricing(row: CardPriceRow) {
  return row.prices.conditionPrices == null || row.prices.gradedPrices == null ? recoverLegacyPrice(row) : undefined;
}
