import { BYTES_PER_KB } from '../constants/size.ts';

export const COLLECTION_BACKUP_VERSION = 1;

export const MAX_BINDER_DIMENSION = 20;

export const MAX_COLLECTION_NAME_LENGTH = 100;
export const MAX_COLLECTION_SLOT_LABEL_LENGTH = 100;
export const SINGLE_DISPLAY_PAGE_COUNT = 1;
export const DISPLAY_SLOT_COLUMNS_PER_CARD = 2;
export const UNALLOCATED_SLOT_QUANTITY = 0;

export const COLLECTION_BUFFER_BYTES = 64 * BYTES_PER_KB;

export const COLLECTIONS_ROUTE_NAME = '/collections';

export const COLLECTIONS_OPENAPI_TAG = 'Collections';
