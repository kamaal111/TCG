import { PRICING_SOURCES } from '../types.ts';

const SCRYDEX_VARIANT_SEPARATOR = '|variant|';

export const SCRYDEX_PRICING_SOURCES = [PRICING_SOURCES.SCRYDEX_REAL, PRICING_SOURCES.SCRYDEX_STATIC] as const;

export function legacyVariantSeparator(source: string): string | undefined {
  return isScrydexPricingSource(source) ? SCRYDEX_VARIANT_SEPARATOR : undefined;
}

export function isScrydexPricingSource(source: string | null): source is (typeof SCRYDEX_PRICING_SOURCES)[number] {
  return SCRYDEX_PRICING_SOURCES.some(candidate => candidate === source);
}

export function scrydexPricingId(providerId: string, variantKey: string | undefined): string {
  return variantKey == null ? providerId : `${providerId}${SCRYDEX_VARIANT_SEPARATOR}${variantKey}`;
}

export function splitScrydexPricingId(id: string): { providerId: string; variantName?: string } {
  const separator = id.indexOf(SCRYDEX_VARIANT_SEPARATOR);

  return separator < 0
    ? { providerId: id }
    : { providerId: id.slice(0, separator), variantName: id.slice(separator + SCRYDEX_VARIANT_SEPARATOR.length) };
}
