import { z } from 'zod';

import { CARD_GAMES } from '../../cards/types.ts';
import { RarityFilterSchema } from '../../schemas/rarity-filter.ts';
import { paginationCursor } from '../../utils/pagination.ts';
import { CardLanguageSchema, parseCardLanguages, SUPPORTED_CARD_LANGUAGES } from '../languages.ts';
import { CARD_GAME_MAP, PRICING_SEARCH_MODE_MAP } from '../types.ts';
import { decodeSearchCursor, searchCursorIdentity } from '../utils/pagination.ts';
import { queryKey } from '../utils/query.ts';

const SearchQuerySchema = z.object({
  include_prices: z.enum(['true', 'false']).optional().meta({
    description: 'Set to false to browse card metadata and images without market pricing. Defaults to true.',
  }),
  search_by: z
    .enum(PRICING_SEARCH_MODE_MAP)
    .meta({ description: 'Search card names/numbers, illustrator names, or all matches within the selected game' }),
  languages: z.string().optional().meta({
    description:
      'Comma-separated language codes: en, ja for Pokémon; en for One Piece. Empty or all supported languages means unrestricted.',
    example: 'ja',
  }),
  rarity: RarityFilterSchema,
  cursor: paginationCursor(z.string(), decodeSearchCursor).optional().meta({
    type: 'string',
    description: 'Opaque next_cursor from the preceding page for the same search. Omit for the first page.',
  }),
  game: z.enum(CARD_GAMES).meta({ description: 'Trading card game to search', example: 'pokemon' }),
  query: z.string().trim().min(2).max(200).meta({
    description: 'Card name/number, or illustrator name when search_by is illustrator or all (Pokémon)',
    example: 'Charizard ex 199',
  }),
});

export type PricingSearchQuery = z.infer<typeof SearchQuerySchema>;

export function pricingSearchOptions({ languages, search_by, rarity }: PricingSearchQuery) {
  return { languages: parseCardLanguages(languages), searchBy: search_by, rarities: rarity };
}

export const PricingSearchQuerySchema = SearchQuerySchema.superRefine((input, ctx) => {
  const { cursor, game, languages, query, search_by, rarity } = input;

  if (search_by === PRICING_SEARCH_MODE_MAP.ILLUSTRATOR && game !== CARD_GAME_MAP.POKEMON) {
    ctx.addIssue({
      code: 'custom',
      path: ['search_by'],
      message: 'Illustrator search is only supported for Pokémon',
    });
  }

  if (rarity.length && search_by === PRICING_SEARCH_MODE_MAP.ILLUSTRATOR) {
    ctx.addIssue({ code: 'custom', path: ['rarity'], message: 'Rarity filtering is supported for card search' });
  }

  const languageCodes = languages?.trim() ? languages.split(',').map(code => code.trim()) : [];

  for (const value of languageCodes) {
    const parsed = CardLanguageSchema.safeParse(value);

    if (!parsed.success || !SUPPORTED_CARD_LANGUAGES[game].includes(parsed.data)) {
      ctx.addIssue({ code: 'custom', path: ['languages'], message: 'Unsupported language for the selected game' });

      return;
    }
  }

  if (cursor != null) {
    const key = queryKey(game, query, pricingSearchOptions(input));

    if (cursor.identity !== searchCursorIdentity(key)) {
      ctx.addIssue({ code: 'custom', path: ['cursor'], message: 'Invalid pagination cursor for this search' });
    }
  }
});
