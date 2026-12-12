import { printingIds } from './printing-ids.ts';
import type { CardPriceRow } from './repository.ts';
import { recoverScrydexPricing } from './scrydex/persisted-price.ts';

export function parentPricingId(row: CardPriceRow) {
  return row.prices.parentPricingId ?? printingIds(row.pricingSource).parentPricingId(row.pricingCardId);
}

export function recoverStoredPricing(row: CardPriceRow) {
  return row.prices.conditionPrices == null || row.prices.gradedPrices == null ? recoverScrydexPricing(row) : undefined;
}
