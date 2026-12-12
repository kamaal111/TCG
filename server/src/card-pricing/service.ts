import assert from 'node:assert/strict';

import { compactMap } from '@kamaalio/kamaal/arrays';
import { sha256Hex } from '@tcg/crypto/sha256';
import { InvalidValidation } from '@tcg/http/exceptions';

import { PricingOperation, type PricingOperationDependencies } from './application/operation.ts';
import { buildCatalogQuery, catalogTerms } from './catalog-query.ts';
import type { CardCatalog } from './catalog.ts';
import {
  PRICING_PROVIDER_OPERATION_MAP,
  type CatalogPriceLookup,
  type SyntheticCardLookup,
  type PricingClient,
  type PricingClientError,
  type PricingProviderOperation,
  type PricingSearchResult,
} from './client.ts';
import { SYNTHETIC_SEARCH_FIRST_PAGE, SYNTHETIC_SEARCH_PAGE_SIZE } from './constants.ts';
import { PRICING_LOCK_KEY_TYPE_MAP } from './coordinator.ts';
import { CardPriceException, PricingCatalogUnavailable, PricingProviderUnavailable } from './exceptions.ts';
import { normalizeCardLanguages } from './languages.ts';
import { PRICING_CACHE_STATUS_MAP, PRICING_EVENT_MAP, type PricingLogFields } from './logging.ts';
import { catalogPrintingId } from './printing-reference.ts';
import type { CardPriceRow, CardPricingRepository } from './repository.ts';
import {
  OWNED_CARD_PRICE_STATUSES,
  type OwnedCardPriceResponse,
  type PricedCardResponse,
} from './schemas/responses.ts';
import { parentPricingId } from './stored-pricing.ts';
import {
  CARD_GAME_MAP,
  PRICING_SEARCH_MODE_MAP,
  isLivePricingSource,
  type CardGame,
  type PricingCardRecord,
  type PricingSearchOptions,
} from './types.ts';
import { cachedIllustrator } from './utils/illustrator.ts';
import { CATALOG_PAGE_SIZE, type GameSearchOffsets, searchPageKey } from './utils/pagination.ts';
import { serializeOwnedCardPrice, serializePricedCard } from './utils/pricing.ts';
import { printingKey } from './utils/printing-key.ts';
import { buildSearchQuery, normalizeCardNumber, normalizeName, queryKey, todayUTC } from './utils/query.ts';
import { variantGroupKey } from './utils/variant-identity.ts';
import { imageKeyForOriginURL, storageKeyForImageKey } from '../card-images/domain/keys.ts';
import { isAllowedCardImageOrigin } from '../card-images/domain/origin-url.ts';
import type { imagesLogger } from '../card-images/logging.ts';
import type { CardImageRow, CardImageRepository } from '../card-images/repository.ts';
import type { CardImageScheduler } from '../card-images/scheduler.ts';
import type { CardWithPurchases } from '../cards/repository.ts';
import type { CatalogPrinting } from '../cards/types.ts';
import type { ApplicationConfig } from '../config.ts';
import { isNonEmpty, type NonEmptyArray } from '../utils/type-utils.ts';
import type { WishlistEntry } from '../wishlist/repository.ts';

const PRICING_LOOKUP_CONCURRENCY = 4;

function interleaveMatches(
  first: readonly (PricedCardResponse | undefined)[],
  second: readonly (PricedCardResponse | undefined)[],
) {
  const matches: PricedCardResponse[] = [];

  for (let index = 0; index < Math.max(first.length, second.length); index += 1) {
    const firstMatch = first[index];
    const secondMatch = second[index];

    if (firstMatch != null) {
      matches.push(firstMatch);
    }

    if (secondMatch != null) {
      matches.push(secondMatch);
    }
  }

  return matches;
}

export interface CardPricingServiceDependencies extends PricingOperationDependencies {
  cardCatalog?: CardCatalog;
  cardPricingRepository: CardPricingRepository;
  pricingClient: PricingClient;
  imagesLogger: ReturnType<typeof imagesLogger>;
  cardImageRepository: Pick<CardImageRepository, 'registerMany'>;
  cardImageWarmer: Pick<CardImageScheduler, 'notifyRegistered'>;
  config: Pick<ApplicationConfig, 'PUBLIC_BASE_URL' | 'CARD_IMAGE_WORKER_ENABLED' | 'CARD_IMAGE_WARM_ON_REGISTER'>;
}

