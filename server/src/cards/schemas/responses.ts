import { z } from 'zod';

import { CardPurchaseSchema, CardCoreFieldsSchema } from './fields.ts';
import { CardTagSchema } from './tags.ts';
import { OwnedCardPriceSchema } from '../../card-pricing/schemas/responses.ts';
import { CurrencySchema } from '../../forex/currencies.ts';
import { ApiCommonDatetime, ApiCountSchema, UuidSchema } from '../../schemas/common.ts';
import { paginatedResponseSchema } from '../../schemas/pagination.ts';
import { cardListPageSchema } from '../list-page.ts';

export const CardSchema = CardCoreFieldsSchema.extend({
  illustrator: z.string().optional(),
  rarity: z.string().optional(),
  english_search_alias: z.string().optional(),
  collection_id: UuidSchema.nullish(),
  allocation_adjustments: ApiCountSchema.optional(),
  id: UuidSchema.meta({
    description: 'Unique card entry identifier',
    example: '550e8400-e29b-41d4-a716-446655440000',
  }),
  notes: z.string().max(2000).nullable().meta({ description: 'Optional notes', example: 'Alternate art' }),
  tags: z.array(CardTagSchema).optional(),
  purchases: z.array(CardPurchaseSchema),
  purchase_price_change_percent: z.number().nullable(),
  display_currency: CurrencySchema.optional(),
  created_at: ApiCommonDatetime.meta({
    description: 'Creation timestamp',
    example: '2026-07-20T10:30:00.000Z',
  }),
  updated_at: ApiCommonDatetime.meta({
    description: 'Last update timestamp',
    example: '2026-07-20T10:30:00.000Z',
  }),
}).meta({
  $id: 'Card',
  title: 'Card',
  description: 'An owned trading card entry',
  example: {
    id: '550e8400-e29b-41d4-a716-446655440000',
    game: 'one_piece',
    name: 'Monkey D. Luffy',
    set_name: 'Romance Dawn',
    card_number: 'OP01-003',
    notes: null,
    purchases: [
      {
        id: '550e8400-e29b-41d4-a716-446655440001',
        condition: 'near_mint',
        quantity: 2,
        purchase_price: null,
        currency: null,
        automatic_price_date: null,
      },
    ],
    purchase_price_change_percent: null,
    created_at: '2026-07-20T10:30:00.000Z',
    updated_at: '2026-07-20T10:30:00.000Z',
  },
});

/**
 * An owned card together with its price.
 *
 * Written as an intersection rather than an extension so the document composes it from the `Card`
 * component instead of repeating every field.
 */
export const CardWithPriceSchema = z.intersection(CardSchema, z.object({ price: OwnedCardPriceSchema })).meta({
  $id: 'CardWithPrice',
  title: 'Card With Price',
  description: 'An owned trading card entry with its freshly refreshed price',
  example: {
    id: '550e8400-e29b-41d4-a716-446655440000',
    game: 'one_piece',
    name: 'Monkey D. Luffy',
    set_name: 'Romance Dawn',
    card_number: 'OP01-003',
    notes: null,
    purchases: [
      {
        id: '550e8400-e29b-41d4-a716-446655440001',
        condition: 'near_mint',
        quantity: 2,
        purchase_price: null,
        currency: null,
        automatic_price_date: null,
      },
    ],
    purchase_price_change_percent: null,
    created_at: '2026-07-20T10:30:00.000Z',
    updated_at: '2026-07-20T10:30:00.000Z',
    price: { card_id: '550e8400-e29b-41d4-a716-446655440000', status: 'priced' },
  },
});

export const OwnedCardDetailsSchema = z
  .intersection(CardSchema, z.object({ artwork_url: z.url().optional(), content_hash: z.hash('sha256').optional() }))
  .meta({ $id: 'OwnedCardDetails' });

