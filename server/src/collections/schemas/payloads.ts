import { z } from 'zod';

import {
  BINDER_LAYOUT_EXAMPLE,
  COLLECTION_BACKUP_EXAMPLE,
  COLLECTION_SUMMARY_EXAMPLE,
  CREATE_DISPLAY_EXAMPLE,
  WISHLIST_SLOT_EXAMPLE,
} from './examples.ts';
import { CollectionKindSchema, LayoutSchema, RevisionSchema, SlotSchema } from './fields.ts';
import { BackupSchema } from './responses.ts';
import { UuidSchema } from '../../schemas/common.ts';
import { MAX_COLLECTION_NAME_LENGTH } from '../constants.ts';
import { COLLECTION_KIND_RULES } from '../domain/kinds.ts';
import type { CollectionPolicy } from '../types.ts';

const CollectionNameSchema = z.object({ name: z.string().trim().nonempty().max(MAX_COLLECTION_NAME_LENGTH) });

export const CreateCollectionSchema = CollectionNameSchema.extend({
  kind: CollectionKindSchema,
  layout: LayoutSchema.optional(),
})
  .refine(({ kind, layout }) => {
    const { fixedPageCount } = COLLECTION_KIND_RULES[kind];

    return fixedPageCount == null ? layout == null : layout?.pages.length === fixedPageCount;
  }, 'Invalid initial layout for this collection kind')
  .meta({
    $id: 'CreateCollection',
    title: 'Create Collection',
    description: 'Creates a regular collection with no layout or a display with exactly one initial page.',
    example: CREATE_DISPLAY_EXAMPLE,
  });

export const UpdateCollectionSchema = z
  .intersection(CollectionNameSchema, z.object({ revision: RevisionSchema }))
  .meta({
    $id: 'UpdateCollection',
    title: 'Update Collection',
    description: 'Rename a collection using its current revision; a stale revision returns a conflict',
    example: { name: COLLECTION_SUMMARY_EXAMPLE.name, revision: COLLECTION_SUMMARY_EXAMPLE.revision },
  });

export function createCollectionRequestSchemas(policy: CollectionPolicy) {
  return {
    backup: BackupSchema.safeExtend({
      collections: BackupSchema.shape.collections.max(policy.COLLECTION_MAX_COLLECTIONS),
      cards: BackupSchema.shape.cards.max(policy.COLLECTION_MAX_CARDS),
    }).meta({
      $id: 'ImportCollectionBackup',
      title: 'Import Collection Backup',
      description: 'A complete backup to preview or merge, subject to the configured request and collection budgets',
      example: COLLECTION_BACKUP_EXAMPLE,
    }),
    layout: z
      .intersection(
        LayoutSchema,
        z.object({
          revision: RevisionSchema,
          move_from_unfiled_card_id: UuidSchema.optional().meta({
            description:
              'Move this owned unfiled entry into the named collection atomically with its placement in the submitted layout. All owned copies move; only submitted quantities are placed.',
          }),
          pages: LayoutSchema.shape.pages.max(policy.COLLECTION_MAX_PAGES).optional(),
        }),
      )
      .superRefine((layout, context) => {
        if (
          layout.move_from_unfiled_card_id != null &&
          !layout.pages.some(page => page.slots.some(slot => slot.card_id === layout.move_from_unfiled_card_id))
        ) {
          context.addIssue({
            code: 'custom',
            path: ['move_from_unfiled_card_id'],
            message: 'The moved card must occupy a slot.',
          });
        }
      })
      .meta({
        $id: 'SaveBinderLayout',
        title: 'Save Binder Layout',
        description:
          'Atomically replace dimensions and ordered pages using the current collection revision; omitted slots are cleared',
        example: { ...BINDER_LAYOUT_EXAMPLE, revision: COLLECTION_SUMMARY_EXAMPLE.revision },
      }),
    export: z
      .object({
        collection_ids: z.array(UuidSchema).nonempty().max(policy.COLLECTION_MAX_COLLECTIONS).optional(),
      })
      .meta({
        $id: 'ExportCollections',
        title: 'Export Collections',
        description:
          'Select owned collection identifiers for a complete backup; omit collection_ids to export all collections',
        example: { collection_ids: [COLLECTION_SUMMARY_EXAMPLE.id] },
      }),
  };
}

export type SaveLayout = z.infer<ReturnType<typeof createCollectionRequestSchemas>['layout']>;

export const SaveSlotSchema = z.object({ revision: RevisionSchema, slot: SlotSchema }).meta({
  $id: 'SaveCollectionSlot',
  title: 'Save Collection Slot',
  description: 'Replaces the contents at one page position using the current collection revision.',
  example: { revision: COLLECTION_SUMMARY_EXAMPLE.revision, slot: WISHLIST_SLOT_EXAMPLE },
});

export type SaveSlot = z.infer<typeof SaveSlotSchema>;
