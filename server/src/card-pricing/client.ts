import type { Result } from 'neverthrow';

import type { CardGame, PricingCardRecord, PricingSearchOptions, PRICING_SOURCES } from './types.ts';
import type { GetRecordValues } from '../utils/type-utils.ts';

export const PRICING_PROVIDER_OPERATION_MAP = {
  SEARCH: 'search',
  CARD_LOOKUP: 'card_lookup',
} as const;

export type PricingProviderOperation = GetRecordValues<typeof PRICING_PROVIDER_OPERATION_MAP>;

export const PRICING_CLIENT_ERROR_REASONS = {
  HTTP_ERROR: 'http_error',
  INVALID_RESPONSE: 'invalid_response',
  MISSING_CREDENTIALS: 'missing_credentials',
  NETWORK_ERROR: 'network_error',
  REQUEST_TIMEOUT: 'request_timeout',
} as const;

type PricingClientErrorReason = GetRecordValues<typeof PRICING_CLIENT_ERROR_REASONS>;

export interface PricingClientError {
  readonly reason: PricingClientErrorReason;
  readonly message: string;
  readonly statusCode?: number;
  readonly isRetryable: boolean;
}

export interface PricingSearchResult {
  readonly records: PricingCardRecord[];
  readonly providerResultCount: number;
  readonly hasMore: boolean;
  readonly rejectedCount: number;
  readonly missingBaseVariantCount: number;
}

export type PricingClientResult<T> = Result<T, PricingClientError>;

interface CardPriceLookups {
  getCardById(game: CardGame, id: string): Promise<PricingClientResult<PricingCardRecord | null>>;
}

export interface StaticPricingClient extends CardPriceLookups {
  readonly source: typeof PRICING_SOURCES.SCRYDEX_STATIC;
  searchCards(
    game: CardGame,
    query: string,
    options: PricingSearchOptions,
    page: number,
  ): Promise<PricingClientResult<PricingSearchResult>>;
}

export interface LivePricingClient extends CardPriceLookups {
  readonly source: typeof PRICING_SOURCES.SCRYDEX_REAL;
  priceCatalogCards(game: CardGame, providerIds: readonly string[]): Promise<PricingClientResult<PricingSearchResult>>;
}

export type PricingClient = StaticPricingClient | LivePricingClient;
