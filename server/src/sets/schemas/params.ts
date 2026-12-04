import { z } from 'zod';

import { PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { RarityFilterSchema } from '../../schemas/rarity-filter.ts';
import { searchSortFields, SEARCH_SORT_MAP, SORT_DIRECTION_MAP } from '../../schemas/search-sort.ts';
import { base64UrlCursorPattern, paginationCursor } from '../../utils/pagination.ts';
import { SET_CHECKLIST_FILTER_MAP, SET_LIST_SECTION_MAP, SET_LIST_SORT_MAP } from '../constants.ts';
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

export const SetListQuerySchema = z.object({
  game: GameSchema,
  query: SetSearchQuerySchema,
  section: z.enum(SET_LIST_SECTION_MAP).optional(),
  sort: z
    .enum(SET_LIST_SORT_MAP)
    .optional()
    .meta({ description: 'Order by owned card count. Omit for catalog order.' }),
  cursor: SetCursorSchema,
  view: SetViewSchema,
});

export const ChecklistQuerySchema = z.object({
  ...searchSortFields(SEARCH_SORT_MAP, 'ascending collector number'),
  filter: z.enum(SET_CHECKLIST_FILTER_MAP).optional(),
  rarity: RarityFilterSchema,
  order: z
    .enum(SORT_DIRECTION_MAP)
    .optional()
    .meta({ description: 'Collector-number order. Omit for ascending order.' }),
  query: SetSearchQuerySchema.meta({ description: 'Search this set by card name or collector number.' }),
  cursor: SetCursorSchema,
  view: SetViewSchema,
});

export type SetPath = z.infer<typeof SetPathSchema>;

export type SetCardPath = z.infer<typeof SetCardPathSchema>;

export type SetCardDetailQuery = z.infer<typeof SetCardDetailQuerySchema>;

export type SetListQuery = z.infer<typeof SetListQuerySchema>;

export type ChecklistQuery = z.infer<typeof ChecklistQuerySchema>;
