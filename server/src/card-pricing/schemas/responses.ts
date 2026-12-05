import { z } from 'zod';

import { CATALOG_PRINTING_EXAMPLE } from './examples.ts';
import { CARD_CONDITION_MAP, CARD_CONDITIONS, CARD_GAMES } from '../../cards/types.ts';
import { CurrencySchema } from '../../forex/currencies.ts';
import { ApiCommonDatetime, ApiCountSchema, UuidSchema } from '../../schemas/common.ts';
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

const HEADLINE_EXAMPLE = { amount: 146.69, currency: 'USD', metric: PRICE_HEADLINE_METRICS.LOWEST_NEAR_MINT } as const;

const MARKET_PRICE_EXAMPLE = {
  condition: CARD_CONDITION_MAP.NEAR_MINT,
  currency: 'USD',
  low: 146.69,
  market: 172.42,
  trend_7d: { price_change: 7.36, percent_change: 4.46 },
} as const;

const CONDITION_PRICE_EXAMPLE = {
  ...MARKET_PRICE_EXAMPLE,
  condition: CARD_CONDITION_MAP.EXCELLENT,
  low: 112.35,
  market: 128.5,
} as const;

const CONDITION_VALUE_EXAMPLE = {
  condition: CARD_CONDITION_MAP.EXCELLENT,
  currency: 'USD',
  amount: 128.5,
  basis: CONDITION_VALUE_BASIS_MAP.MARKET,
} as const;

const GRADED_PRICE_EXAMPLE = {
  company: 'PSA',
  grade: 9,
  currency: 'USD',
  low: 165,
  market: 180,
  population: 1200,
} as const;

const MOVEMENT_TEXT_EXAMPLE = { price_change_text: '+$7.36' };
const MARKET_QUOTE_TEXT_EXAMPLE = { low_text: '$146.69', market_text: '$172.42', trend_7d: MOVEMENT_TEXT_EXAMPLE };
const DISPLAY_HEADLINE_EXAMPLE = { ...HEADLINE_EXAMPLE, amount_text: '$146.69' };

const DISPLAY_MARKET_EXAMPLE = {
  ...MARKET_PRICE_EXAMPLE,
  ...MARKET_QUOTE_TEXT_EXAMPLE,
  trend_7d: { ...MARKET_PRICE_EXAMPLE.trend_7d, ...MOVEMENT_TEXT_EXAMPLE },
};

const DISPLAY_CONDITION_EXAMPLE = {
  ...CONDITION_PRICE_EXAMPLE,
  low_text: '$112.35',
  market_text: '$128.50',
  trend_7d: { ...CONDITION_PRICE_EXAMPLE.trend_7d, ...MOVEMENT_TEXT_EXAMPLE },
};

const DISPLAY_VALUE_EXAMPLE = { ...CONDITION_VALUE_EXAMPLE, amount_text: '$128.50' };
const DISPLAY_GRADED_EXAMPLE = { ...GRADED_PRICE_EXAMPLE, low_text: '$165.00', market_text: '$180.00' };

const PRICED_CARD_EXAMPLE = {
  ...CATALOG_PRINTING_EXAMPLE,
  rarity: 'Secret Rare',
  headline: HEADLINE_EXAMPLE,
  market: MARKET_PRICE_EXAMPLE,
} as const;

const AmountSchema = z.number().nonnegative();

const quoteDisplayTextFields = {
  low_text: z.string().optional().meta({
    description: 'Lowest quoted price formatted using Accept-Language when a low quote exists',
    example: '$146.69',
  }),
  market_text: z.string().optional().meta({
    description: 'Average market price formatted using Accept-Language when a market quote exists',
    example: '$172.42',
  }),
};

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
    example: HEADLINE_EXAMPLE,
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
    example: MARKET_PRICE_EXAMPLE,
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
  .meta({
    $id: 'ConditionPrice',
    title: 'Condition Price',
    description: 'Raw market quotes for one card condition.',
    example: CONDITION_PRICE_EXAMPLE,
  });

const GradedPriceSchema = z
  .object({
    company: z.string().nonempty(),
    grade: z.number().positive(),
    currency: CurrencySchema,
    low: AmountSchema.optional(),
    market: AmountSchema.optional(),
    population: z.int().nonnegative().optional().meta({ description: 'Number of cards reported at this grade' }),
  })
  .meta({
    $id: 'GradedPrice',
    title: 'Graded Price',
    description: 'Market quotes and population for a grading company and grade.',
    example: GRADED_PRICE_EXAMPLE,
  });

