import type { CardCatalog } from './catalog.ts';
import type { CardGame } from './types.ts';
import { printingKey } from './utils/printing-key.ts';

export interface SavedPrintingReference {
  readonly game: CardGame;
  readonly pricingSource: string | null;
  readonly pricingCardId: string | null;
}

export function savedPrintingKey({ game, pricingSource, pricingCardId }: SavedPrintingReference) {
  return pricingSource != null && pricingCardId != null
    ? printingKey({ game, pricingSource, pricingCardId })
    : undefined;
}

export function catalogPrintingId(catalog: CardCatalog | undefined, reference: SavedPrintingReference) {
  if (catalog?.source == null || reference.pricingSource == null || reference.pricingCardId == null) {
    return undefined;
  }

  return catalog.source === reference.pricingSource
    ? reference.pricingCardId
    : catalog.resolvePrintingAlias?.(reference.game, reference.pricingSource, reference.pricingCardId);
}
