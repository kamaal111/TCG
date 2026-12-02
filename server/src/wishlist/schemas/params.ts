import { z } from 'zod';

import { PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { CardListFiltersSchema, validateCardListFilters } from '../../cards/schemas/list-filters.ts';
import { CARD_SORT_MAP, searchSortFields } from '../../schemas/search-sort.ts';
import { base64UrlCursorPattern, paginationCursor } from '../../utils/pagination.ts';
import { decodeWishlistCursor } from '../utils/pagination.ts';

export const WishlistPrintingParamsSchema = z.object({ printingKey: PrintingKeySchema });

export const WishlistQuerySchema = CardListFiltersSchema.extend({
  ...searchSortFields(CARD_SORT_MAP),
  query: z.string().trim().nonempty().max(200).optional().meta({
    description:
      'Case-insensitive literal substring in card name, English search alias, set name, card number, or illustrator name. Omit to list all saved printings.',
    example: 'Luffy',
  }),
  cursor: paginationCursor(z.string().max(4096).regex(base64UrlCursorPattern), decodeWishlistCursor).optional(),
}).superRefine(validateCardListFilters);

export type WishlistQuery = z.infer<typeof WishlistQuerySchema>;
