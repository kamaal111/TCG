import { compactMap } from '@kamaalio/kamaal/arrays';
import { z } from 'zod';

import { CARD_PURCHASE_EXAMPLE, IMPORT_CARD_EXAMPLE, UPDATE_CARD_EXAMPLE } from './examples.ts';
import { CardPurchaseInputSchema, CardCoreFieldsSchema, CardPurchaseSchema } from './fields.ts';
import { CardTagSelectionsSchema, NewCardTagSchema } from './tags.ts';
import { PrintingSelectionSchema, validatePrintingSelection } from '../../card-pricing/schemas/responses.ts';
import { UuidSchema } from '../../schemas/common.ts';
import { MAX_CARD_NOTES_LENGTH, MAX_CARD_TAGS } from '../constants.ts';
import { CARD_CONDITIONS, MAX_COPIES_PER_CONDITION } from '../types.ts';
import { purchaseQuantities } from '../utils/quantities.ts';

const MAX_CONDITIONS = CARD_CONDITIONS.length;

const CardOwnershipSchema = z.strictObject({
  collection_id: UuidSchema.nullish(),
  tags: CardTagSelectionsSchema.optional(),
  notes: z
    .string()
    .trim()
    .max(MAX_CARD_NOTES_LENGTH)
    .transform(notes => (notes !== '' ? notes : undefined))
    .optional()
    .meta({
      description: 'Optional notes about this owned card',
      example: 'Alternate art',
    }),
  purchases: z
    .array(CardPurchaseInputSchema)
    .nonempty()
    .max(MAX_CONDITIONS * MAX_COPIES_PER_CONDITION)
    .meta({
      description:
        'Complete list of owned purchases. On update, retain IDs to edit purchases, omit IDs to add purchases, and omit existing purchases to remove them. Condition totals are derived from this list.',
    }),
});

function validatePurchases({ purchases }: Pick<UpdateCard, 'purchases'>, context: z.RefinementCtx) {
  const ids = compactMap(purchases, purchase => purchase.id);

  if (new Set(ids).size !== ids.length) {
    context.addIssue({ code: 'custom', path: ['purchases'], message: 'Purchase IDs must be unique' });
  }

  if (purchaseQuantities(purchases).some(({ quantity }) => quantity > MAX_COPIES_PER_CONDITION)) {
    context.addIssue({
      code: 'custom',
      path: ['purchases'],
      message: `Each condition can contain at most ${MAX_COPIES_PER_CONDITION} cards`,
    });
  }
}

const SelectedPrintingSchema = UuidSchema.meta({ description: 'UUID of the selected catalog printing or variant' });

export const CreateCardSchema = CardOwnershipSchema.extend({
  ...PrintingSelectionSchema.shape,
  automatic_placement: z.boolean().optional().meta({
    description:
      'Allow a matching Wishlist slot to choose the owning collection. Use false to keep the specified home. On omission, an explicitly supplied collection_id is kept.',
    example: true,
  }),
})
  .superRefine(validatePurchases)
  .superRefine(validatePrintingSelection)
  .meta({
    $id: 'CreateCard',
    title: 'Create Card',
    description: 'Create an owned card from the selected catalog printing',
    example: {
      priced_card_id: '550e8400-e29b-41d4-a716-446655440000',
      automatic_placement: true,
      notes: 'Alternate art',
      purchases: [{ condition: 'near_mint', quantity: 2, purchase_price: null, currency: null }],
    },
  });

export const UpdateCardSchema = CardOwnershipSchema.superRefine(validatePurchases).meta({
  $id: 'UpdateCard',
  title: 'Update Card',
  description: 'Replace ownership details for an existing card',
  example: UPDATE_CARD_EXAMPLE,
});

export type UpdateCard = z.infer<typeof CardOwnershipSchema>;

export const DeleteCardsSchema = z
  .object({
    card_ids: z.array(UuidSchema).meta({ description: 'Card entries to delete; duplicates are ignored' }),
  })
  .meta({
    $id: 'DeleteCards',
    title: 'Delete Cards',
    description: 'Identifiers of owned cards to delete.',
    example: { card_ids: [IMPORT_CARD_EXAMPLE.id] },
  });

