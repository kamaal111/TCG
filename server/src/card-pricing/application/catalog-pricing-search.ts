import { allGamesOffsets, expiredCursor } from './search-cursor.ts';
import type {
  OwnedCardOperations,
  PricingSearch,
  SearchOperations,
  SearchRequest,
  WishlistLookup,
  WishlistOperations,
} from './search.ts';
import type { CardWithPurchases } from '../../cards/repository.ts';
import type { CardCatalog } from '../catalog.ts';
import type { CatalogPriceLookup } from '../client.ts';
import type { CardGame, PricingSearchOptions } from '../types.ts';
import {
  ALL_GAMES_SEARCH_CURSOR_VERSION,
  CATALOG_SEARCH_CURSOR_VERSION,
  encodeAllGamesSearchCursor,
  encodeCatalogSearchCursor,
} from '../utils/pagination.ts';

export class CatalogPricingSearch implements PricingSearch {
  private readonly transport: CatalogPriceLookup;

  constructor(transport: CatalogPriceLookup) {
    this.transport = transport;
  }

  async page(operations: SearchOperations, { game, query, options, cursor, key, exception }: SearchRequest) {
    if (game == null) {
      if (
        cursor != null &&
        (cursor.version !== ALL_GAMES_SEARCH_CURSOR_VERSION ||
          cursor.generation == null ||
          (cursor.pokemon == null && cursor.one_piece == null))
      ) {
        throw expiredCursor(exception);
      }

      const result = await operations.searchAllGamesCatalogAndPrice(
        this.transport,
        query,
        options,
        allGamesOffsets(cursor),
        cursor?.generation,
      );

      return {
        matches: result.matches,
        rangeMatches: result.rangeMatches,
        nextCursor: encodeAllGamesSearchCursor(key, result.offsets, result.generation),
      };
    }

    if (cursor != null && cursor.version !== CATALOG_SEARCH_CURSOR_VERSION) {
      throw expiredCursor(exception);
    }

    const result = await operations.searchCatalogAndPrice(
      this.transport,
      game,
      query,
      options,
      cursor?.offset ?? 0,
      cursor?.generation,
    );

    return {
      matches: result.matches,
      rangeMatches: result.rangeMatches,
      nextCursor:
        result.nextOffset != null ? encodeCatalogSearchCursor(key, result.generation, result.nextOffset) : null,
    };
  }

  availableRarities(catalog: CardCatalog | undefined, game: CardGame, languages: PricingSearchOptions['languages']) {
    return catalog?.availableRarities(game, languages);
  }

  priceUnlinkedOwnedCard(operations: OwnedCardOperations, card: CardWithPurchases) {
    return operations.priceUnlinkedCatalogCard(card);
  }

  createWishlistLookup(operations: WishlistOperations, pricedOn: string): WishlistLookup {
    return card => operations.priceUnlinkedCatalogWishlistCard(card, pricedOn);
  }
}