export class CardPricingService {
  private readonly dependencies: CardPricingServiceDependencies;
  private readonly operation: PricingOperation;

  constructor(c: CardPricingServiceDependencies) {
    this.dependencies = c;
    this.operation = new PricingOperation(c);
  }

  private get repository(): CardPricingRepository {
    return this.dependencies.cardPricingRepository;
  }

  private get client(): PricingClient {
    return this.dependencies.pricingClient;
  }

  private get logger() {
    return this.dependencies.pricingLogger;
  }

  /**
   * Searches synthetic development data and serves daily cached results when available.
   *
   * @param game Card game to search within.
   * @param query Raw search query text.
   * @returns The normalized query and priced matches.
   */
  async searchStaticAndPrice(
    client: SyntheticCardLookup,
    game: CardGame,
    query: string,
    options: PricingSearchOptions,
    offset: number,
  ): Promise<{ normalizedQuery: string; matches: PricedCardResponse[]; hasMore: boolean }> {
    const normalizedQuery = normalizeName(query);
    const selectedLanguages = normalizeCardLanguages(game, options.languages);
    const normalizedQueryKey = searchPageKey(queryKey(game, normalizedQuery, options), offset);
    const pricedOn = todayUTC();
    const cached = await this.cachedSearch(game, normalizedQuery, normalizedQueryKey, pricedOn);

    if (cached != null) {
      return cached;
    }

    this.logCache(PRICING_EVENT_MAP.SEARCH_CACHE, PRICING_CACHE_STATUS_MAP.MISS, 0);

    const result = await this.operation.withPricingLock(
      {
        game,
        key: `pricing:search:${this.client.source}:${pricedOn}:${game}:${normalizedQueryKey}`,
        keyType: PRICING_LOCK_KEY_TYPE_MAP.SEARCH,
        pricedOn,
      },
      async () => {
        const populated = await this.cachedSearch(game, normalizedQuery, normalizedQueryKey, pricedOn);

        if (populated != null) {
          return populated;
        }

        const providerStartedAt = performance.now();

        const searchResult = await client.searchCards(
          game,
          normalizedQuery,
          { ...options, languages: selectedLanguages },
          offset / SYNTHETIC_SEARCH_PAGE_SIZE + SYNTHETIC_SEARCH_FIRST_PAGE,
        );

        if (searchResult.isErr()) {
          this.throwProviderUnavailable(
            PRICING_PROVIDER_OPERATION_MAP.SEARCH,
            game,
            searchResult.error,
            providerStartedAt,
          );
        }

        this.logProviderSuccess(
          PRICING_PROVIDER_OPERATION_MAP.SEARCH,
          game,
          searchResult.value,
          providerStartedAt,
          undefined,
          searchResult.value.records.length,
        );

        const rows = await this.cacheSearchPrices(game, pricedOn, searchResult.value.records);

        await this.registerImages(rows);
        await this.repository.upsertSearch({
          pricingSource: this.client.source,
          game,
          queryKey: normalizedQueryKey,
          pricedOn,
          pricingCardIds: rows.map(row => row.pricingCardId),
          hasMore: searchResult.value.hasMore,
        });
        this.logCache(PRICING_EVENT_MAP.SEARCH_CACHE, PRICING_CACHE_STATUS_MAP.SET, rows.length);

        return {
          normalizedQuery,
          hasMore: searchResult.value.hasMore,
          matches: rows.map(this.searchCardSerializer(game, rows)),
        };
      },
    );

    if (result.isErr()) {
      throw result.error;
    }

    return result.value;
  }

  availableRarities(game: CardGame, languages: PricingSearchOptions['languages']): readonly string[] | undefined {
    return this.client.search.availableRarities(this.dependencies.cardCatalog, game, languages);
  }

  async searchCatalogAndPrice(
    client: CatalogPriceLookup,
    game: CardGame,
    query: string,
    options: PricingSearchOptions,
    offset: number,
    requestedGeneration: string | undefined,
  ) {
    const catalog = this.requireSearchCatalog(
      game === CARD_GAME_MAP.POKEMON && options.searchBy !== PRICING_SEARCH_MODE_MAP.CARD,
      requestedGeneration,
    );

    const page = this.catalogPage(catalog, game, query, options, offset);
    const priced = await this.priceCatalogPrintings(catalog, client, game, page.printings);

    return {
      matches: compactMap(priced.matches, card => card),
      rangeMatches: priced.rangeMatches,
      generation: catalog.version,
      nextOffset: page.nextOffset,
    };
  }

