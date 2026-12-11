import { z } from 'zod';

import { MAX_CARD_NOTES_LENGTH } from '../constants.ts';
import { OWNED_CARD_DETAILS_EXAMPLE, OWNED_CARD_EXAMPLE } from './examples.ts';
import { CardPurchaseSchema, CardCoreFieldsSchema } from './fields.ts';
import { CardTagSchema } from './tags.ts';
import { OWNED_CARD_PRICE_STATUSES, OwnedCardPriceSchema } from '../../card-pricing/schemas/responses.ts';
import { CurrencySchema } from '../../forex/currencies.ts';
import { ApiCommonDatetime, ApiCountSchema, UuidSchema } from '../../schemas/common.ts';
import { paginatedResponseSchema } from '../../schemas/pagination.ts';
import { cardListPageSchema } from '../list-page.ts';

const OWNED_CARD_PRICE_EXAMPLE = {
  card_id: OWNED_CARD_EXAMPLE.id,
  status: OWNED_CARD_PRICE_STATUSES.UNAVAILABLE,
};

export const CARD_WITH_PRICE_EXAMPLE = { ...OWNED_CARD_EXAMPLE, price: OWNED_CARD_PRICE_EXAMPLE };

const OWNED_CARD_PRICE_UPDATE_EXAMPLE = {
  id: OWNED_CARD_EXAMPLE.id,
  updated_at: OWNED_CARD_EXAMPLE.updated_at,
  purchase_price_change_percent: OWNED_CARD_EXAMPLE.purchase_price_change_percent,
  purchases: OWNED_CARD_EXAMPLE.purchases,
  price: OWNED_CARD_PRICE_EXAMPLE,
};

export const CardSchema = CardCoreFieldsSchema.extend({
  illustrator: z.string().optional(),
  language: z.string().optional(),
  rarity: z.string().optional(),
  english_search_alias: z.string().optional(),
  collection_id: UuidSchema.nullish(),
  allocation_adjustments: ApiCountSchema.optional(),
  id: UuidSchema.meta({
    description: 'Unique card entry identifier',
    example: '550e8400-e29b-41d4-a716-446655440000',
  }),
  notes: z
    .string()
    .max(MAX_CARD_NOTES_LENGTH)
    .nullable()
    .meta({ description: 'Optional notes', example: 'Alternate art' }),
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
  example: OWNED_CARD_EXAMPLE,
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
  example: CARD_WITH_PRICE_EXAMPLE,
});

export const OwnedCardDetailsSchema = z
  .intersection(CardSchema, z.object({ artwork_url: z.url().optional(), content_hash: z.hash('sha256').optional() }))
  .meta({
    $id: 'OwnedCardDetails',
    description: 'An owned card with its cached artwork when available.',
    example: OWNED_CARD_DETAILS_EXAMPLE,
  });

const OwnedCardPriceUpdateSchema = CardSchema.pick({
  id: true,
  updated_at: true,
  illustrator: true,
  display_currency: true,
  purchase_price_change_percent: true,
  purchases: true,
})
  .extend({ price: OwnedCardPriceSchema })
  .meta({
    $id: 'OwnedCardPriceUpdate',
    description: 'Refreshed price and purchase presentation for an owned card.',
    example: OWNED_CARD_PRICE_UPDATE_EXAMPLE,
  });

export const OwnedCardPricesSchema = z
  .object({
    prices: z.array(OwnedCardPriceUpdateSchema),
  })
  .meta({
    $id: 'OwnedCardPrices',
    description: 'Daily price updates for the requested owned cards.',
    example: { prices: [OWNED_CARD_PRICE_UPDATE_EXAMPLE] },
  });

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
  example: {
    entries: [{ ...OWNED_CARD_DETAILS_EXAMPLE, illustrator: 'Eiichiro Oda' }],
    available_set_names: [OWNED_CARD_DETAILS_EXAMPLE.set_name],
    available_illustrators: ['Eiichiro Oda'],
    next_cursor: null,
  },
});

export type CardResponse = z.infer<typeof CardSchema>;

export type CardWithPriceResponse = z.infer<typeof CardWithPriceSchema>;

export type CardsListResponse = z.infer<typeof CardsListResponseSchema>;

export const DeleteCardsResponseSchema = z
  .object({
    deleted_ids: z.array(UuidSchema),
    not_found_ids: z.array(UuidSchema),
  })
  .meta({
    $id: 'DeleteCardsResponse',
    title: 'Delete Cards Response',
    description: 'Owned-card IDs deleted and requested IDs that were unavailable.',
    example: { deleted_ids: [OWNED_CARD_EXAMPLE.id], not_found_ids: ['550e8400-e29b-41d4-a716-446655440013'] },
  });

export type DeleteCardsResponse = z.infer<typeof DeleteCardsResponseSchema>;

export const ExportCardsResponseSchema = paginatedResponseSchema(CardSchema).meta({
  $id: 'ExportCardsResponse',
  title: 'Export Cards Response',
  description: "One page of the authenticated user's owned cards and purchase history",
  example: { entries: [OWNED_CARD_EXAMPLE], next_cursor: null },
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