const OwnedCardPriceUpdateSchema = CardSchema.pick({
  id: true,
  updated_at: true,
  illustrator: true,
  display_currency: true,
  purchase_price_change_percent: true,
  purchases: true,
})
  .extend({ price: OwnedCardPriceSchema })
  .meta({ $id: 'OwnedCardPriceUpdate' });

export const OwnedCardPricesSchema = z
  .object({
    prices: z.array(OwnedCardPriceUpdateSchema),
  })
  .meta({ $id: 'OwnedCardPrices' });

export type OwnedCardPriceUpdate = z.infer<typeof OwnedCardPriceUpdateSchema>;

const OwnedCardListPageSchema = cardListPageSchema(OwnedCardDetailsSchema, CardCoreFieldsSchema.shape.set_name);

export const CardsListResponseSchema = OwnedCardListPageSchema.extend({
  entries: OwnedCardListPageSchema.shape.entries.meta({ description: 'Owned card entries, newest first' }),
  available_illustrators: OwnedCardListPageSchema.shape.available_illustrators.meta({
    description: 'Known illustrators in the owned game/collection scope, independent of other filters and pagination',
  }),
  available_set_names: OwnedCardListPageSchema.shape.available_set_names.meta({
    description: 'Distinct owned set names in alphabetical order, scoped by game but independent of the set filter',
  }),
}).meta({
  $id: 'CardsListResponse',
  title: 'Cards List Response',
  description: "One page of the authenticated user's card collection with complete game-scoped set choices",
  example: { entries: [], available_set_names: [], available_illustrators: [], next_cursor: null },
});

export type CardResponse = z.infer<typeof CardSchema>;

export type CardWithPriceResponse = z.infer<typeof CardWithPriceSchema>;

export type CardsListResponse = z.infer<typeof CardsListResponseSchema>;

export const DeleteCardsResponseSchema = z
  .object({
    deleted_ids: z.array(UuidSchema),
    not_found_ids: z.array(UuidSchema),
  })
  .meta({ $id: 'DeleteCardsResponse', title: 'Delete Cards Response' });

export type DeleteCardsResponse = z.infer<typeof DeleteCardsResponseSchema>;

export const ExportCardsResponseSchema = paginatedResponseSchema(CardSchema).meta({
  $id: 'ExportCardsResponse',
  title: 'Export Cards Response',
  description: "One page of the authenticated user's owned cards and purchase history",
  example: {
    next_cursor: null,
    entries: [
      {
        id: '550e8400-e29b-41d4-a716-446655440000',
        game: 'one_piece',
        name: 'Monkey D. Luffy',
        set_name: 'Romance Dawn',
        card_number: 'OP01-003',
        notes: 'Alternate art',
        purchases: [
          {
            id: '550e8400-e29b-41d4-a716-446655440001',
            condition: 'near_mint',
            quantity: 2,
            purchase_price: '2.500000',
            currency: 'USD',
            automatic_price_date: '2026-07-20',
          },
        ],
        purchase_price_change_percent: null,
        created_at: '2026-07-20T10:30:00.000Z',
        updated_at: '2026-07-20T10:30:00.000Z',
      },
    ],
  },
});

export const ImportCardsResponseSchema = z
  .object({
    allocation_adjustments: ApiCountSchema.optional(),
    imported_count: ApiCountSchema.meta({ description: 'Number of newly imported cards', example: 1 }),
    updated_count: ApiCountSchema.meta({
      description: 'Number of changed owned cards replaced, including their complete purchases',
      example: 1,
    }),
    skipped_count: ApiCountSchema.meta({
      description: 'Number of unchanged cards or repeated input identifiers skipped',
      example: 0,
    }),
  })
  .meta({
    $id: 'ImportCardsResponse',
    title: 'Import Cards Response',
    description: 'Counts of new, replaced, and unchanged cards',
    example: { imported_count: 1, updated_count: 1, skipped_count: 0 },
  });

export type ImportCardsResponse = z.infer<typeof ImportCardsResponseSchema>;