  async searchAllGamesCatalogAndPrice(
    client: CatalogPriceLookup,
    query: string,
    options: PricingSearchOptions,
    offsets: GameSearchOffsets,
    requestedGeneration?: string,
  ) {
    const catalog = this.requireSearchCatalog(options.searchBy !== PRICING_SEARCH_MODE_MAP.CARD, requestedGeneration);

    const { POKEMON, ONE_PIECE } = CARD_GAME_MAP;
    const pokemon = this.catalogPage(catalog, POKEMON, query, options, offsets.pokemon);
    const onePiece = this.catalogPage(catalog, ONE_PIECE, query, options, offsets.one_piece);

    // Give each game half the page and let the other game fill any unused slots.
    const pokemonCount = Math.min(
      pokemon.printings.length,
      Math.max(CATALOG_PAGE_SIZE / 2, CATALOG_PAGE_SIZE - onePiece.printings.length),
    );

    const onePieceCount = Math.min(onePiece.printings.length, CATALOG_PAGE_SIZE - pokemonCount);

    const [pricedPokemon, pricedOnePiece] = await Promise.all([
      this.priceCatalogPrintings(catalog, client, POKEMON, pokemon.printings.slice(0, pokemonCount)),
      this.priceCatalogPrintings(catalog, client, ONE_PIECE, onePiece.printings.slice(0, onePieceCount)),
    ]);

    return {
      matches: interleaveMatches(pricedPokemon.matches, pricedOnePiece.matches),
      rangeMatches: [...pricedPokemon.rangeMatches, ...pricedOnePiece.rangeMatches],
      generation: catalog.version,
      offsets: {
        pokemon:
          pokemonCount < pokemon.printings.length
            ? (offsets.pokemon ?? 0) + pokemonCount
            : (pokemon.nextOffset ?? null),
        one_piece:
          onePieceCount < onePiece.printings.length
            ? (offsets.one_piece ?? 0) + onePieceCount
            : (onePiece.nextOffset ?? null),
      },
    };
  }

  async searchAllGamesStaticAndPrice(
    client: SyntheticCardLookup,
    query: string,
    options: PricingSearchOptions,
    offsets: GameSearchOffsets,
  ) {
    const { POKEMON, ONE_PIECE } = CARD_GAME_MAP;

    const [pokemon, onePiece] = await Promise.all([
      offsets.pokemon != null ? this.searchStaticAndPrice(client, POKEMON, query, options, offsets.pokemon) : undefined,
      offsets.one_piece != null
        ? this.searchStaticAndPrice(client, ONE_PIECE, query, options, offsets.one_piece)
        : undefined,
    ]);

    const matches = interleaveMatches(pokemon?.matches ?? [], onePiece?.matches ?? []);

    return {
      matches,
      rangeMatches: matches,
      generation: undefined,
      offsets: {
        pokemon: pokemon?.hasMore ? (offsets.pokemon ?? 0) + SYNTHETIC_SEARCH_PAGE_SIZE : null,
        one_piece: onePiece?.hasMore ? (offsets.one_piece ?? 0) + SYNTHETIC_SEARCH_PAGE_SIZE : null,
      },
    };
  }

  private requireSearchCatalog(needsIllustrators: boolean, requestedGeneration: string | undefined) {
    const catalog = this.dependencies.cardCatalog;

    if (catalog == null || (needsIllustrators && !catalog.supportsIllustratorSearch)) {
      throw new PricingCatalogUnavailable(this.dependencies.exception);
    }

    if (requestedGeneration != null && requestedGeneration !== catalog.version) {
      throw new InvalidValidation(this.dependencies.exception, [
        { path: ['cursor'], message: 'Search cursor has expired. Search again.' },
      ]);
    }

    return catalog;
  }

  private catalogPage(
    catalog: CardCatalog,
    game: CardGame,
    query: string,
    options: PricingSearchOptions,
    offset: number | null,
  ): ReturnType<CardCatalog['search']> {
    if (offset == null) {
      return { printings: [], nextOffset: undefined };
    }

    return catalog.search({
      game,
      query: buildCatalogQuery(game, query),
      searchBy: options.searchBy,
      languages: normalizeCardLanguages(game, options.languages),
      rarities: options.rarities,
      offset,
    });
  }

