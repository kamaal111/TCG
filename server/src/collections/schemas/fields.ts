import { z } from 'zod';

import {
  BINDER_LAYOUT_EXAMPLE,
  BINDER_PAGE_EXAMPLE,
  BINDER_SLOT_EXAMPLE,
  WISHLIST_SLOT_EXAMPLE,
  WISHLIST_SLOT_PREVIEW_EXAMPLE,
} from './examples.ts';
import { PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { CARD_CONDITIONS, MAX_COPIES_PER_CONDITION } from '../../cards/types.ts';
import { UuidSchema } from '../../schemas/common.ts';
import { MAX_BINDER_DIMENSION, MAX_COLLECTION_SLOT_LABEL_LENGTH, UNALLOCATED_SLOT_QUANTITY } from '../constants.ts';
import { COLLECTION_KIND_MAP, displaySlotColumnLimit } from '../domain/kinds.ts';

const DimensionSchema = z.number().int().positive().max(MAX_BINDER_DIMENSION);

export const CollectionKindSchema = z.enum(Object.values(COLLECTION_KIND_MAP)).meta({
  $id: 'CollectionKind',
  title: 'Collection Kind',
  description: 'Regular collections own cards. Displays reference owned cards in a fixed, single-page layout.',
  example: COLLECTION_KIND_MAP.DISPLAY,
});

export const SlotSchema = z
  .object({
    id: UuidSchema.optional().meta({ description: 'Identifier of an existing saved slot.' }),
    row: DimensionSchema,
    column: z.number().int().positive().max(displaySlotColumnLimit(MAX_BINDER_DIMENSION)),
    card_id: UuidSchema.optional(),
    label: z.string().trim().nonempty().max(MAX_COLLECTION_SLOT_LABEL_LENGTH).optional().meta({
      description: 'Custom text for the position.',
      example: WISHLIST_SLOT_EXAMPLE.label,
    }),
    wishlist_printing_key: PrintingKeySchema.optional().meta({
      description: 'Printing key of a Wishlist item planned for this position.',
      example: WISHLIST_SLOT_EXAMPLE.wishlist_printing_key,
    }),
    quantity: z
      .number()
      .int()
      .nonnegative()
      .max(CARD_CONDITIONS.length * MAX_COPIES_PER_CONDITION)
      .meta({ description: 'Copies allocated to this position. Displays and slots without an owned card use zero.' }),
  })
  .refine(slot => {
    return (
      (slot.card_id == null || slot.wishlist_printing_key == null) &&
      (slot.card_id != null || slot.quantity === UNALLOCATED_SLOT_QUANTITY)
    );
  }, 'Invalid slot contents')
  .meta({
    $id: 'BinderSlot',
    title: 'Binder Slot',
    description:
      'A one-based page position that can be empty, labelled, or linked to an owned card or a Wishlist printing.',
    example: BINDER_SLOT_EXAMPLE,
  });

const PageSchema = z.object({ id: UuidSchema, slots: z.array(SlotSchema) }).meta({
  $id: 'BinderPage',
  title: 'Binder Page',
  description: 'An ordered binder page. An empty slots array preserves an empty page; omitted positions remain empty.',
  example: BINDER_PAGE_EXAMPLE,
});

export const WishlistSlotPreviewSchema = z
  .object({
    key: PrintingKeySchema,
    name: z.string(),
    image_url: z.url().optional().meta({ description: 'Proxied card image URL when available.' }),
    owned_in: z.string().optional().meta({ description: 'Name of an owning collection when the printing is owned.' }),
  })
  .meta({
    $id: 'WishlistSlotPreview',
    title: 'Wishlist Slot Preview',
    description: 'Card details for rendering a planned slot that references a Wishlist printing.',
    example: WISHLIST_SLOT_PREVIEW_EXAMPLE,
  });

export const LayoutSchema = z
  .object({
    columns: DimensionSchema,
    rows: DimensionSchema,
    pages: z.array(PageSchema),
    wishlist_previews: z.array(WishlistSlotPreviewSchema).optional().meta({
      description: 'Previews of Wishlist printings referenced by slots in an offline collection record.',
    }),
  })
  .superRefine((layout, context) => {
    const pages = new Set<string>();
    layout.pages.forEach((page, index) => {
      if (pages.has(page.id)) {
        context.addIssue({ code: 'custom', path: ['pages', index, 'id'], message: 'Duplicate page' });
      }

      pages.add(page.id);
      const positions = new Set<string>();
      page.slots.forEach((slot, slotIndex) => {
        const position = `${slot.row}:${slot.column}`;

        if (slot.row > layout.rows || slot.column > displaySlotColumnLimit(layout.columns) || positions.has(position)) {
          context.addIssue({
            code: 'custom',
            path: ['pages', index, 'slots', slotIndex],
            message: 'Invalid or duplicate slot position',
          });
        }

        positions.add(position);
      });
    });
  })
  .meta({
    $id: 'BinderLayout',
    title: 'Binder Layout',
    description: `Independent column and row counts from 1 to ${MAX_BINDER_DIMENSION} with ordered pages. Omitted positions remain empty.`,
    example: BINDER_LAYOUT_EXAMPLE,
  });

export const RevisionSchema = z.int32().nonnegative().meta({
  description: 'Current collection revision; send this value when renaming or replacing a layout to detect stale edits',
  example: 0,
});
