import { z } from 'zod';

import {
  BINDER_PAGE_CARDS_EXAMPLE,
  COLLECTION_SUMMARY_EXAMPLE,
  COLLECTION_EXAMPLE,
  COLLECTION_BACKUP_CARD_EXAMPLE,
  COLLECTION_BACKUP_EXAMPLE,
  COLLECTION_BACKUP_WISHLIST_EXAMPLE,
  COLLECTION_READ_EXAMPLE,
} from './examples.ts';
import { CollectionKindSchema, LayoutSchema, RevisionSchema, SlotSchema, WishlistSlotPreviewSchema } from './fields.ts';
import { ImportCardSchema } from '../../cards/schemas/payloads.ts';
import { OwnedCardDetailsSchema } from '../../cards/schemas/responses.ts';
import { ApiCountSchema, UuidSchema } from '../../schemas/common.ts';
import { WishlistCardSchema } from '../../wishlist/schemas/responses.ts';
import { COLLECTION_BACKUP_VERSION, MAX_COLLECTION_NAME_LENGTH } from '../constants.ts';
import { COLLECTION_KIND_RULES } from '../domain/kinds.ts';

export const CollectionSummarySchema = z
  .object({
    id: UuidSchema,
    name: z.string().nonempty().max(MAX_COLLECTION_NAME_LENGTH),
    is_unfiled: z.boolean(),
    kind: CollectionKindSchema,
    dependency_only: z.boolean().optional().meta({
      description: "Marks a backup entry included only as the home of a display's owned cards. Omission means false.",
      example: true,
    }),
    revision: RevisionSchema,
  })
  .meta({
    $id: 'CardCollectionSummary',
    title: 'Card Collection Summary',
    description: 'Collection identity, name, kind, Unfiled status, and revision for browsing collections.',
    example: COLLECTION_SUMMARY_EXAMPLE,
  });

export const CollectionSchema = z.intersection(CollectionSummarySchema, LayoutSchema).meta({
  $id: 'CardCollection',
  title: 'Card Collection',
  description: 'A collection summary with its dimensions and ordered page layout.',
  example: COLLECTION_EXAMPLE,
});

export const CollectionsSchema = z.object({ collections: z.array(CollectionSummarySchema) }).meta({
  $id: 'CardCollections',
  title: 'Card Collections',
  description: "Summaries of the authenticated account's collections, including its Unfiled collection",
  example: {
    collections: [
      { ...COLLECTION_SUMMARY_EXAMPLE, id: '550e8400-e29b-41d4-a716-446655440011', name: 'Unfiled', is_unfiled: true },
      COLLECTION_SUMMARY_EXAMPLE,
    ],
  },
});

export type CollectionSummary = z.infer<typeof CollectionSummarySchema>;

const BackupCardSchema = z.intersection(ImportCardSchema, z.object({ collection_id: UuidSchema })).meta({
  $id: 'CollectionBackupCard',
  title: 'Collection Backup Card',
  description: 'A complete card backup with the owning collection identifier used to restore membership',
  example: COLLECTION_BACKUP_CARD_EXAMPLE,
});

export const BackupWishlistSchema = WishlistCardSchema.omit({ image_url: true })
  .extend({
    origin_image_url: z
      .url({ protocol: /^https?$/ })
      .optional()
      .meta({
        description: 'Original image URL used to restore the printing image when importing the backup.',
        example: COLLECTION_BACKUP_WISHLIST_EXAMPLE.origin_image_url,
      }),
  })
  .meta({
    $id: 'CollectionBackupWishlistPrinting',
    title: 'Collection Backup Wishlist Printing',
    description: 'A Wishlist printing included in a collection backup so its planned slot can be restored.',
    example: COLLECTION_BACKUP_WISHLIST_EXAMPLE,
  });