  private async priceCatalogPrintings(
    catalog: CardCatalog,
    client: CatalogPriceLookup,
    game: CardGame,
    printings: ReturnType<CardCatalog['search']>['printings'],
  ) {
    const pageIds = printings.map(printing => printing.pricingId);

    if (pageIds.length === 0) {
      return { matches: [], rangeMatches: [] };
    }

    const pricingPrintings = catalog.variantPrintings(game, pageIds);

    const ids = pricingPrintings.map(printing => printing.pricingId);
    const pricedOn = todayUTC();

    const loadCached = async () => {
      const rows = await this.repository.getCachedCardPrices(client.source, game, ids, pricedOn);

      return new Map(rows.map(row => [row.pricingCardId, row] as const));
    };

    let rows = await loadCached();

    if (rows.size < ids.length) {
      const pageKey = sha256Hex(JSON.stringify(ids.toSorted()));

      const result = await this.operation.withPricingLock(
        {
          game,
          key: `pricing:catalog:${client.source}:${game}:${pricedOn}:${pageKey}`,
          keyType: PRICING_LOCK_KEY_TYPE_MAP.SEARCH,
          pricedOn,
        },
        async () => {
          const cached = await loadCached();
          const missing = pricingPrintings.filter(printing => !cached.has(printing.pricingId));
          const providerIds = [...new Set(missing.map(printing => printing.providerId))];

          if (providerIds.length === 0) {
            return cached;
          }

          const startedAt = performance.now();
          const response = await client.priceCatalogCards(game, providerIds);

          if (response.isErr()) {
            this.throwProviderUnavailable(PRICING_PROVIDER_OPERATION_MAP.SEARCH, game, response.error, startedAt);
          }

          this.logProviderSuccess(
            PRICING_PROVIDER_OPERATION_MAP.SEARCH,
            game,
            response.value,
            startedAt,
            undefined,
            response.value.records.length,
          );
          const upserted = await this.cacheSearchPrices(game, pricedOn, response.value.records);
          const requestedIds = new Set(ids);

          for (const row of upserted) {
            if (requestedIds.has(row.pricingCardId)) {
              cached.set(row.pricingCardId, row);
            }
          }

          return cached;
        },
      );

      if (result.isErr()) {
        throw result.error;
      }

      rows = result.value;
    }

    const pageRows = compactMap(pageIds, id => rows.get(id));
    await this.registerImages(pageRows);
    const serialize = this.searchCardSerializer(game, pageRows);
    const pricedRows = compactMap(ids, id => rows.get(id));
    const pricedCards = new Map(pricedRows.map(row => [row.pricingCardId, serialize(row)] as const));

    const matches = printings.map(printing => {
      const card = pricedCards.get(printing.pricingId);

      if (card == null) {
        return undefined;
      }

      return printing.setName == null ? card : { ...card, set_name: printing.setName };
    });

    const rangeMatches = [...pricedCards.values()];

    return { matches, rangeMatches };
  }

  /**
   * Prices owned cards, resolving provider identities when missing or owned by another source.
   *
   * @param cards Owned cards to price.
   * @param options.allowUnavailable When true, a per-card pricing lock acquisition or provider failure is reported as
   * `UNAVAILABLE` for that card instead of failing the whole batch.
   * @returns Price responses for each card, in the same order as `cards`.
   */
  async priceOwnedCards(
    cards: NonEmptyArray<CardWithPurchases>,
    options: { allowUnavailable?: boolean },
  ): Promise<NonEmptyArray<OwnedCardPriceResponse>> {
    const pending = cards.entries();
    const prices: OwnedCardPriceResponse[] = [];

    const worker = async () => {
      for (const [index, card] of pending) {
        try {
          prices[index] = await this.priceOwnedCard(card);
        } catch (error) {
          if (options.allowUnavailable && error instanceof CardPriceException) {
            prices[index] = { card_id: card.id, status: OWNED_CARD_PRICE_STATUSES.UNAVAILABLE };
          } else {
            throw error;
          }
        }
      }
    };

    await Promise.all(Array.from({ length: Math.min(PRICING_LOOKUP_CONCURRENCY, cards.length) }, worker));
    const [priced, ...rest] = prices;

    assert(priced != null, 'Owned card pricing did not return a result for at least one card');

    return [priced, ...rest];
  }

