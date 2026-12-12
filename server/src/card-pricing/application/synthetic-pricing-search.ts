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
import type { SyntheticCardLookup } from '../client.ts';
import { SYNTHETIC_SEARCH_PAGE_SIZE } from '../constants.ts';
import { PRICING_SEARCH_MODE_MAP, type CardGame, type PricingSearchOptions } from '../types.ts';
import {
  ALL_GAMES_SEARCH_CURSOR_VERSION,
  CATALOG_SEARCH_CURSOR_VERSION,
  encodeAllGamesSearchCursor,
  encodeNextSearchCursor,
} from '../utils/pagination.ts';
import { buildSearchQuery, queryKey } from '../utils/query.ts';

export class SyntheticPricingSearch implements PricingSearch {
  private readonly transport: SyntheticCardLookup;

  constructor(transport: SyntheticCardLookup) {
    this.transport = transport;
  }

  async page(operations: SearchOperations, { game, query, options, cursor, key, exception }: SearchRequest) {
    if (game == null) {
      if (
        cursor != null &&
        (cursor.version !== ALL_GAMES_SEARCH_CURSOR_VERSION ||
          cursor.generation != null ||
          (cursor.pokemon == null && cursor.one_piece == null) ||
          [cursor.pokemon, cursor.one_piece].some(
            offset => offset != null && offset % SYNTHETIC_SEARCH_PAGE_SIZE !== 0,
          ))
      ) {
        throw expiredCursor(exception);
      }

      const result = await operations.searchAllGamesStaticAndPrice(
        this.transport,
        query,
        options,
        allGamesOffsets(cursor),
      );

      return {
        matches: result.matches,
        rangeMatches: result.rangeMatches,
        nextCursor: encodeAllGamesSearchCursor(key, result.offsets),
      };
    }

    if (
      cursor != null &&
      (cursor.version === ALL_GAMES_SEARCH_CURSOR_VERSION || cursor.version === CATALOG_SEARCH_CURSOR_VERSION)
    ) {
      throw expiredCursor(exception);
    }

    const offset = cursor?.offset ?? 0;
    const result = await operations.searchStaticAndPrice(this.transport, game, query, options, offset);

    return {
      matches: result.matches,
      rangeMatches: result.matches,
      nextCursor: result.hasMore ? encodeNextSearchCursor(key, offset) : null,
    };
  }

  availableRarities(catalog: CardCatalog | undefined, game: CardGame, languages: PricingSearchOptions['languages']) {
    return this.transport.availableRarities?.(game, languages) ?? catalog?.availableRarities(game, languages);
  }

  priceUnlinkedOwnedCard(operations: OwnedCardOperations, card: CardWithPurchases) {
    return operations.priceUnlinkedStaticCard(this.transport, card);
  }

  createWishlistLookup(operations: WishlistOperations): WishlistLookup {
    const searches = new Map<string, ReturnType<WishlistOperations['searchStaticAndPrice']>>();

    return async card => {
      const query = buildSearchQuery(card.name, card.card_number);
      const options = { languages: [], searchBy: PRICING_SEARCH_MODE_MAP.CARD } as const;
      const key = queryKey(card.game, query, options);
      let search = searches.get(key);

      if (search == null) {
        search = operations.searchStaticAndPrice(this.transport, card.game, query, options, 0);
        searches.set(key, search);
      }

      return (await search).matches.find(match => match.printing_key === card.printing_key);
    };
  }
}