export const BackupSchema = z
  .object({
    version: z.literal(COLLECTION_BACKUP_VERSION),
    wishlist: z.array(BackupWishlistSchema).optional().meta({
      description: 'Wishlist printings referenced by planned slots in the backed-up collections.',
    }),
    collections: z.array(CollectionSchema),
    cards: z.array(BackupCardSchema),
  })
  .superRefine((backup, context) => {
    const collections = new Map(backup.collections.map(collection => [collection.id, collection]));
    const cards = new Map(backup.cards.map(card => [card.id, card]));
    const wishlist = new Set(backup.wishlist?.map(entry => entry.printing_key));

    const quantities = new Map(
      backup.cards.map(card => [card.id, card.purchases.reduce((sum, p) => sum + p.quantity, 0)]),
    );

    if (
      collections.size !== backup.collections.length ||
      cards.size !== backup.cards.length ||
      wishlist.size !== (backup.wishlist?.length ?? 0) ||
      backup.collections.filter(c => c.is_unfiled).length > 1
    ) {
      context.addIssue({ code: 'custom', message: 'Backup identities must be unique' });
    }

    backup.cards.forEach((card, index) => {
      const home = collections.get(card.collection_id);

      if (home == null || !COLLECTION_KIND_RULES[home.kind].ownsCards) {
        context.addIssue({
          code: 'custom',
          path: ['cards', index, 'collection_id'],
          message: 'Collection is absent from backup',
        });
      }
    });
    backup.collections.forEach((collection, index) => {
      const { ownsCards } = COLLECTION_KIND_RULES[collection.kind];

      if (collection.dependency_only === true && (collection.pages.length !== 0 || !ownsCards)) {
        context.addIssue({ code: 'custom', path: ['collections', index], message: 'Invalid home dependency' });
      }

      const allocated = new Map<string, number>();

      for (const page of collection.pages) {
        for (const slot of page.slots) {
          if (slot.wishlist_printing_key != null && !wishlist.has(slot.wishlist_printing_key)) {
            context.addIssue({
              code: 'custom',
              path: ['collections', index],
              message: 'Wishlist item is absent from backup',
            });
          }

          if (slot.card_id == null) {
            continue;
          }

          allocated.set(slot.card_id, (allocated.get(slot.card_id) ?? 0) + slot.quantity);
          const card = cards.get(slot.card_id);

          if (
            card == null ||
            (ownsCards && card.collection_id !== collection.id) ||
            (allocated.get(slot.card_id) ?? 0) > (quantities.get(slot.card_id) ?? 0)
          ) {
            context.addIssue({
              code: 'custom',
              path: ['collections', index],
              message: 'Slot exceeds owned copies or references an absent card',
            });
          }
        }
      }
    });
  })
  .meta({
    $id: 'CollectionBackup',
    title: 'Collection Backup',
    description: 'A versioned backup of collection layouts, owned cards, purchases, and referenced Wishlist printings.',
    example: COLLECTION_BACKUP_EXAMPLE,
  });

export const ImportBackupResponseSchema = z
  .object({
    imported_count: ApiCountSchema,
    updated_count: ApiCountSchema,
    skipped_count: ApiCountSchema,
    collection_count: ApiCountSchema,
  })
  .meta({
    $id: 'ImportCollectionBackupResult',
    title: 'Import Collection Backup Result',
    description: 'Counts of newly imported, updated, and unchanged cards, and collections processed by the import',
    example: { imported_count: 1, updated_count: 0, skipped_count: 0, collection_count: 1 },
  });

export const BackupPreviewSchema = z
  .object({
    new_collection_count: ApiCountSchema,
    updated_collection_count: ApiCountSchema,
    new_card_count: ApiCountSchema,
    updated_card_count: ApiCountSchema,
    moved_card_count: ApiCountSchema,
  })
  .meta({
    $id: 'CollectionBackupPreview',
    title: 'Collection Backup Preview',
    description: 'Projected collection, card, and membership changes without persisting the backup',
    example: {
      new_collection_count: 1,
      updated_collection_count: 0,
      new_card_count: 1,
      updated_card_count: 0,
      moved_card_count: 0,
    },
  });

export type Collection = z.infer<typeof CollectionSchema>;

export type CollectionBackup = z.infer<typeof BackupSchema>;

export const DeleteCollectionResponseSchema = z.object({ deleted: z.boolean() }).meta({
  $id: 'DeleteCollectionResult',
  title: 'Delete Collection Result',
  description: 'Confirms collection deletion; its cards remain owned and are moved to Unfiled',
  example: { deleted: true },
});

export const BinderPageCardsSchema = z
  .object({
    cards: z.array(OwnedCardDetailsSchema),
    slots: z.array(SlotSchema).optional().meta({ description: 'Saved positions on the page and their contents.' }),
    wishlist: z.array(WishlistSlotPreviewSchema).optional().meta({
      description: "Previews for Wishlist printings referenced by the page's slots.",
    }),
  })
  .meta({
    $id: 'BinderPageCards',
    title: 'Binder Page Cards',
    description: "The page's slot contents, distinct owned-card details, and Wishlist printing previews.",
    example: BINDER_PAGE_CARDS_EXAMPLE,
  });

export const CollectionReadSchema = z
  .intersection(CollectionSchema, z.object({ initial_page: BinderPageCardsSchema.optional() }))
  .meta({
    $id: 'CollectionRead',
    title: 'Collection Read',
    description:
      'A collection with its full layout for editing or its page directory for browsing. Browsing a single-page display also returns the first page contents in initial_page.',
    example: COLLECTION_READ_EXAMPLE,
  });