  async priceWishlistEntries(
    entries: WishlistEntry[],
    cachedOnly: boolean,
  ): Promise<ReadonlyMap<string, PricedCardResponse>> {
    const pricedOn = todayUTC();
    const identities = compactMap(entries, ({ pricingIdentity }) => pricingIdentity);
    const groups = Map.groupBy(identities, identity => `${identity.pricingSource}:${identity.game}`);

    const cached = await Promise.all(
      Array.from(groups.values(), ([first, ...rest]) => {
        assert(first != null, 'A pricing identity group must be nonempty');
        const ids = new Set([first.pricingCardId, ...rest.map(identity => identity.pricingCardId)]);

        return this.repository.getCachedCardPrices(first.pricingSource, first.game, [...ids], pricedOn);
      }),
    );

    const prices = new Map(
      cached
        .flat()
        .map(row => [printingKey(row), serializePricedCard(row.game, row, this.dependencies.config.PUBLIC_BASE_URL)]),
    );

    if (cachedOnly) {
      // Refreshing a quote here could move a printing across the current price cursor.
      return prices;
    }

    const misses = new Map(
      compactMap(entries, entry => {
        const key = entry.card.printing_key;

        return !prices.has(key) ? ([key, entry] as const) : undefined;
      }),
    );

    const pending = misses.values();
    const priceUnlinked = this.client.search.createWishlistLookup(this, pricedOn);

    const worker = async () => {
      for (const { card, pricingIdentity } of pending) {
        try {
          let price: PricedCardResponse | undefined;

          if (pricingIdentity?.pricingSource === this.client.source) {
            price = await this.fetchPrintingById(card.game, pricingIdentity.pricingCardId, pricedOn);
          } else if (pricingIdentity != null) {
            const id = catalogPrintingId(this.dependencies.cardCatalog, { ...pricingIdentity, game: card.game });

            const resolved = id != null ? await this.fetchPrintingById(card.game, id, pricedOn) : undefined;
            price = resolved != null ? { ...resolved, printing_key: card.printing_key } : undefined;
          } else {
            price = await priceUnlinked(card);
          }

          if (price?.printing_key === card.printing_key) {
            prices.set(card.printing_key, price);
          }
        } catch (error) {
          if (!(error instanceof CardPriceException)) {
            throw error;
          }
        }
      }
    };

    await Promise.all(Array.from({ length: Math.min(PRICING_LOOKUP_CONCURRENCY, misses.size) }, worker));

    return prices;
  }

  async priceUnlinkedCatalogWishlistCard(card: WishlistEntry['card'], pricedOn: string) {
    const pricingId = this.dependencies.cardCatalog
      ?.printingCandidates(card.game, card.card_number)
      .find(({ pricingId }) => {
        return (
          printingKey({
            game: card.game,
            pricingSource: this.client.source,
            pricingCardId: pricingId,
          }) === card.printing_key
        );
      })?.pricingId;

    return pricingId != null ? this.fetchPrintingById(card.game, pricingId, pricedOn) : undefined;
  }

  async catalogPrintings(ids: readonly string[]): Promise<ReadonlyMap<string, CatalogPrinting>> {
    const rows = await this.repository.getCachedCardPricesById(this.client.source, ids);

    return new Map(
      rows.map(row => {
        return [
          row.id,
          {
            game: row.game,
            name: row.name,
            setName: row.prices.setName ?? '',
            cardNumber: row.cardNumber,
            illustrator: cachedIllustrator(row),
            pricingCardId: row.pricingCardId,
            pricingSource: row.pricingSource,
          },
        ];
      }),
    );
  }

  private async priceOwnedCard(card: CardWithPurchases): Promise<OwnedCardPriceResponse> {
    const pricingCardId = card.pricingCardId;

    if (pricingCardId != null && card.pricingSource === this.client.source) {
      return this.priceOwnedCardById({ ...card, pricingCardId });
    }

    if (pricingCardId != null && card.pricingSource != null) {
      const alias = catalogPrintingId(this.dependencies.cardCatalog, card);

      if (alias != null) {
        return this.priceOwnedCardById({ ...card, pricingCardId: alias });
      }

      if (isLivePricingSource(card.pricingSource)) {
        return { card_id: card.id, status: OWNED_CARD_PRICE_STATUSES.NO_MATCH };
      }
    }

    const cachedIdentity = await this.repository.findCachedPrinting(this.client.source, card.game, card);

    if (cachedIdentity != null) {
      await this.repository.setOwnedCardPricingIdentity(card, cachedIdentity, this.client.source);

      return this.priceOwnedCardById({ ...card, pricingCardId: cachedIdentity });
    }

    return this.client.search.priceUnlinkedOwnedCard(this, card);
  }

