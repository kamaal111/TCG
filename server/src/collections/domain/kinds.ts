import type { GetRecordValues } from '../../utils/type-utils.ts';
import { DISPLAY_SLOT_COLUMNS_PER_CARD, SINGLE_DISPLAY_PAGE_COUNT, UNALLOCATED_SLOT_QUANTITY } from '../constants.ts';

export const COLLECTION_KIND_MAP = {
  REGULAR: 'regular',
  DISPLAY: 'display',
} as const;

export type CollectionKind = GetRecordValues<typeof COLLECTION_KIND_MAP>;

interface CollectionKindRules {
  ownsCards: boolean;
  hasFixedSlots: boolean;
  fixedPageCount: number | null;
  usesHalfColumns: boolean;
}

export const COLLECTION_KIND_RULES = {
  [COLLECTION_KIND_MAP.REGULAR]: {
    ownsCards: true,
    hasFixedSlots: false,
    fixedPageCount: null,
    usesHalfColumns: false,
  },
  [COLLECTION_KIND_MAP.DISPLAY]: {
    ownsCards: false,
    hasFixedSlots: true,
    fixedPageCount: SINGLE_DISPLAY_PAGE_COUNT,
    usesHalfColumns: true,
  },
} as const satisfies Record<CollectionKind, CollectionKindRules>;

export const CARD_HOME_COLLECTION_KINDS: readonly CollectionKind[] = Object.values(COLLECTION_KIND_MAP).filter(
  kind => COLLECTION_KIND_RULES[kind].ownsCards,
);

export function collectionSlotColumnLimit(kind: CollectionKind, columns: number) {
  return COLLECTION_KIND_RULES[kind].usesHalfColumns ? displaySlotColumnLimit(columns) : columns;
}

export function displaySlotColumnLimit(columns: number) {
  return (columns - 1) * DISPLAY_SLOT_COLUMNS_PER_CARD + 1;
}

export function isOwnedSlotQuantityValid(kind: CollectionKind, quantity: number) {
  return COLLECTION_KIND_RULES[kind].ownsCards
    ? quantity > UNALLOCATED_SLOT_QUANTITY
    : quantity === UNALLOCATED_SLOT_QUANTITY;
}
