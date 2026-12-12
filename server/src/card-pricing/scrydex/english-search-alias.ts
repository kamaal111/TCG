import type { ScrydexExpansionRecord, ScrydexRawCard } from '@tcg/scrydex';
import { z } from 'zod';

import { CARD_GAME_MAP, type CardGame } from '../types.ts';

const EnglishSearchAliasResponseSchema = z.object({
  translation: z.object({ en: z.object({ name: z.string().trim().nonempty() }) }),
});

export function scrydexEnglishName(
  game: CardGame,
  raw: ScrydexRawCard | ScrydexExpansionRecord | undefined,
): string | undefined {
  return game === CARD_GAME_MAP.POKEMON
    ? EnglishSearchAliasResponseSchema.safeParse(raw).data?.translation.en.name
    : undefined;
}