const ImportedCardPurchaseSchema = CardPurchaseSchema.omit({ display_price: true })
  .extend({
    purchase_price: CardPurchaseSchema.shape.purchase_price.optional().default(null),
    currency: CardPurchaseSchema.shape.currency.optional().default(null),
    automatic_price_date: z.iso.date().nullish().default(null).meta({
      description: 'Original market pricing day; requires a purchase price when provided',
      example: '2026-07-20',
    }),
  })
  .superRefine((purchase, context) => {
    if ((purchase.purchase_price == null) !== (purchase.currency == null)) {
      context.addIssue({
        code: 'custom',
        path: ['purchase_price'],
        message: 'Purchase price and currency must be provided together',
      });
    }

    if (purchase.automatic_price_date != null && purchase.purchase_price == null) {
      context.addIssue({
        code: 'custom',
        path: ['automatic_price_date'],
        message: 'Automatic price date requires a purchase price',
      });
    }
  })
  .meta({
    $id: 'ImportedCardPurchase',
    title: 'Imported Card Purchase',
    description: 'A purchase batch restored with its original identifier and cost.',
    example: CARD_PURCHASE_EXAMPLE,
  });

const ImportedCardFieldsSchema = CardOwnershipSchema.extend({
  tags: z.array(NewCardTagSchema).max(MAX_CARD_TAGS).optional(),
  id: UuidSchema.meta({
    description: 'Source card identifier used to create or replace cards owned by the importing account',
    example: '550e8400-e29b-41d4-a716-446655440000',
  }),
  notes: CardOwnershipSchema.shape.notes
    .meta({ description: 'Optional notes preserved from the backup', example: 'Alternate art' })
    .nullable()
    .transform(notes => notes ?? undefined),
  created_at: z.iso.datetime({ offset: true }).meta({
    description: 'Original creation timestamp preserved from the backup',
    example: '2026-07-20T10:30:00.000Z',
  }),
  updated_at: z.iso.datetime({ offset: true }).meta({
    description: 'Original last update timestamp preserved from the backup',
    example: '2026-07-20T10:30:00.000Z',
  }),
  purchases: z
    .array(ImportedCardPurchaseSchema)
    .nonempty()
    .max(MAX_CONDITIONS * MAX_COPIES_PER_CONDITION)
    .meta({ description: 'Purchase batches preserved from the backup, including exact costs and currencies' }),
});

export const ImportCardSchema = z
  .object({ ...ImportedCardFieldsSchema.shape, ...CardCoreFieldsSchema.shape })
  .superRefine(validatePurchases)
  .meta({
    $id: 'ImportCard',
    title: 'Import Card',
    description: 'An owned card from a backup, preserving source identity, timestamps, and purchase history',
    example: IMPORT_CARD_EXAMPLE,
  });

const CSV_IMPORT_CARD_EXAMPLE = {
  ...UPDATE_CARD_EXAMPLE,
  id: IMPORT_CARD_EXAMPLE.id,
  created_at: IMPORT_CARD_EXAMPLE.created_at,
  updated_at: IMPORT_CARD_EXAMPLE.updated_at,
  purchases: IMPORT_CARD_EXAMPLE.purchases,
  priced_card_id: '550e8400-e29b-41d4-a716-446655440010',
};

const CSVImportCardSchema = ImportedCardFieldsSchema.omit({ collection_id: true, tags: true })
  .extend({ priced_card_id: SelectedPrintingSchema })
  .superRefine(validatePurchases)
  .meta({
    $id: 'CSVImportCard',
    title: 'CSV Import Card',
    description: 'A CSV row resolved to a catalog printing with purchases.',
    example: CSV_IMPORT_CARD_EXAMPLE,
  });

export const ImportCardsSchema = z.strictObject({ cards: z.array(CSVImportCardSchema) }).meta({
  $id: 'ImportCards',
  title: 'Import Cards',
  description: 'Import a batch of owned cards with a selected catalog printing for each entry',
  example: { cards: [CSV_IMPORT_CARD_EXAMPLE] },
});

export type ImportCard = z.infer<typeof ImportCardSchema>;
