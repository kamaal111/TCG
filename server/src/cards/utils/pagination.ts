import z from 'zod';

import { UuidSchema } from '../../schemas/common.ts';
import { sortCursorFields } from '../../schemas/search-sort.ts';
import { decodeCursor, encodeCursor } from '../../utils/pagination.ts';

type CursorValue = z.infer<typeof CursorValueSchema>;

export const CardCursorTimestampSchema = z.iso.datetime({ precision: 6 });

const CursorValueSchema = z.strictObject({
  ...sortCursorFields,
  createdAt: CardCursorTimestampSchema,
  id: UuidSchema,
  tagId: UuidSchema.optional(),
  languageScope: z.hash('sha256').optional(),
  rarityScope: z
    .string()
    .regex(/^[a-f0-9]{64}$/)
    .optional(),
});

export function encodeCardCursor(value: CursorValue): string {
  return encodeCursor(value);
}

export function decodeCardCursor(value: string): CursorValue | undefined {
  return decodeCursor(value, CursorValueSchema);
}
