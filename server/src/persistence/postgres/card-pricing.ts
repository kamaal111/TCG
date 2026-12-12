import assert from 'node:assert/strict';

import { compactMap } from '@kamaalio/kamaal/arrays';
import {
  anyOf,
  coalesce,
  excluded,
  isDistinctFrom,
  isNotDistinctFrom,
  jsonText,
  lower,
  regexpReplaceAll,
  stringPosition,
  trim,
  upper,
} from 'drizzle-extensions/postgres';
import { and, desc, eq, inArray, isNull, or } from 'drizzle-orm';

import { cachedMarketAmount } from './search-sort.ts';
import type { CardPricingRepository } from '../../card-pricing/repository.ts';
import { legacyVariantSeparator } from '../../card-pricing/scrydex/printing-id.ts';
import type {
  CardGame,
  PricingSource,
  CardPriceRow,
  CardPriceSearchRow,
  CardPriceUpsertValues,
} from '../../card-pricing/types.ts';
import { readEnglishSearchAlias } from '../../card-pricing/utils/english-search-alias.ts';
import { cachedIllustrator } from '../../card-pricing/utils/illustrator.ts';
import { normalizeCardNumber, normalizeName } from '../../card-pricing/utils/query.ts';
import type { OwnedCard } from '../../cards/types.ts';
import type { Database } from '../../db/index.ts';
import { cardPrice, cardPriceSearch } from '../../db/schema/card-pricing.ts';
import { card, cardMetadata } from '../../db/schema/cards.ts';
import type { ForexDisplayContext } from '../../forex/display.ts';
import { RarityLabelSchema } from '../../schemas/rarity-filter.ts';
import { isNonEmpty, type NonEmptyArray } from '../../utils/type-utils.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

export class PostgresCardPricingRepository implements CardPricingRepository {
  private readonly db: Database;
  private readonly identity: AuthenticatedIdentity;

  constructor(db: Database, identity: AuthenticatedIdentity) {
    this.db = db;
    this.identity = identity;
  }

  private get userId() {
    return this.identity.requireUserId();
  }

  /**
   * Gets the cached price for a card by its provider identity and pricing date.
   *
   * @param game Card game the price belongs to.
   * @param pricingSource Provider and client mode that produced the identifier.
   * @param pricingCardId Provider card identifier.
   * @param pricedOn Pricing date the cache entry applies to.
   * @returns The cached price row, or undefined when absent.
   */
  getCachedCardPrice(
    pricingSource: PricingSource,
    game: CardGame,
    pricingCardId: string,
    pricedOn: string,
  ): Promise<CardPriceRow | undefined> {
    return this.db.query.cardPrice.findFirst({ where: { pricingSource, game, pricingCardId, pricedOn } });
  }

  async cachedSortPrices(
    source: PricingSource,
    game: CardGame,
    ids: readonly string[],
    display: ForexDisplayContext,
  ): Promise<ReadonlyMap<string, string>> {
    if (ids.length === 0) {
      return new Map();
    }

    const latest = this.db
      .selectDistinctOn([cardPrice.pricingCardId], {
        id: cardPrice.pricingCardId,
        prices: cardPrice.prices,
      })
      .from(cardPrice)
      .where(and(eq(cardPrice.pricingSource, source), eq(cardPrice.game, game), inArray(cardPrice.pricingCardId, ids)))
      .orderBy(cardPrice.pricingCardId, desc(cardPrice.pricedOn))
      .as('latest_prices');

    const rows = await this.db
      .select({
        id: latest.id,
        amount: cachedMarketAmount(latest.prices, display),
      })
      .from(latest);

    return new Map(compactMap(rows, ({ id, amount }) => (amount != null ? ([id, amount] as const) : undefined)));
  }

  getCachedCardPricesById(pricingSource: PricingSource, ids: readonly string[]): Promise<CardPriceRow[]> {
    if (ids.length === 0) {
      return Promise.resolve([]);
    }

    return this.db
      .select()
      .from(cardPrice)
      .where(and(eq(cardPrice.pricingSource, pricingSource), anyOf(cardPrice.id, ids, 'text')));
  }

