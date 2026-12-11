import { z } from 'zod';

import { CardLanguagesQuerySchema, validateCardLanguageFilter } from '../../card-pricing/languages.ts';
import { PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { IllustratorFilterSchema } from '../../schemas/illustrator-filter.ts';
import { RarityFilterSchema } from '../../schemas/rarity-filter.ts';
import { searchSortSchema, SEARCH_SORT_MAP, SORT_DIRECTION_MAP } from '../../schemas/search-sort.ts';
import { base64UrlCursorPattern, paginationCursor } from '../../utils/pagination.ts';
import { SET_CHECKLIST_FILTER_MAP } from '../constants.ts';
import { SetListSectionSchema, SetListSortSchema } from '../list-options.ts';
import { decodeSetCursor } from '../utils/pagination.ts';

const GameSchema = z.enum(CARD_GAME_MAP);

export const SetPathSchema = z.object({
  game: GameSchema,
  set_id: z
    .string()
    .regex(/^[a-z0-9_-]+$/i)
    .max(200),
});

export const SetCardPathSchema = SetPathSchema.extend({ number: z.string().trim().nonempty().max(200) });
export const SetCardDetailQuerySchema = z.object({ printing_key: PrintingKeySchema.optional() });

const SetCursorSchema = paginationCursor(
  z.string().max(4096).regex(base64UrlCursorPattern),
  decodeSetCursor,
).optional();

const SetSearchQuerySchema = z.string().trim().max(200).optional();
const SetViewSchema = z.enum(['printings']).optional();

export const SetListQuerySchema = z
  .object({
    game: GameSchema,
    query: SetSearchQuerySchema,
    languages: CardLanguagesQuerySchema,
    section: SetListSectionSchema,
    sort: SetListSortSchema,
    cursor: SetCursorSchema,
    view: SetViewSchema,
  })
  .superRefine(validateCardLanguageFilter);

export const ChecklistQuerySchema = z.object({
  sort: searchSortSchema(Object.values(SEARCH_SORT_MAP), 'ascending collector number'),
  filter: z.enum(SET_CHECKLIST_FILTER_MAP).optional(),
  rarity: RarityFilterSchema,
  illustrator: IllustratorFilterSchema,
  order: z
    .enum(SORT_DIRECTION_MAP)
    .optional()
    .meta({ description: 'Collector-number order. Omit for ascending order.' }),
  query: SetSearchQuerySchema.meta({
    description: 'Search this set by card name, collector number, or Pokémon illustrator.',
  }),
  cursor: SetCursorSchema,
  view: SetViewSchema,
});

export type SetPath = z.infer<typeof SetPathSchema>;

export type SetCardPath = z.infer<typeof SetCardPathSchema>;

export type SetCardDetailQuery = z.infer<typeof SetCardDetailQuerySchema>;

export type SetListQuery = z.infer<typeof SetListQuerySchema>;

export type ChecklistQuery = z.infer<typeof ChecklistQuerySchema>;
