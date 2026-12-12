import type { z } from 'zod';

import type { SlotSchema } from './schemas/fields.ts';
import type { CreateCollectionSchema, SaveLayout, SaveSlot, UpdateCollectionSchema } from './schemas/payloads.ts';
import type {
  Collection,
  CollectionSummary,
  CollectionBackup,
  ImportBackupResponseSchema,
  BackupPreviewSchema,
} from './schemas/responses.ts';
import type { CollectionWishlistPreview } from './types.ts';
import type { CardWithPurchases } from '../cards/types.ts';

export interface CollectionPage {
  cards: CardWithPurchases[];
  slots: z.infer<typeof SlotSchema>[];
  wishlist: CollectionWishlistPreview[];
}

export interface CollectionRepository {
  list(): Promise<CollectionSummary[]>;
  get(id: string, includeSlots: boolean): Promise<{ collection: Collection; initialPage?: CollectionPage }>;
  create(values: z.infer<typeof CreateCollectionSchema>): Promise<Collection>;
  update(id: string, values: z.infer<typeof UpdateCollectionSchema>): Promise<Collection>;
  save(id: string, values: SaveLayout): Promise<Collection>;
  saveSlot(input: { id: string; pageId: string; values: SaveSlot }): Promise<Collection>;
  delete(id: string): Promise<void>;
  page(id: string, pageId: string): Promise<CollectionPage>;
  exportTo(writer: BackupWriter, ids?: string[]): Promise<void>;
  preview(backup: CollectionBackup): Promise<z.infer<typeof BackupPreviewSchema>>;
  import(backup: CollectionBackup): Promise<z.infer<typeof ImportBackupResponseSchema>>;
}

export interface BackupWriter {
  ready(): void;
  write(text: string): Promise<void>;
}
