import z from 'zod';

import { UuidSchema } from '../../schemas/common.ts';
import { sortCursorFields } from '../../schemas/search-sort.ts';
import { decodeCursor, encodeCursor } from '../../utils/pagination.ts';

type CursorValue = z.infer<typeof CursorValueSchema>;

const CursorValueSchema = z.strictObject({
  ...sortCursorFields,
  createdAt: z.iso.datetime({ precision: 6 }),
  id: UuidSchema,
  tagId: UuidSchema.optional(),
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
