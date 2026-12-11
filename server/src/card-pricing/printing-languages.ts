import { compactMap } from '@kamaalio/kamaal/arrays';
import { sha256Hex } from '@tcg/crypto/sha256';

import type { CardCatalog } from './catalog.ts';
import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame } from './types.ts';
import { printingKey } from './utils/printing-key.ts';

export interface LanguagePrinting {
  game: CardGame;
  pricingSource: string | null;
  pricingCardId: string | null;
}

export function printingLanguageKey(row: LanguagePrinting) {
  return row.pricingSource === PRICING_SOURCES.SCRYDEX_REAL && row.pricingCardId != null
    ? printingKey({ ...row, pricingSource: row.pricingSource, pricingCardId: row.pricingCardId })
    : undefined;
}

export function resolvePrintingLanguages(catalog: CardCatalog | undefined, printings: readonly LanguagePrinting[]) {
  const resolved = new Map<string, string>();

  if (catalog?.printingLanguages == null) {
    return resolved;
  }

  for (const game of Object.values(CARD_GAME_MAP)) {
    const ids = compactMap(printings, row => {
      return row.game === game && row.pricingSource === PRICING_SOURCES.SCRYDEX_REAL && row.pricingCardId != null
        ? row.pricingCardId
        : undefined;
    });

    for (const [pricingCardId, language] of catalog.printingLanguages(game, ids)) {
      resolved.set(printingKey({ game, pricingCardId, pricingSource: PRICING_SOURCES.SCRYDEX_REAL }), language);
    }
  }

  return resolved;
}

export interface PrintingLanguageFilter {
  catalog: CardCatalog | undefined;
  codes: readonly string[];
  scope: string;
}

export function printingLanguageFilter(catalog: CardCatalog | undefined, codes: readonly string[] | undefined) {
  if (!codes?.length) {
    return undefined;
  }

  return { catalog, codes, scope: sha256Hex(JSON.stringify([catalog?.version, codes])) };
}
