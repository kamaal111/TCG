import { z } from 'zod';

import { CARD_TAG_EXAMPLE, NEW_CARD_TAG_EXAMPLE } from './examples.ts';
import { UuidSchema } from '../../schemas/common.ts';
import { paginatedResponseSchema } from '../../schemas/pagination.ts';
import { base64UrlCursorPattern, decodeCursor, paginationCursor } from '../../utils/pagination.ts';
import { DEFAULT_CARD_PAGE_SIZE, MAX_CARD_PAGE_SIZE, MAX_CARD_TAGS } from '../constants.ts';

const MAX_TAG_NAME_LENGTH = 60;

export function tagNameKey(name: string) {
  return name.trim().normalize('NFC').toLowerCase().normalize('NFC');
}

const TagNameSchema = z
  .string()
  .trim()
  .normalize()
  .nonempty()
  .refine(
    name => Array.from(name).length <= MAX_TAG_NAME_LENGTH && !name.includes('\0'),
    'Tag name must be at most 60 characters and contain no null characters',
  );

const TagColorSchema = z
  .string()
  .regex(/^#[0-9a-fA-F]{6}$/)
  .toUpperCase();

export const NewCardTagSchema = z
  .strictObject({
    name: TagNameSchema,
    color_hex: TagColorSchema,
  })
  .meta({ $id: 'NewCardTag', description: 'Name and color for a new owned-card tag.', example: NEW_CARD_TAG_EXAMPLE });

export const CardTagSchema = NewCardTagSchema.extend({ id: UuidSchema }).meta({
  $id: 'CardTag',
  description: 'A saved owned-card tag.',
  example: CARD_TAG_EXAMPLE,
});

export type CardTag = z.infer<typeof CardTagSchema>;

export const CardTagSelectionSchema = z.union([z.strictObject({ id: UuidSchema }), NewCardTagSchema]).meta({
  $id: 'CardTagSelection',
  description: 'Select a saved tag by ID or define a new tag by name and color.',
  example: { id: CARD_TAG_EXAMPLE.id },
});

export type CardTagSelection = z.infer<typeof CardTagSelectionSchema>;

export const CardTagSelectionsSchema = z.array(CardTagSelectionSchema).max(MAX_CARD_TAGS);

export type NewCardTag = z.infer<typeof NewCardTagSchema>;

const CursorString = z.string().refine(value => !value.includes('\0'));
const TagCursorSchema = z.strictObject({ name: CursorString, query: CursorString });

export const CardTagsQuerySchema = z.object({
  query: z
    .string()
    .trim()
    .max(120)
    .refine(value => !value.includes('\0'))
    .optional(),
  limit: z.coerce.number().int().min(1).max(MAX_CARD_PAGE_SIZE).default(DEFAULT_CARD_PAGE_SIZE),
  cursor: paginationCursor(z.string().nonempty().max(2048).regex(base64UrlCursorPattern), value => {
    return decodeCursor(value, TagCursorSchema);
  })
    .optional()
    .meta({ type: 'string' }),
});

export type CardTagsQuery = z.infer<typeof CardTagsQuerySchema>;

export const CardTagsResponseSchema = paginatedResponseSchema(CardTagSchema).meta({
  $id: 'CardTagsResponse',
  description: 'A page of saved owned-card tags.',
  example: { entries: [CARD_TAG_EXAMPLE], next_cursor: null },
});
