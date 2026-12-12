import { z } from 'zod';

import { isScrydexPricingSource } from './printing-id.ts';
import { CARD_GAME_MAP, type CardGame, type PricingSource } from '../types.ts';

const EnglishSearchAliasResponseSchema = z.object({
  translation: z.object({ en: z.object({ name: z.string().trim().nonempty() }) }),
});

export function legacyEnglishSearchAlias({
  game,
  source,
  raw,
}: {
  game: CardGame;
  source: PricingSource;
  raw: unknown;
}) {
  if (game !== CARD_GAME_MAP.POKEMON || !isScrydexPricingSource(source)) {
    return undefined;
  }

  return EnglishSearchAliasResponseSchema.safeParse(raw).data?.translation.en.name;
}
