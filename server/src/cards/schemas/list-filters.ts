import { z } from 'zod';

import { CardCoreFieldsSchema } from './fields.ts';
import { CardLanguagesQuerySchema, validateCardLanguageFilter } from '../../card-pricing/languages.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { IllustratorFilterSchema, illustratorFilterIssue } from '../../schemas/illustrator-filter.ts';
import { listSortRegistry } from '../../schemas/list-options.ts';
import { RarityFilterSchema } from '../../schemas/rarity-filter.ts';
import { repeatedFilter } from '../../schemas/repeated-filter.ts';
import { searchSortSchema } from '../../schemas/search-sort.ts';
import { CARD_GAMES } from '../types.ts';

const SetNameFilterSchema = CardCoreFieldsSchema.shape.set_name.nonempty();

const cardListOptionSorts = { price: true, name: true } as const;

export type CardListOptionSortField = keyof typeof cardListOptionSorts;

export const CardListSortSchema = searchSortSchema(listSortRegistry(cardListOptionSorts).keys);

export const OWNED_CARD_UPDATED_SORT = {
  ASCENDING: 'updated_at_asc',
  DESCENDING: 'updated_at_desc',
} as const;

export const OwnedCardSortSchema = searchSortSchema([
  ...CardListSortSchema.unwrap().options,
  ...Object.values(OWNED_CARD_UPDATED_SORT),
]);

export const cardListOptionFilters = {
  rarity: RarityFilterSchema,
  illustrator: IllustratorFilterSchema,
  set_name: repeatedFilter(SetNameFilterSchema, z.array(SetNameFilterSchema).optional()).meta({
    type: 'array',
    items: z.toJSONSchema(SetNameFilterSchema),
    description: 'Optional exact set names. Repeat set_name for multiple sets; omitted means all sets.',
    example: ['Base Set', 'Crown Zenith'],
  }),
};

export const CardListFiltersSchema = z.object({
  languages: CardLanguagesQuerySchema,
  rarity: cardListOptionFilters.rarity,
  illustrator: cardListOptionFilters.illustrator,
  game: z.enum(CARD_GAMES).optional().meta({ description: 'Optional game filter', example: CARD_GAME_MAP.ONE_PIECE }),
  set_name: cardListOptionFilters.set_name,
});

export function validateCardListFilters(
  { game, illustrator, languages }: z.infer<typeof CardListFiltersSchema>,
  ctx: z.RefinementCtx,
) {
  validateCardLanguageFilter({ game, languages }, ctx);
  const issue = illustratorFilterIssue(game, illustrator);

  if (issue != null) {
    ctx.addIssue({ code: 'custom', ...issue });
  }
}