  async findCachedPrinting(
    pricingSource: PricingSource,
    game: CardGame,
    printing: { name: string; setName: string; cardNumber: string },
  ): Promise<string | undefined> {
    const separator = legacyVariantSeparator(pricingSource);

    const matches = await this.db
      .selectDistinct({ pricingCardId: cardPrice.pricingCardId })
      .from(cardPrice)
      .where(
        and(
          eq(cardPrice.pricingSource, pricingSource),
          eq(cardPrice.game, game),
          isNull(jsonText(cardPrice.prices, 'parentPricingId')),
          separator != null ? eq(stringPosition(cardPrice.pricingCardId, separator), 0) : undefined,
          eq(
            upper(trim(regexpReplaceAll(cardPrice.cardNumber, '[[:space:]]+', ' '))),
            normalizeCardNumber(printing.cardNumber),
          ),
          eq(
            lower(trim(regexpReplaceAll(cardPrice.name, '[[:space:]]+', ' '))),
            normalizeName(printing.name).toLowerCase(),
          ),
          eq(
            lower(trim(regexpReplaceAll(jsonText(cardPrice.prices, 'setName'), '[[:space:]]+', ' '))),
            normalizeName(printing.setName).toLowerCase(),
          ),
        ),
      )
      .limit(2);

    return matches.length === 1 ? matches[0]?.pricingCardId : undefined;
  }

  /**
   * Gets cached prices for provider card identifiers and a pricing date.
   *
   * @param game Card game the prices belong to.
   * @param pricingSource Provider and client mode that produced the identifiers.
   * @param pricingCardIds Provider card identifiers to look up.
   * @param pricedOn Pricing date the cache entries apply to.
   * @returns The cached price rows found, empty when `pricingCardIds` is empty.
   */
  getCachedCardPrices(
    pricingSource: PricingSource,
    game: CardGame,
    pricingCardIds: string[],
    pricedOn: string,
  ): Promise<CardPriceRow[]> {
    if (pricingCardIds.length === 0) {
      return Promise.resolve([]);
    }

    return this.db.query.cardPrice.findMany({
      where: { pricingSource, game, pricedOn, pricingCardId: { in: pricingCardIds } },
    });
  }

  /**
   * Inserts or refreshes the cached price for a single card.
   *
   * @param values Card, pricing, and source data to persist.
   * @returns The upserted price row.
   */
  async upsertCardPrice(values: CardPriceUpsertValues): Promise<CardPriceRow> {
    const [row] = await this.upsertCardPrices([values]);

    return row;
  }

