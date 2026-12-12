import { SCRYDEX_PRINTING_IDS, SCRYDEX_PRICING_SOURCES } from './scrydex/printing-id.ts';
import type { CardGame, PricingSource } from './types.ts';

export interface PrintingIds {
  readonly variantSeparator?: string;
  providerCardId(pricingId: string): string;
  parentPricingId(pricingId: string): string | undefined;
  setPrintingVariant(
    game: CardGame,
    pricingId: string,
  ): {
    variantGroupId: string;
    variantName?: string;
    slotAlias?: string;
  };
}

const directIds: PrintingIds = {
  providerCardId: id => id,
  parentPricingId: () => undefined,
  setPrintingVariant: (_, id) => ({ variantGroupId: id }),
};

const formats = new Map<PricingSource, PrintingIds>(
  SCRYDEX_PRICING_SOURCES.map(source => [source, SCRYDEX_PRINTING_IDS]),
);

export function printingIds(source: PricingSource): PrintingIds {
  return formats.get(source) ?? directIds;
}