  async priceUnlinkedCatalogCard(card: CardWithPurchases): Promise<OwnedCardPriceResponse> {
    const catalog = this.dependencies.cardCatalog;

    if (catalog == null) {
      throw new PricingCatalogUnavailable(this.dependencies.exception);
    }

    const name = catalogTerms(card.name).join(' ');
    const setName = normalizeName(card.setName).toLowerCase();
    const matches = new Set<string>();

    for (const candidate of catalog.printingCandidates(card.game, card.cardNumber)) {
      if (
        candidate.pricingId === candidate.providerId &&
        candidate.names.includes(name) &&
        (candidate.setIds.includes(setName) ||
          (candidate.setName != null && normalizeName(candidate.setName).toLowerCase() === setName))
      ) {
        matches.add(candidate.pricingId);
      }
    }

    const pricingId = matches.size === 1 ? matches.values().next().value : undefined;

    if (pricingId == null) {
      return { card_id: card.id, status: OWNED_CARD_PRICE_STATUSES.NO_MATCH };
    }

    await this.repository.setOwnedCardPricingIdentity(card, pricingId, this.client.source);

    return await this.priceOwnedCardById({ ...card, pricingCardId: pricingId });
  }

  async priceUnlinkedStaticCard(client: SyntheticCardLookup, card: CardWithPurchases): Promise<OwnedCardPriceResponse> {
    const query = buildSearchQuery(card.name, card.cardNumber);

    const search = await this.searchStaticAndPrice(
      client,
      card.game,
      query,
      { languages: [], searchBy: PRICING_SEARCH_MODE_MAP.CARD },
      0,
    );

    const normalizedNumber = normalizeCardNumber(card.cardNumber);
    const normalizedName = normalizeName(card.name).toLowerCase();

    const candidates = search.matches.filter(candidate => {
      return (
        normalizeCardNumber(candidate.card_number) === normalizedNumber ||
        normalizeName(candidate.name).toLowerCase() === normalizedName
      );
    });

    const rows = await this.repository.getCachedCardPricesById(
      this.client.source,
      candidates.map(candidate => candidate.id),
    );

    const rowsById = new Map(rows.map(row => [row.id, row]));

    const eligibleMatches = compactMap(candidates, candidate => {
      const row = rowsById.get(candidate.id);

      if (row == null || parentPricingId(row) != null) {
        return undefined;
      }

      return { candidate, row };
    });

    const matched =
      eligibleMatches.find(({ candidate }) => normalizeCardNumber(candidate.card_number) === normalizedNumber) ??
      eligibleMatches[0];

    if (matched == null) {
      return { card_id: card.id, status: OWNED_CARD_PRICE_STATUSES.NO_MATCH };
    }

    await this.repository.setOwnedCardPricingIdentity(card, matched.row.pricingCardId, this.client.source);

    return serializeOwnedCardPrice(card.id, matched.candidate);
  }

  private async priceOwnedCardById(
    card: Omit<CardWithPurchases, 'pricingCardId'> & {
      pricingCardId: NonNullable<CardWithPurchases['pricingCardId']>;
    },
  ): Promise<OwnedCardPriceResponse> {
    const pricedOn = todayUTC();

    const cached = await this.repository.getCachedCardPrice(
      this.client.source,
      card.game,
      card.pricingCardId,
      pricedOn,
    );

    if (cached != null) {
      await this.registerImages([cached]);
      this.logCache(PRICING_EVENT_MAP.OWNED_CACHE, PRICING_CACHE_STATUS_MAP.HIT, 1, card.id);

      return serializeOwnedCardPrice(
        card.id,
        serializePricedCard(card.game, cached, this.dependencies.config.PUBLIC_BASE_URL),
      );
    }

    this.logCache(PRICING_EVENT_MAP.OWNED_CACHE, PRICING_CACHE_STATUS_MAP.MISS, 0, card.id);
    const price = await this.fetchPrintingById(card.game, card.pricingCardId, pricedOn, card.id);

    return price == null
      ? { card_id: card.id, status: OWNED_CARD_PRICE_STATUSES.NO_MATCH }
      : serializeOwnedCardPrice(card.id, price);
  }

  async priceSetPrinting(game: CardGame, pricingId: string) {
    return await this.fetchPrintingById(game, pricingId, todayUTC());
  }

