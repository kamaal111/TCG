import type { ExceptionContext } from '@tcg/http/exceptions';

import type { CardWithPurchases } from '../../cards/repository.ts';
import type { WishlistEntry } from '../../wishlist/repository.ts';
import type { CardCatalog } from '../catalog.ts';
import type { OwnedCardPriceResponse, PricedCardResponse } from '../schemas/responses.ts';
import type { CardPricingService } from '../service.ts';
import type { CardGame, PricingSearchOptions } from '../types.ts';
import type { decodeSearchCursor } from '../utils/pagination.ts';

type Cursor = ReturnType<typeof decodeSearchCursor>;

export interface SearchRequest {
  readonly game: CardGame | undefined;
  readonly query: string;
  readonly options: PricingSearchOptions;
  readonly cursor: Cursor;
  readonly key: string;
  readonly exception: ExceptionContext;
}

export type SearchOperations = Pick<
  CardPricingService,
  'searchStaticAndPrice' | 'searchAllGamesStaticAndPrice' | 'searchCatalogAndPrice' | 'searchAllGamesCatalogAndPrice'
>;

interface SearchPage {
  matches: PricedCardResponse[];
  rangeMatches: PricedCardResponse[];
  nextCursor: string | null;
}

export type OwnedCardOperations = Pick<CardPricingService, 'priceUnlinkedCatalogCard' | 'priceUnlinkedStaticCard'>;

export type WishlistOperations = Pick<CardPricingService, 'priceUnlinkedCatalogWishlistCard' | 'searchStaticAndPrice'>;

type WishlistCard = WishlistEntry['card'];

export type WishlistLookup = (card: WishlistCard) => Promise<PricedCardResponse | undefined>;

export interface PricingSearch {
  page(operations: SearchOperations, request: SearchRequest): Promise<SearchPage>;
  availableRarities(
    catalog: CardCatalog | undefined,
    game: CardGame,
    languages: PricingSearchOptions['languages'],
  ): readonly string[] | undefined;
  priceUnlinkedOwnedCard(operations: OwnedCardOperations, card: CardWithPurchases): Promise<OwnedCardPriceResponse>;
  createWishlistLookup(operations: WishlistOperations, pricedOn: string): WishlistLookup;
}
