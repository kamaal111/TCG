import type { CardLanguage } from './languages.ts';
import { CARD_CONDITION_MAP, type CardCondition, type CardGame } from '../cards/types.ts';
import type { Currency } from '../forex/currencies.ts';
import type { GetRecordValues } from '../utils/type-utils.ts';

export { CARD_GAME_MAP, type CardGame } from '../cards/types.ts';

export type { Currency } from '../forex/currencies.ts';

const LIVE_PRICING_SOURCES = {
  SCRYDEX_REAL: 'scrydex_real',
  TCGGRAPH: 'tcggraph',
} as const;

export const PRICING_SOURCES = {
  ...LIVE_PRICING_SOURCES,
  SCRYDEX_STATIC: 'scrydex_static',
  TCGGO_LEGACY: 'tcggo_legacy',
  TCGGO_REAL: 'tcggo_real',
  TCGGO_STATIC: 'tcggo_static',
} as const;

export type PricingSource = GetRecordValues<typeof PRICING_SOURCES>;

export type LivePricingSource = GetRecordValues<typeof LIVE_PRICING_SOURCES>;

export function isLivePricingSource(source: string): source is LivePricingSource {
  return Object.values(LIVE_PRICING_SOURCES).some(value => value === source);
}

export interface PriceMovement {
  priceChange: number;
  percentChange: number;
}

export const PRICING_SEARCH_MODE_MAP = {
  CARD: 'card',
  ILLUSTRATOR: 'illustrator',
  ALL: 'all',
} as const;

export type PricingSearchMode = GetRecordValues<typeof PRICING_SEARCH_MODE_MAP>;

export interface PricingSearchOptions {
  languages: readonly CardLanguage[];
  searchBy: PricingSearchMode;
  rarities?: readonly string[];
}

export const QUOTED_CONDITIONS = [
  CARD_CONDITION_MAP.NEAR_MINT,
  CARD_CONDITION_MAP.EXCELLENT,
  CARD_CONDITION_MAP.GOOD,
  CARD_CONDITION_MAP.PLAYED,
  CARD_CONDITION_MAP.DAMAGED,
] as const satisfies readonly CardCondition[];

export const CONDITION_VALUE_BASIS_MAP = {
  MARKET: 'market',
  LOW: 'low',
  INTERPOLATED: 'interpolated',
  ADJUSTED: 'adjusted',
} as const;

export interface NormalizedConditionPrice {
  condition: (typeof QUOTED_CONDITIONS)[number];
  currency: Currency;
  low?: number;
  market?: number;
  trend7d?: PriceMovement;
  trend30d?: PriceMovement;
}

export interface NormalizedGradedPrice {
  company: string;
  grade: number;
  currency: Currency;
  low?: number;
  market?: number;
  population?: number;
}

export interface NormalizedPricing {
  illustrator?: string;
  englishSearchAlias?: string;
  parentPricingId?: string;
  variantName?: string;
  setName?: string;
  market?: NormalizedConditionPrice & { condition: typeof CARD_CONDITION_MAP.NEAR_MINT };
  conditionPrices?: NormalizedConditionPrice[];
  gradedPrices?: NormalizedGradedPrice[];
  image?: string;
  rarity?: string;
}

export interface NormalizedPricingCard {
  id: string;
  name: string;
  cardNumber: string;
  pricing: NormalizedPricing;
}

export interface PricingCardRecord {
  card: NormalizedPricingCard;
  raw: unknown;
}

export interface CardPriceRow {
  id: string;
  game: CardGame;
  pricingCardId: string;
  cardNumber: string;
  name: string;
  pricedOn: string;
  prices: NormalizedPricing;
  raw: unknown;
  pricingSource: PricingSource;
  fetchedAt: Date;
}

export interface CardPriceSearchRow {
  id: string;
  game: CardGame;
  queryKey: string;
  pricedOn: string;
  pricingCardIds: string[];
  hasMore: boolean;
  pricingSource: PricingSource;
  fetchedAt: Date;
}

export interface CardPriceUpsertValues {
  game: CardGame;
  card: NormalizedPricingCard;
  raw: unknown;
  pricedOn: string;
  pricingSource: PricingSource;
}