const ConditionValueSchema = z
  .object({
    condition: z.enum(CARD_CONDITIONS),
    currency: CurrencySchema,
    amount: AmountSchema,
    basis: z.enum(Object.values(CONDITION_VALUE_BASIS_MAP)),
    conversion_unavailable: z.boolean().optional(),
  })
  .meta({
    $id: 'ConditionValue',
    title: 'Condition Value',
    description: 'Estimated value per raw card for a given condition and basis.',
    example: CONDITION_VALUE_EXAMPLE,
  });

const OwnedValuationSchema = z
  .object({
    amount: AmountSchema,
    amount_text: z.string().meta({
      description: 'Total value of the owned copies formatted using Accept-Language',
      example: '$257.00',
    }),
    currency: CurrencySchema,
    estimated: z.boolean(),
    conversion_unavailable: z.boolean(),
    purchase_price_change_percent: z.number().optional(),
  })
  .meta({
    $id: 'OwnedValuation',
    title: 'Owned Valuation',
    description: 'Estimated total value of the owned copies in the display currency.',
    example: { amount: 257, amount_text: '$257.00', currency: 'USD', estimated: true, conversion_unavailable: false },
  });

const DisplayPriceHeadlineSchema = z
  .intersection(
    PriceHeadlineSchema,
    z.object({
      amount_text: z.string().meta({
        description: 'Headline price for this printing formatted using Accept-Language',
        example: '$146.69',
      }),
    }),
  )
  .meta({
    $id: 'DisplayPriceHeadline',
    title: 'Display Price Headline',
    description: 'Market headline with its localized display amount.',
    example: DISPLAY_HEADLINE_EXAMPLE,
  });

const PriceMovementTextSchema = z
  .object({
    price_change_text: z.string().meta({
      description: 'Signed monetary price change for the period formatted using Accept-Language',
      example: '-$7.36',
    }),
  })
  .meta({
    $id: 'PriceMovementText',
    title: 'Price Movement Text',
    description: 'A localized monetary change for a pricing period.',
    example: MOVEMENT_TEXT_EXAMPLE,
  });

const PriceQuoteTextSchema = z
  .object({
    ...quoteDisplayTextFields,
    trend_7d: PriceMovementTextSchema.optional(),
    trend_30d: PriceMovementTextSchema.optional(),
  })
  .meta({
    $id: 'PriceQuoteText',
    title: 'Price Quote Text',
    description: 'Localized labels for low, market, and historical price quotes.',
    example: MARKET_QUOTE_TEXT_EXAMPLE,
  });

const DisplayMarketPriceSchema = z.intersection(MarketPriceSchema, PriceQuoteTextSchema).meta({
  $id: 'DisplayMarketPrice',
  title: 'Display Market Price',
  description: 'Raw Near Mint market prices with localized display labels.',
  example: DISPLAY_MARKET_EXAMPLE,
});

const DisplayConditionPriceSchema = z.intersection(ConditionPriceSchema, PriceQuoteTextSchema).meta({
  $id: 'DisplayConditionPrice',
  title: 'Display Condition Price',
  description: 'A raw condition quote with localized display labels.',
  example: DISPLAY_CONDITION_EXAMPLE,
});

const DisplayConditionValueSchema = z
  .intersection(
    ConditionValueSchema,
    z.object({
      amount_text: z.string().meta({
        description: 'Estimated value for this condition formatted using Accept-Language',
        example: '$128.50',
      }),
    }),
  )
  .meta({
    $id: 'DisplayConditionValue',
    title: 'Display Condition Value',
    description: 'Estimated condition value with a localized display amount.',
    example: DISPLAY_VALUE_EXAMPLE,
  });

const DisplayGradedPriceSchema = z.intersection(GradedPriceSchema, z.object(quoteDisplayTextFields)).meta({
  $id: 'DisplayGradedPrice',
  title: 'Display Graded Price',
  description: 'A graded market quote with localized display labels.',
  example: DISPLAY_GRADED_EXAMPLE,
});

