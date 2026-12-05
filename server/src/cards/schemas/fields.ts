import { z } from 'zod';

import { CARD_PURCHASE_EXAMPLE, CARD_PURCHASE_INPUT_EXAMPLE, PURCHASE_DISPLAY_PRICE_EXAMPLE } from './examples.ts';
import { CurrencySchema, NullableCurrencySchema } from '../../forex/currencies.ts';
import { UuidSchema } from '../../schemas/common.ts';
import { CARD_CONDITIONS, CARD_GAMES, MAX_COPIES_PER_CONDITION } from '../types.ts';

export const CardCoreFieldsSchema = z.object({
  game: z.enum(CARD_GAMES).meta({ description: 'Trading card game', example: 'one_piece' }),
  name: z.string().nonempty().max(200).meta({ description: 'Card name', example: 'Monkey D. Luffy' }),
  set_name: z.string().max(200).meta({ description: 'Set name, empty when unavailable', example: 'Romance Dawn' }),
  card_number: z.string().nonempty().max(50).meta({ description: 'Card number', example: 'OP01-003' }),
});

export const CardConditionQuantitySchema = z
  .object({
    condition: z.enum(CARD_CONDITIONS).meta({ description: 'Condition of the owned copies', example: 'near_mint' }),
    quantity: z
      .number()
      .int()
      .min(1)
      .max(MAX_COPIES_PER_CONDITION)
      .meta({ description: 'Number of copies owned in this condition', example: 2 }),
  })
  .meta({
    $id: 'CardConditionQuantity',
    title: 'Card Condition Quantity',
    description: 'Quantity owned for one card condition',
    example: { condition: 'near_mint', quantity: 2 },
  });

export const PurchaseAmountSchema = z
  .string()
  .regex(/^(?:0|[1-9]\d{0,13})(?:\.\d{1,6})?$/)
  .meta({
    description: 'Nonnegative price per card, as an exact decimal with at most six fractional digits',
    example: '2.50',
  });

const CardPurchaseFieldsSchema = z.object({
  id: UuidSchema.optional(),
  condition: CardConditionQuantitySchema.shape.condition,
  quantity: CardConditionQuantitySchema.shape.quantity,
  purchase_price: PurchaseAmountSchema.nullable(),
  currency: NullableCurrencySchema,
});

export const CardPurchaseInputSchema = CardPurchaseFieldsSchema.extend({
  automatic_price_date: z.iso
    .date()
    .nullish()
    .meta({ description: 'Pricing day for an automatic cost on a new batch' }),
})
  .refine(batch => (batch.purchase_price == null) === (batch.currency == null), {
    message: 'Purchase price and currency must be provided together',
    path: ['purchase_price'],
  })
  .refine(batch => batch.automatic_price_date == null || (batch.id == null && batch.purchase_price != null), {
    message: 'Automatic price date requires a purchase price on a new batch',
    path: ['automatic_price_date'],
  })
  .meta({
    $id: 'CardPurchaseInput',
    title: 'Card Purchase Input',
    description: 'Copies and cost for a new or edited purchase batch.',
    example: CARD_PURCHASE_INPUT_EXAMPLE,
  });

export const CardPurchaseSchema = CardPurchaseFieldsSchema.extend({
  id: UuidSchema,
  automatic_price_date: z.string().nullable().meta({
    description: 'Market pricing day used to automatically fill the purchase price',
  }),
  display_price: z
    .object({
      amount: z.string().meta({
        description: 'Exact decimal purchase amount per card in the display currency',
        example: '10.250000',
      }),
      amount_text: z.string().meta({
        description: 'Purchase amount per card formatted using Accept-Language',
        example: '€10.25',
      }),
      currency: CurrencySchema,
      conversion_unavailable: z.boolean(),
    })
    .meta({
      $id: 'PurchaseDisplayPrice',
      title: 'Purchase Display Price',
      description: 'Purchase cost per copy in the display currency.',
      example: PURCHASE_DISPLAY_PRICE_EXAMPLE,
    })
    .optional(),
}).meta({
  $id: 'CardPurchase',
  title: 'Card Purchase',
  description: 'A stored purchase batch with its stable identifier.',
  example: CARD_PURCHASE_EXAMPLE,
});