  private async fetchPrintingById(
    game: CardGame,
    pricingCardId: string,
    pricedOn: string,
    ownedCardId?: string,
  ): Promise<PricedCardResponse | undefined> {
    const result = await this.operation.withPricingLock(
      {
        game,
        key: `pricing:card:${this.client.source}:${pricedOn}:${game}:${pricingCardId}`,
        keyType: PRICING_LOCK_KEY_TYPE_MAP.CARD,
        pricedOn,
      },
      async () => {
        const populated = await this.repository.getCachedCardPrice(this.client.source, game, pricingCardId, pricedOn);

        if (populated != null) {
          await this.registerImages([populated]);

          if (ownedCardId != null) {
            this.logCache(PRICING_EVENT_MAP.OWNED_CACHE, PRICING_CACHE_STATUS_MAP.HIT, 1, ownedCardId);
          }

          return serializePricedCard(game, populated, this.dependencies.config.PUBLIC_BASE_URL);
        }

        const providerStartedAt = performance.now();
        const cardResult = await this.client.getCardById(game, pricingCardId);

        if (cardResult.isErr()) {
          this.throwProviderUnavailable(
            PRICING_PROVIDER_OPERATION_MAP.CARD_LOOKUP,
            game,
            cardResult.error,
            providerStartedAt,
            ownedCardId,
          );
        }

        const record = cardResult.value;
        this.logProviderSuccess(
          PRICING_PROVIDER_OPERATION_MAP.CARD_LOOKUP,
          game,
          undefined,
          providerStartedAt,
          ownedCardId,
          record == null ? 0 : 1,
        );

        if (record == null) {
          return undefined;
        }

        const row = await this.repository.upsertCardPrice({
          game,
          card: record.card,
          raw: record.raw,
          pricedOn,
          pricingSource: this.client.source,
        });

        await this.registerImages([row]);

        if (ownedCardId != null) {
          this.logCache(PRICING_EVENT_MAP.OWNED_CACHE, PRICING_CACHE_STATUS_MAP.SET, 1, ownedCardId);
        }

        return serializePricedCard(game, row, this.dependencies.config.PUBLIC_BASE_URL);
      },
    );

    if (result.isErr()) {
      throw result.error;
    }

    return result.value;
  }

  private async cachedSearch(
    game: CardGame,
    normalizedQuery: string,
    normalizedQueryKey: string,
    pricedOn: string,
  ): Promise<{ normalizedQuery: string; matches: PricedCardResponse[]; hasMore: boolean } | undefined> {
    const cachedSearch = await this.repository.getCachedSearch(this.client.source, game, normalizedQueryKey, pricedOn);

    if (cachedSearch == null) {
      return undefined;
    }

    const rows = await this.repository.getCachedCardPrices(
      this.client.source,
      game,
      cachedSearch.pricingCardIds,
      pricedOn,
    );

    const rowsById = new Map(rows.map(row => [row.pricingCardId, row]));

    const orderedRows = compactMap(cachedSearch.pricingCardIds, id => rowsById.get(id));

    await this.registerImages(orderedRows);
    const matches = orderedRows.map(this.searchCardSerializer(game, orderedRows));
    this.logCache(PRICING_EVENT_MAP.SEARCH_CACHE, PRICING_CACHE_STATUS_MAP.HIT, matches.length);

    return { normalizedQuery, matches, hasMore: cachedSearch.hasMore };
  }

  private searchCardSerializer(game: CardGame, rows: readonly CardPriceRow[]) {
    const pricingIds = compactMap(rows, row => {
      return isLivePricingSource(row.pricingSource) && row.pricingSource === this.client.source
        ? row.pricingCardId
        : undefined;
    });

    const memberships = this.dependencies.cardCatalog?.setMemberships(game, pricingIds);
    const baseURL = this.dependencies.config.PUBLIC_BASE_URL;

    return (row: CardPriceRow): PricedCardResponse => {
      const card = {
        ...serializePricedCard(game, row, baseURL),
        variant_group_key: variantGroupKey(game, parentPricingId(row) ?? row.pricingCardId, row.cardNumber),
      };

      if (memberships == null) {
        return card;
      }

      const sets =
        isLivePricingSource(row.pricingSource) && row.pricingSource === this.client.source
          ? memberships.get(row.pricingCardId)
          : undefined;

      return { ...card, catalog_sets: sets ?? [] };
    };
  }

