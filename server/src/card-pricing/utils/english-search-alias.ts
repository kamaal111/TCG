import { legacyEnglishSearchAlias } from '../scrydex/english-search-alias.ts';
import type { CardGame, PricingSource } from '../types.ts';

export function readEnglishSearchAlias({
  game,
  pricingSource,
  raw,
  prices,
}: Readonly<{ game: CardGame; pricingSource: PricingSource; raw: unknown; prices?: { englishSearchAlias?: string } }>):
  | string
  | undefined {
  return prices?.englishSearchAlias ?? legacyEnglishSearchAlias({ game, source: pricingSource, raw });
}
