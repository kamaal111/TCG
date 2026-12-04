import { z } from 'zod';

import { repeatedFilter } from './repeated-filter.ts';
import { CARD_GAME_MAP, type CardGame } from '../card-pricing/types.ts';

export const IllustratorFilterSchema = repeatedFilter(
  z.string(),
  z.array(z.string().trim().nonempty().max(200)).optional(),
).meta({
  type: 'array',
  items: { type: 'string' },
  description: 'Exact illustrator names; repeat for multiple selections. Pokémon only.',
});

export function illustratorFilterIssue(game: CardGame | undefined, names: readonly string[] | undefined) {
  if (game === CARD_GAME_MAP.ONE_PIECE && names?.length) {
    return { path: ['illustrator'], message: 'Illustrator filtering is only supported for Pokémon' };
  }
}

export function illustratorMatchKey(name: string): string {
  return name.toLowerCase();
}
