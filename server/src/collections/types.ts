import type { DEFAULT_COLLECTION_POLICY } from '../config.ts';

export type CollectionPolicy = { [Key in keyof typeof DEFAULT_COLLECTION_POLICY]: number };

export interface CollectionWishlistPreview {
  key: string;
  name: string | null;
  origin: string | null;
  ownedIn: string | null;
}