export const PricedCardDisplaySchema = z
  .object({
    preferred_currency: CurrencySchema,
    conversion_unavailable: z.boolean(),
    headline: DisplayPriceHeadlineSchema.optional(),
    priced_on_text: z.string().meta({
      description: 'UTC pricing day formatted using Accept-Language',
      example: 'Jul 23, 2026',
    }),
    fetched_at_text: z.string().meta({
      description:
        'Fetch timestamp formatted using Accept-Language and TCG-Time-Zone, with UTC as the time-zone fallback',
      example: 'Jul 23, 2026, 10:30 AM',
    }),
    headline_text: z.string().optional().meta({
      description:
        'Headline amount, or an inline range for the complete variant group in search, formatted using Accept-Language (en-US fallback)',
      example: '€2.50–€7.25',
    }),
    market: DisplayMarketPriceSchema.optional(),
    condition_prices: z.array(DisplayConditionPriceSchema).optional(),
    condition_values: z.array(DisplayConditionValueSchema).optional(),
    graded_prices: z.array(DisplayGradedPriceSchema).optional(),
  })
  .meta({
    $id: 'PricedCardDisplay',
    title: 'Priced Card Display',
    description: 'Localized amounts and dates for a priced printing.',
    example: {
      preferred_currency: 'USD',
      conversion_unavailable: false,
      headline: DISPLAY_HEADLINE_EXAMPLE,
      priced_on_text: 'Jul 23, 2026',
      fetched_at_text: 'Jul 23, 2026, 10:30 AM',
      market: DISPLAY_MARKET_EXAMPLE,
      condition_prices: [DISPLAY_CONDITION_EXAMPLE],
      condition_values: [DISPLAY_VALUE_EXAMPLE],
      graded_prices: [DISPLAY_GRADED_EXAMPLE],
    },
  });

export const PrintingKeySchema = z.string().regex(/^[0-9a-f]{64}$/);

export const CatalogPrintingReferenceSchema = z
  .strictObject({
    game: z.enum(CARD_GAMES),
    pricing_id: z.string().nonempty().max(256),
    set_id: z.string().nonempty().max(256),
  })
  .meta({
    $id: 'CatalogPrintingReference',
    description: 'Stable catalog reference for a printing in a set',
    example: { game: 'pokemon', pricing_id: 'sv3pt5-199', set_id: 'sv3pt5' },
  });

export type CatalogPrintingReference = z.infer<typeof CatalogPrintingReferenceSchema>;

export const PrintingSelectionSchema = z.object({
  priced_card_id: UuidSchema.optional(),
  catalog_printing: CatalogPrintingReferenceSchema.optional(),
});

export function validatePrintingSelection(
  selection: z.infer<typeof PrintingSelectionSchema>,
  context: z.RefinementCtx,
) {
  if ((selection.priced_card_id == null) === (selection.catalog_printing == null)) {
    context.addIssue({ code: 'custom', path: ['priced_card_id'], message: 'Select exactly one card printing' });
  }
}

export const PricedCardSchema = z
  .object({
    id: UuidSchema.meta({
      description: 'Stable identifier for this priced-card record',
      example: '550e8400-e29b-41d4-a716-446655440000',
    }),
    printing_key: PrintingKeySchema.optional(),
    catalog_printing: CatalogPrintingReferenceSchema.optional(),
    variant_group_key: z.string().nonempty().optional().meta({
      description: 'Shared identity of related printings in search results',
    }),
    catalog_sets: z.array(CatalogSetReferenceSchema).optional(),
    is_wishlisted: z.boolean().optional().meta({ description: 'Whether the search result is saved by this account' }),
    owned_condition_quantities: z
      .array(z.object({ condition: z.enum(CARD_CONDITIONS), quantity: ApiCountSchema.positive() }))
      .optional()
      .meta({ description: "Account-wide copy totals for this printing's owned raw conditions" }),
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
    condition_prices: z.array(ConditionPriceSchema).optional(),
    condition_values: z.array(ConditionValueSchema).optional(),
    graded_prices: z.array(GradedPriceSchema).optional(),
    display: PricedCardDisplaySchema.optional(),
    priced_on: ApiCommonDatetime.optional().meta({
      description: 'UTC pricing date',
      example: '2026-07-23T00:00:00.000Z',
    }),
    fetched_at: ApiCommonDatetime.optional().meta({
      description: 'Time the price was fetched from the configured source',
      example: '2026-07-23T10:30:00.000Z',
    }),
  })
  .meta({
    $id: 'PricedCard',
    title: 'Priced Card',
    description: 'A trading card with normalized daily market pricing',
    example: PRICED_CARD_EXAMPLE,
  });

export const PricingSearchResponseSchema = paginatedResponseSchema(PricedCardSchema)
  .extend({ available_rarities: RarityChoicesSchema })
  .meta({
    $id: 'PricingSearchResponse',
    title: 'Pricing Search Response',
    description: 'Card pricing search results in match order',
    example: { entries: [PRICED_CARD_EXAMPLE], next_cursor: null, available_rarities: [PRICED_CARD_EXAMPLE.rarity] },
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
