import { compactMap } from '@kamaalio/kamaal/arrays';
import { sha256Hex } from '@tcg/crypto/sha256';

import type { CardCatalog } from './catalog.ts';
import { catalogPrintingId, savedPrintingKey, type SavedPrintingReference } from './printing-reference.ts';

export function resolvePrintingLanguages(
  catalog: CardCatalog | undefined,
  printings: readonly SavedPrintingReference[],
) {
  const resolved = new Map<string, string>();

  if (catalog?.printingLanguages == null) {
    return resolved;
  }

  for (const [game, references] of Map.groupBy(printings, printing => printing.game)) {
    const matches = compactMap(references, reference => {
      const id = catalogPrintingId(catalog, reference);
      const key = savedPrintingKey(reference);

      return id != null && key != null ? { id, key } : undefined;
    });

    const languages = catalog.printingLanguages(game, [...new Set(matches.map(match => match.id))]);

    for (const { id, key } of matches) {
      const language = languages.get(id);

      if (language != null) {
        resolved.set(key, language);
      }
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
