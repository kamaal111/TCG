import { CreateCardSchema, ImportCardSchema, ImportCardsSchema } from '../../cards/schemas/payloads.ts';
import { DEFAULT_COLLECTION_POLICY } from '../../config.ts';
import { PopulatedExampleSchema } from '../../tests/openapi-examples.ts';
import { WishlistCardSchema } from '../../wishlist/schemas/responses.ts';
import { CollectionKindSchema, LayoutSchema, SlotSchema, WishlistSlotPreviewSchema } from '../schemas/fields.ts';
import {
  CreateCollectionSchema,
  SaveSlotSchema,
  UpdateCollectionSchema,
  createCollectionRequestSchemas,
} from '../schemas/payloads.ts';
import {
  BackupPreviewSchema,
  BackupSchema,
  BackupWishlistSchema,
  BinderPageCardsSchema,
  CollectionReadSchema,
  CollectionSchema,
  CollectionSummarySchema,
  CollectionsSchema,
  DeleteCollectionResponseSchema,
  ImportBackupResponseSchema,
} from '../schemas/responses.ts';

const SCHEMAS = [
  CreateCardSchema,
  ImportCardSchema,
  ImportCardsSchema,
  CollectionKindSchema,
  LayoutSchema,
  SlotSchema,
  WishlistCardSchema,
  WishlistSlotPreviewSchema,
  CreateCollectionSchema,
  UpdateCollectionSchema,
  CollectionSchema,
  CollectionSummarySchema,
  CollectionsSchema,
  BackupSchema,
  BackupWishlistSchema,
  ImportBackupResponseSchema,
  BackupPreviewSchema,
  DeleteCollectionResponseSchema,
  BinderPageCardsSchema,
  CollectionReadSchema,
  SaveSlotSchema,
  ...Object.values(createCollectionRequestSchemas(DEFAULT_COLLECTION_POLICY)),
];

test.each(SCHEMAS.map(schema => ({ name: schema.meta()?.$id, schema })))(
  'documents $name with a description and a valid example',
  ({ schema }) => {
    const metadata = schema.meta();

    expect(metadata?.description).toEqual(expect.stringMatching(/\S/));
    expect(schema.safeParse(metadata?.example).success).toBe(true);
    expect(PopulatedExampleSchema.safeParse(metadata?.example).success).toBe(true);
  },
);
