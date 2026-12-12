import { CATALOG_PRINTING_EXAMPLE } from '../../card-pricing/schemas/examples.ts';
import { IMPORT_CARD_EXAMPLE } from '../../cards/schemas/examples.ts';
import { COLLECTION_BACKUP_VERSION, UNALLOCATED_SLOT_QUANTITY } from '../constants.ts';
import { COLLECTION_KIND_MAP } from '../domain/kinds.ts';

export const BINDER_SLOT_EXAMPLE = {
  row: 1,
  column: 1,
  card_id: IMPORT_CARD_EXAMPLE.id,
  quantity: 2,
};

export const BINDER_PAGE_EXAMPLE = {
  id: '550e8400-e29b-41d4-a716-446655440020',
  slots: [BINDER_SLOT_EXAMPLE],
};

export const BINDER_LAYOUT_EXAMPLE = { columns: 1, rows: 4, pages: [BINDER_PAGE_EXAMPLE] };

export const WISHLIST_SLOT_PREVIEW_EXAMPLE = {
  key: CATALOG_PRINTING_EXAMPLE.printing_key,
  name: CATALOG_PRINTING_EXAMPLE.name,
  image_url: 'https://api.example.com/app-api/images/388ea8083139de09f6374e248a853ecc948fe558f745a9262531eab57e52d11d',
};

export const WISHLIST_SLOT_EXAMPLE = {
  row: 1,
  column: 1,
  label: 'Origin Forme',
  wishlist_printing_key: WISHLIST_SLOT_PREVIEW_EXAMPLE.key,
  quantity: UNALLOCATED_SLOT_QUANTITY,
};

const INITIAL_DISPLAY_PAGE_EXAMPLE = {
  id: '550e8400-e29b-41d4-a716-446655440021',
  slots: [WISHLIST_SLOT_EXAMPLE],
};

const DISPLAY_LAYOUT_EXAMPLE = { columns: 1, rows: 2, pages: [INITIAL_DISPLAY_PAGE_EXAMPLE] };

export const COLLECTION_SUMMARY_EXAMPLE = {
  id: '550e8400-e29b-41d4-a716-446655440010',
  name: 'Favorites',
  is_unfiled: false,
  kind: COLLECTION_KIND_MAP.REGULAR,
  revision: 0,
};

export const COLLECTION_EXAMPLE = { ...COLLECTION_SUMMARY_EXAMPLE, ...BINDER_LAYOUT_EXAMPLE };

export const CREATE_DISPLAY_EXAMPLE = {
  name: 'Showcase',
  kind: COLLECTION_KIND_MAP.DISPLAY,
  layout: DISPLAY_LAYOUT_EXAMPLE,
};

const DISPLAY_PAGE_EXAMPLE = {
  ...INITIAL_DISPLAY_PAGE_EXAMPLE,
  slots: [
    { ...WISHLIST_SLOT_EXAMPLE, id: '550e8400-e29b-41d4-a716-446655440031' },
    {
      ...BINDER_SLOT_EXAMPLE,
      id: '550e8400-e29b-41d4-a716-446655440032',
      row: 2,
      quantity: UNALLOCATED_SLOT_QUANTITY,
    },
  ],
};

export const COLLECTION_READ_EXAMPLE = {
  ...COLLECTION_SUMMARY_EXAMPLE,
  ...DISPLAY_LAYOUT_EXAMPLE,
  id: '550e8400-e29b-41d4-a716-446655440012',
  name: CREATE_DISPLAY_EXAMPLE.name,
  kind: CREATE_DISPLAY_EXAMPLE.kind,
  pages: [DISPLAY_PAGE_EXAMPLE],
};

export const COLLECTION_BACKUP_CARD_EXAMPLE = {
  ...IMPORT_CARD_EXAMPLE,
  collection_id: COLLECTION_SUMMARY_EXAMPLE.id,
};

export const BINDER_PAGE_CARDS_EXAMPLE = {
  cards: [{ ...COLLECTION_BACKUP_CARD_EXAMPLE, purchase_price_change_percent: 12.5 }],
  slots: DISPLAY_PAGE_EXAMPLE.slots,
  wishlist: [WISHLIST_SLOT_PREVIEW_EXAMPLE],
};

export const COLLECTION_BACKUP_WISHLIST_EXAMPLE = {
  ...CATALOG_PRINTING_EXAMPLE,
  origin_image_url: 'https://images.example.com/crown-zenith/gg69.png',
};

export const COLLECTION_BACKUP_EXAMPLE = {
  version: COLLECTION_BACKUP_VERSION,
  wishlist: [COLLECTION_BACKUP_WISHLIST_EXAMPLE],
  collections: [COLLECTION_EXAMPLE, COLLECTION_READ_EXAMPLE],
  cards: [COLLECTION_BACKUP_CARD_EXAMPLE],
};