  /**
   * Inserts or refreshes the cached prices for a batch of cards.
   *
   * @param values Card, pricing, and source data to persist for each card.
   * @returns The upserted price rows.
   */
  async upsertCardPrices(values: NonEmptyArray<CardPriceUpsertValues>): Promise<NonEmptyArray<CardPriceRow>> {
    return this.db.transaction(async tx => {
      const rows = await tx
        .insert(cardPrice)
        .values(
          values.map(value => ({
            game: value.game,
            pricingCardId: value.card.id,
            cardNumber: value.card.cardNumber,
            name: value.card.name,
            pricedOn: value.pricedOn,
            prices: value.card.pricing,
            raw: value.raw,
            pricingSource: value.pricingSource,
          })),
        )
        .onConflictDoUpdate({
          target: [cardPrice.pricingSource, cardPrice.game, cardPrice.pricingCardId, cardPrice.pricedOn],
          set: {
            cardNumber: excluded(cardPrice.cardNumber),
            name: excluded(cardPrice.name),
            prices: excluded(cardPrice.prices),
            raw: excluded(cardPrice.raw),
            pricingSource: excluded(cardPrice.pricingSource),
            fetchedAt: new Date(),
          },
        })
        .returning();

      const metadata = new Map<string, typeof cardMetadata.$inferInsert>();

      for (const value of values) {
        const illustrator = cachedIllustrator({ prices: value.card.pricing, raw: value.raw });

        const alias = readEnglishSearchAlias({ ...value, prices: value.card.pricing });
        const rarity = RarityLabelSchema.safeParse(value.card.pricing.rarity).data;

        if (illustrator == null && alias == null && rarity == null) {
          continue;
        }

        const identity = JSON.stringify([value.pricingSource, value.game, value.card.id]);
        const existing = metadata.get(identity);

        metadata.set(identity, {
          pricingSource: value.pricingSource,
          game: value.game,
          pricingCardId: value.card.id,
          illustrator: illustrator ?? existing?.illustrator,
          rarity: rarity ?? existing?.rarity,
          englishSearchAlias: alias ?? existing?.englishSearchAlias,
        });
      }

      if (metadata.size > 0) {
        const illustrator = coalesce<string | null>(excluded(cardMetadata.illustrator), cardMetadata.illustrator);
        const rarity = coalesce<string | null>(excluded(cardMetadata.rarity), cardMetadata.rarity);

        const alias = coalesce<string | null>(
          excluded(cardMetadata.englishSearchAlias),
          cardMetadata.englishSearchAlias,
        );

        await tx
          .insert(cardMetadata)
          .values([...metadata.values()])
          .onConflictDoUpdate({
            target: [cardMetadata.pricingSource, cardMetadata.game, cardMetadata.pricingCardId],
            set: { illustrator, rarity, englishSearchAlias: alias },
            setWhere: or(
              isDistinctFrom(cardMetadata.illustrator, illustrator),
              isDistinctFrom(cardMetadata.rarity, rarity),
              isDistinctFrom(cardMetadata.englishSearchAlias, alias),
            ),
          });
      }

      assert(isNonEmpty(rows), 'Card price upsert did not return any rows');

      return rows;
    });
  }

  /**
   * Gets the cached search result for a normalized query and pricing date.
   *
   * @param pricingSource Provider and client mode that owns the cached search.
   * @param game Card game the search belongs to.
   * @param normalizedQueryKey Normalized search query key.
   * @param pricedOn Pricing date the cache entry applies to.
   * @returns The cached search row, or undefined when absent.
   */
  getCachedSearch(
    pricingSource: PricingSource,
    game: CardGame,
    normalizedQueryKey: string,
    pricedOn: string,
  ): Promise<CardPriceSearchRow | undefined> {
    return this.db.query.cardPriceSearch.findFirst({
      where: { pricingSource, game, queryKey: normalizedQueryKey, pricedOn },
    });
  }

  /**
   * Inserts or refreshes cached provider card identifiers for a search query.
   *
   * @param values Source, game, query key, pricing date, and matching provider identifiers.
   */
  async upsertSearch(values: {
    pricingSource: PricingSource;
    game: CardGame;
    queryKey: string;
    pricedOn: string;
    pricingCardIds: string[];
    hasMore: boolean;
  }): Promise<void> {
    await this.db
      .insert(cardPriceSearch)
      .values(values)
      .onConflictDoUpdate({
        target: [
          cardPriceSearch.pricingSource,
          cardPriceSearch.game,
          cardPriceSearch.queryKey,
          cardPriceSearch.pricedOn,
        ],
        set: { pricingCardIds: values.pricingCardIds, hasMore: values.hasMore, fetchedAt: new Date() },
      });
  }

  /**
   * Links an owned card to its resolved provider identity when owned by the current session user.
   *
   * @param owned Owned card as read before pricing.
   * @param pricingCardId Provider card identifier to link.
   * @param pricingSource Provider and client mode that owns the identifier.
   */
  async setOwnedCardPricingIdentity(
    owned: OwnedCard,
    pricingCardId: string,
    pricingSource: PricingSource,
  ): Promise<void> {
    await this.db
      .update(card)
      .set({ pricingCardId, pricingSource })
      .where(
        and(
          eq(card.id, owned.id),
          eq(card.userId, this.userId),
          eq(card.game, owned.game),
          eq(card.name, owned.name),
          eq(card.setName, owned.setName),
          eq(card.cardNumber, owned.cardNumber),
          isNotDistinctFrom(card.pricingCardId, owned.pricingCardId),
          isNotDistinctFrom(card.pricingSource, owned.pricingSource),
        ),
      );
  }
}
