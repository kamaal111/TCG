import type { PrintingIds } from '../printing-ids.ts';
import { CARD_GAME_MAP, PRICING_SOURCES, type PricingSource } from '../types.ts';

export const SCRYDEX_PRICING_SOURCES: readonly PricingSource[] = [
  PRICING_SOURCES.SCRYDEX_REAL,
  PRICING_SOURCES.SCRYDEX_STATIC,
];

const SCRYDEX_VARIANT_SEPARATOR = '|variant|';

export function scrydexPricingId(providerId: string, variantKey: string | undefined): string {
  return variantKey == null ? providerId : `${providerId}${SCRYDEX_VARIANT_SEPARATOR}${variantKey}`;
}

export function splitScrydexPricingId(id: string): { providerId: string; variantName?: string } {
  const separator = id.indexOf(SCRYDEX_VARIANT_SEPARATOR);

  return separator < 0
    ? { providerId: id }
    : { providerId: id.slice(0, separator), variantName: id.slice(separator + SCRYDEX_VARIANT_SEPARATOR.length) };
}

export const SCRYDEX_PRINTING_IDS: PrintingIds = {
  variantSeparator: SCRYDEX_VARIANT_SEPARATOR,
  parentPricingId(pricingId) {
    const { providerId, variantName } = splitScrydexPricingId(pricingId);

    return variantName != null ? providerId : undefined;
  },
  providerCardId(pricingId: string): string {
    return splitScrydexPricingId(pricingId).providerId;
  },
  setPrintingVariant(game, pricingId: string) {
    const { providerId, variantName } = splitScrydexPricingId(pricingId);

    return {
      variantGroupId: providerId,
      variantName,
      slotAlias: game === CARD_GAME_MAP.POKEMON && variantName != null ? providerId : undefined,
    };
  },
};
