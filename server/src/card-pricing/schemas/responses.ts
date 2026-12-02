import { z } from 'zod';

import { CARD_CONDITION_MAP, CARD_CONDITIONS, CARD_GAMES } from '../../cards/types.ts';
import { CurrencySchema } from '../../forex/currencies.ts';
import { ApiCommonDatetime, UuidSchema } from '../../schemas/common.ts';
import { paginatedResponseSchema } from '../../schemas/pagination.ts';
import { RarityChoicesSchema } from '../../schemas/rarity-filter.ts';
import { CONDITION_VALUE_BASIS_MAP, QUOTED_CONDITIONS } from '../types.ts';

export const PRICE_HEADLINE_METRICS = { LOWEST_NEAR_MINT: 'lowest_near_mint' } as const;

export const OWNED_CARD_PRICE_STATUSES = {
  PRICED: 'priced',
  NO_MATCH: 'no_match',
  NO_PRICE: 'no_price',
  UNAVAILABLE: 'unavailable',
} as const;

export { CurrencySchema } from '../../forex/currencies.ts';

const AmountSchema = z.number().nonnegative();

const CatalogSetReferenceSchema = z.object({ id: z.string(), name: z.string() });

export const PriceHeadlineSchema = z
  .object({
    amount: AmountSchema.meta({ description: 'Headline market amount', example: 146.69 }),
    currency: CurrencySchema,
    metric: z.literal(Object.values(PRICE_HEADLINE_METRICS)).meta({
      description: 'Raw-market metric used for the headline',
      example: PRICE_HEADLINE_METRICS.LOWEST_NEAR_MINT,
    }),
  })
  .meta({
    $id: 'PriceHeadline',
    title: 'Price Headline',
    description: 'Lowest raw Near Mint market price',
    example: { amount: 146.69, currency: 'USD', metric: PRICE_HEADLINE_METRICS.LOWEST_NEAR_MINT },
  });

const PriceMovementSchema = z
  .object({
    price_change: z.number().meta({ description: 'Absolute market-price change', example: 7.36 }),
    percent_change: z.number().meta({ description: 'Percentage market-price change', example: 4.46 }),
  })
  .meta({
    $id: 'PriceMovement',
    title: 'Price Movement',
    description: 'Market-price movement over a fixed period',
    example: { price_change: 7.36, percent_change: 4.46 },
  });

export const MarketPriceSchema = z
  .object({
    condition: z
      .literal(CARD_CONDITION_MAP.NEAR_MINT)
      .meta({ description: 'Normalized raw-card condition selected for pricing', example: 'near_mint' }),
    currency: CurrencySchema,
    low: AmountSchema.optional().meta({ description: 'Lowest known Near Mint price', example: 146.69 }),
    market: AmountSchema.optional().meta({ description: 'Average Near Mint market price', example: 172.42 }),
    trend_7d: PriceMovementSchema.optional(),
    trend_30d: PriceMovementSchema.optional(),
  })
  .meta({
    $id: 'MarketPrice',
    title: 'Market Price',
    description: 'Provider-neutral raw Near Mint market pricing',
    example: {
      condition: 'near_mint',
      currency: 'USD',
      low: 146.69,
      market: 172.42,
      trend_7d: { price_change: 7.36, percent_change: 4.46 },
      trend_30d: { price_change: 13.88, percent_change: 8.75 },
    },
  });

const ConditionPriceSchema = z
  .object({
    condition: z.enum(QUOTED_CONDITIONS),
    currency: CurrencySchema,
    low: AmountSchema.optional(),
    market: AmountSchema.optional(),
    trend_7d: PriceMovementSchema.optional(),
    trend_30d: PriceMovementSchema.optional(),
  })
  .meta({ $id: 'ConditionPrice', title: 'Condition Price' });

const GradedPriceSchema = z
  .object({
    company: z.string().nonempty(),
    grade: z.number().positive(),
    currency: CurrencySchema,
    low: AmountSchema.optional(),
    market: AmountSchema.optional(),
    population: z.int().nonnegative().optional().meta({ description: 'Number of cards reported at this grade' }),
  })
  .meta({ $id: 'GradedPrice', title: 'Graded Price' });

const ConditionValueSchema = z
  .object({
    condition: z.enum(CARD_CONDITIONS),
    currency: CurrencySchema,
    amount: AmountSchema,
    basis: z.enum(Object.values(CONDITION_VALUE_BASIS_MAP)),
    conversion_unavailable: z.boolean().optional(),
  })
  .meta({ $id: 'ConditionValue', title: 'Condition Value' });

const OwnedValuationSchema = z
  .object({
    amount: AmountSchema,
    currency: CurrencySchema,
    estimated: z.boolean(),
    conversion_unavailable: z.boolean(),
    purchase_price_change_percent: z.number().optional(),
  })
  .meta({ $id: 'OwnedValuation', title: 'Owned Valuation' });

const quotePricingFields = {
  condition_prices: z.array(ConditionPriceSchema).optional(),
  condition_values: z.array(ConditionValueSchema).optional(),
  graded_prices: z.array(GradedPriceSchema).optional(),
};

