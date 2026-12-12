import { base64UrlCursorPattern, paginationCursor } from '@tcg/pagination';
import { z } from 'zod';

import { DEFAULT_CARD_PAGE_SIZE, MAX_CARD_PAGE_SIZE } from '../constants.ts';
import { CardCoreFieldsSchema } from './fields.ts';
import {
  CardListFiltersSchema,
  OwnedCardSortSchema,
  cardListOptionFilters,
  validateCardListFilters,
} from './list-filters.ts';
import { UuidSchema } from '../../schemas/common.ts';
import { decodeCardCursor } from '../utils/pagination.ts';

export const CardIdParamsSchema = z.object({
  cardId: UuidSchema.meta({
    description: 'Unique card entry identifier',
    example: '550e8400-e29b-41d4-a716-446655440000',
  }),
});

export const CardsPaginationQuerySchema = z.object({
  limit: z.coerce.number().int().min(1).max(MAX_CARD_PAGE_SIZE).default(DEFAULT_CARD_PAGE_SIZE).meta({
    description: 'Maximum cards per page; defaults to 50 and cannot exceed 100',
    example: 50,
  }),
  cursor: paginationCursor(z.string().nonempty().max(4096).regex(base64UrlCursorPattern), decodeCardCursor)
    .optional()
    .meta({
      type: 'string',
      description: 'Opaque next_cursor from the preceding page; omit to start at the newest card',
      example:
        'eyJjcmVhdGVkQXQiOiIyMDI2LTA3LTIwVDEwOjMwOjAwLjAwMDAwMFoiLCJpZCI6IjU1MGU4NDAwLWUyOWItNDFkNC1hNzE2LTQ0NjY1NTQ0MDAwMCJ9',
    }),
});

export type CardsPaginationQuery = z.infer<typeof CardsPaginationQuerySchema>;

export const CardsListQuerySchema = CardsPaginationQuerySchema.extend({
  sort: OwnedCardSortSchema,
  languages: CardListFiltersSchema.shape.languages,
  illustrator: cardListOptionFilters.illustrator,
  rarity: cardListOptionFilters.rarity,
  collection_id: UuidSchema.optional(),
  tag_id: UuidSchema.optional(),
  include_filter_options: z
    .stringbool({ truthy: ['true'], falsy: ['false'] })
    .optional()
    .meta({
      type: 'boolean',
      description: 'Set to false to skip computing filter options and return empty option arrays. Defaults to true.',
    }),
  query: CardCoreFieldsSchema.shape.name.trim().optional().meta({
    description:
      'Case-insensitive literal substring in card name, English search alias, set name, card number, or illustrator name. Omit to list all cards.',
    example: 'Luffy',
  }),
  game: CardListFiltersSchema.shape.game,
  set_name: cardListOptionFilters.set_name,
}).superRefine(validateCardListFilters);

export type CardGame = z.infer<typeof CardsListQuerySchema>['game'];

export type CardsListQuery = z.infer<typeof CardsListQuerySchema>;
