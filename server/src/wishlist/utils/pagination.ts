import { z } from 'zod';

import { PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { sortCursorFields } from '../../schemas/search-sort.ts';
import { decodeCursor, encodeCursor } from '../../utils/pagination.ts';

const CursorSchema = z.strictObject({
  ...sortCursorFields,
  savedAt: z.iso.datetime({ precision: 6 }),
  printingKey: PrintingKeySchema,
  languageScope: z.hash('sha256').optional(),
  rarityScope: z
    .string()
    .regex(/^[a-f0-9]{64}$/)
    .optional(),
});

export type WishlistCursor = z.infer<typeof CursorSchema>;

export function encodeWishlistCursor(cursor: WishlistCursor): string {
  return encodeCursor(cursor);
}

export function decodeWishlistCursor(value: string): WishlistCursor | undefined {
  return decodeCursor(value, CursorSchema);
}