  private async cacheSearchPrices(
    game: CardGame,
    pricedOn: string,
    records: readonly PricingCardRecord[],
  ): Promise<CardPriceRow[]> {
    const recordsById = new Map<string, PricingCardRecord>();

    for (const record of records) {
      if (!recordsById.has(record.card.id)) {
        recordsById.set(record.card.id, record);
      }
    }

    const values = [...recordsById.values()].map(({ card, raw }) => ({
      game,
      card,
      raw,
      pricedOn,
      pricingSource: this.client.source,
    }));

    if (!isNonEmpty(values)) {
      return [];
    }

    const rows = await this.repository.upsertCardPrices(values);
    const rowsById = new Map(rows.map(row => [row.pricingCardId, row]));

    return values.map(({ card }) => {
      const row = rowsById.get(card.id);
      assert(row != null, `Bulk card price upsert did not return card ${card.id}`);

      return row;
    });
  }

  private async registerImages(rows: CardPriceRow[]): Promise<void> {
    const uniqueOrigins = new Set(
      compactMap(rows, ({ prices: { image } }) => {
        return image != null && isAllowedCardImageOrigin(image) ? image : undefined;
      }),
    );

    const originsToRegister = uniqueOrigins
      .values()
      .map(originUrl => {
        const imageKey = imageKeyForOriginURL(originUrl);
        const storageKey = storageKeyForImageKey(imageKey);

        return { imageKey, originUrl, storageKey };
      })
      .toArray();

    let registered: CardImageRow[] | undefined = undefined;

    try {
      registered = await this.dependencies.cardImageRepository.registerMany(originsToRegister);
    } catch (err) {
      this.dependencies.imagesLogger.error(
        { event: 'images.register', outcome: 'failure', error_code: 'CARD_IMAGE_REGISTER_FAILED', err },
        'Failed to register card images without failing pricing.',
      );

      return;
    }

    this.dependencies.imagesLogger.info(
      {
        event: 'images.register',
        outcome: 'success',
        cache_status: registered.length > 0 ? 'set' : 'hit',
        result_count: registered.length,
      },
      'Registered card images for proxy delivery.',
    );

    if (this.dependencies.config.CARD_IMAGE_WORKER_ENABLED && this.dependencies.config.CARD_IMAGE_WARM_ON_REGISTER) {
      this.dependencies.cardImageWarmer.notifyRegistered(registered.length);
    }
  }

  private throwProviderUnavailable(
    operation: PricingProviderOperation,
    game: CardGame,
    error: PricingClientError,
    startedAt: number,
    cardId?: string,
  ): never {
    this.logger.warn(
      {
        event: PRICING_EVENT_MAP.PROVIDER_REQUEST_COMPLETED,
        outcome: 'failure',
        error_code: 'PRICING_PROVIDER_UNAVAILABLE',
        provider: this.client.provider,
        provider_operation: operation,
        pricing_source: this.client.source,
        provider_error_reason: error.reason,
        provider_error_message: error.message,
        provider_status_code: error.statusCode,
        is_retryable: error.isRetryable,
        duration_ms: Math.round(performance.now() - startedAt),
        game,
        card_id: cardId,
      },
      'Pricing provider request failed.',
    );
    throw new PricingProviderUnavailable(this.dependencies.exception);
  }

  private logProviderSuccess(
    operation: PricingProviderOperation,
    game: CardGame,
    searchResult: PricingSearchResult | undefined,
    startedAt: number,
    cardId: string | undefined,
    resultCount: number,
  ) {
    this.logger.info(
      {
        event: PRICING_EVENT_MAP.PROVIDER_REQUEST_COMPLETED,
        outcome: 'success',
        provider: this.client.provider,
        provider_operation: operation,
        pricing_source: this.client.source,
        game,
        card_id: cardId,
        result_count: resultCount,
        provider_result_count: searchResult?.providerResultCount,
        rejected_count: searchResult?.rejectedCount,
        missing_base_variant_count: searchResult?.missingBaseVariantCount,
        priced_count: searchResult?.records.filter(record => record.card.pricing.market != null).length,
        duration_ms: Math.round(performance.now() - startedAt),
      },
      'Completed a pricing provider request.',
    );
  }

  private logCache(
    event: Extract<PricingLogFields['event'], `pricing.${string}.cache`>,
    cacheStatus: NonNullable<PricingLogFields['cache_status']>,
    resultCount: number,
    cardId?: string,
  ) {
    this.logger.info(
      {
        event,
        outcome: 'success',
        cache_status: cacheStatus,
        result_count: resultCount,
        card_id: cardId,
        pricing_source: this.client.source,
      },
      'Completed a card pricing cache lookup.',
    );
  }
}
