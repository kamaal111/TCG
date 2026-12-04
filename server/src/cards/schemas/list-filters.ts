import { z } from 'zod';

import { CardCoreFieldsSchema } from './fields.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { listSortRegistry } from '../../schemas/list-options.ts';
import { RarityFilterSchema } from '../../schemas/rarity-filter.ts';
import { repeatedFilter } from '../../schemas/repeated-filter.ts';
import { searchSortSchema } from '../../schemas/search-sort.ts';
import { CARD_GAMES } from '../types.ts';

const SetNameFilterSchema = CardCoreFieldsSchema.shape.set_name.nonempty();
const IllustratorFilterSchema = z.string().trim().nonempty().max(200);

const cardListOptionSorts = { price: true, name: true } as const;

export type CardListOptionSortField = keyof typeof cardListOptionSorts;

export const CardListSortSchema = searchSortSchema(listSortRegistry(cardListOptionSorts).keys);

export const cardListOptionFilters = {
  rarity: RarityFilterSchema,
  illustrator: repeatedFilter(z.string(), z.array(IllustratorFilterSchema).optional()).meta({
    type: 'array',
    items: { type: 'string' },
    description: 'Exact illustrator names; repeat for multiple selections. Pokémon only.',
  }),
  set_name: repeatedFilter(SetNameFilterSchema, z.array(SetNameFilterSchema).optional()).meta({
    type: 'array',
    items: z.toJSONSchema(SetNameFilterSchema),
    description: 'Optional exact set names. Repeat set_name for multiple sets; omitted means all sets.',
    example: ['Base Set', 'Crown Zenith'],
  }),
};

export const CardListFiltersSchema = z.object({
  rarity: cardListOptionFilters.rarity,
  illustrator: cardListOptionFilters.illustrator,
  game: z.enum(CARD_GAMES).optional().meta({ description: 'Optional game filter', example: CARD_GAME_MAP.ONE_PIECE }),
  set_name: cardListOptionFilters.set_name,
});

export function validateCardListFilters(
  { game, illustrator }: z.infer<typeof CardListFiltersSchema>,
  ctx: z.RefinementCtx,
) {
  if (game === CARD_GAME_MAP.ONE_PIECE && illustrator != null && illustrator.length > 0) {
    ctx.addIssue({
      code: 'custom',
      path: ['illustrator'],
      message: 'Illustrator filtering is only supported for Pokémon',
    });
  }
}
