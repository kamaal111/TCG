import { UNALLOCATED_SLOT_QUANTITY } from '../../collections/constants.ts';
import type { Collection } from '../../collections/schemas/responses.ts';
import type { binderPage, collectionSlot, cardCollection } from '../../db/schema/cards.ts';

export function serializeCollectionLayout(
  collection: Pick<
    typeof cardCollection.$inferSelect,
    'id' | 'name' | 'kind' | 'isUnfiled' | 'columns' | 'rows' | 'revision'
  >,
  pages: readonly Pick<typeof binderPage.$inferSelect, 'id'>[],
  slotsByPage: ReadonlyMap<string, readonly (typeof collectionSlot.$inferSelect)[]>,
): Collection {
  return {
    id: collection.id,
    name: collection.name,
    kind: collection.kind,
    is_unfiled: collection.isUnfiled,
    columns: collection.columns,
    rows: collection.rows,
    revision: collection.revision,
    pages: pages.map(page => ({
      id: page.id,
      slots: (slotsByPage.get(page.id) ?? []).map(serializeCollectionSlot),
    })),
  };
}

export function serializeCollectionSlot(slot: typeof collectionSlot.$inferSelect) {
  return {
    id: slot.id,
    row: slot.row,
    column: slot.column,
    card_id: slot.cardId ?? undefined,
    quantity: slot.cardId == null ? UNALLOCATED_SLOT_QUANTITY : slot.quantity,
    label: slot.label ?? undefined,
    wishlist_printing_key: slot.wishlistPrintingKey ?? undefined,
  };
}