export const PricedCardDisplaySchema = z
  .object({
    preferred_currency: CurrencySchema,
    conversion_unavailable: z.boolean(),
    headline: PriceHeadlineSchema.optional(),
    headline_text: z.string().optional().meta({
      description:
        'Headline amount, or an inline range for the complete variant group in search, formatted using Accept-Language (en-US fallback)',
      example: '€2.50–€7.25',
    }),
    market: MarketPriceSchema.optional(),
    ...quotePricingFields,
  })
  .meta({ $id: 'PricedCardDisplay', title: 'Priced Card Display' });

export const PrintingKeySchema = z.string().regex(/^[0-9a-f]{64}$/);

export const PricedCardSchema = z
  .object({
    id: UuidSchema.meta({
      description: 'Stable identifier for this priced-card record',
      example: '550e8400-e29b-41d4-a716-446655440000',
    }),
    printing_key: PrintingKeySchema.optional(),
    catalog_sets: z.array(CatalogSetReferenceSchema).optional(),
    is_wishlisted: z.boolean().optional().meta({ description: 'Whether the search result is saved by this account' }),
    game: z.enum(CARD_GAMES).meta({ description: 'Trading card game', example: 'pokemon' }),
    name: z.string().meta({ description: 'Card name', example: 'Giratina VSTAR' }),
    set_name: z.string().optional().meta({ description: 'Set name when provided', example: 'Crown Zenith' }),
    card_number: z.string().meta({ description: 'Card number', example: 'GG69' }),
    illustrator: z.string().optional().meta({ description: 'Illustrator when provided', example: 'Mitsuhiro Arita' }),
    english_search_alias: z.string().optional().meta({ description: 'English name when supplied for this printing' }),
    variant_name: z.string().optional().meta({ description: 'Collectible variant name when provided' }),
    rarity: z.string().optional().meta({ description: 'Card rarity when provided', example: 'Secret Rare' }),
    image_url: z.url().optional().meta({
      description: 'Card image URL when provided',
      example:
        'https://api.example.com/app-api/images/388ea8083139de09f6374e248a853ecc948fe558f745a9262531eab57e52d11d',
    }),
    headline: PriceHeadlineSchema.optional(),
    market: MarketPriceSchema.optional(),
    ...quotePricingFields,
    display: PricedCardDisplaySchema.optional(),
    priced_on: ApiCommonDatetime.meta({
      description: 'UTC pricing date',
      example: '2026-07-23T00:00:00.000Z',
    }),
    fetched_at: ApiCommonDatetime.meta({
      description: 'Time the price was fetched from the configured source',
      example: '2026-07-23T10:30:00.000Z',
    }),
  })
  .meta({
    $id: 'PricedCard',
    title: 'Priced Card',
    description: 'A trading card with normalized daily market pricing',
    example: {
      id: '550e8400-e29b-41d4-a716-446655440000',
      game: 'pokemon',
      name: 'Giratina VSTAR',
      card_number: 'GG69',
      rarity: 'Secret Rare',
      headline: { amount: 146.69, currency: 'USD', metric: PRICE_HEADLINE_METRICS.LOWEST_NEAR_MINT },
      market: {
        condition: 'near_mint',
        currency: 'USD',
        low: 146.69,
        market: 172.42,
        trend_7d: { price_change: 7.36, percent_change: 4.46 },
        trend_30d: { price_change: 13.88, percent_change: 8.75 },
      },
      priced_on: '2026-07-23T00:00:00.000Z',
      fetched_at: '2026-07-23T10:30:00.000Z',
    },
  });

export const PricingSearchResponseSchema = paginatedResponseSchema(PricedCardSchema)
  .extend({ available_rarities: RarityChoicesSchema })
  .meta({
    $id: 'PricingSearchResponse',
    title: 'Pricing Search Response',
    description: 'Card pricing search results in match order',
    example: { entries: [], next_cursor: null },
  });

export const OwnedCardPriceSchema = z
  .object({
    card_id: UuidSchema.meta({
      description: 'Owned card identifier',
      example: '550e8400-e29b-41d4-a716-446655440000',
    }),
    status: z.enum(Object.values(OWNED_CARD_PRICE_STATUSES)).meta({
      description:
        'Pricing result for the owned card; unavailable means pricing could not be fetched because of a lock timeout or provider failure.',
      example: OWNED_CARD_PRICE_STATUSES.PRICED,
    }),
    priced_card: PricedCardSchema.optional(),
    valuation: OwnedValuationSchema.optional(),
  })
  .meta({
    $id: 'OwnedCardPrice',
    title: 'Owned Card Price',
    description: 'Daily pricing result for one owned card',
    example: {
      card_id: '550e8400-e29b-41d4-a716-446655440000',
      status: 'priced',
    },
  });

export type ConditionPriceResponse = z.infer<typeof ConditionPriceSchema>;

export type ConditionValueResponse = z.infer<typeof ConditionValueSchema>;

export type OwnedValuationResponse = z.infer<typeof OwnedValuationSchema>;

export type PricedCardResponse = z.infer<typeof PricedCardSchema>;

export type OwnedCardPriceResponse = z.infer<typeof OwnedCardPriceSchema>;
