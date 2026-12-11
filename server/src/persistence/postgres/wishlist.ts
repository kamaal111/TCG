import { compactMap } from '@kamaalio/kamaal/arrays';
import { InvalidValidation } from '@tcg/http/exceptions';
import { anyOf, coalesce, descNullsLast, jsonText, trim } from 'drizzle-extensions/postgres';
import { and, eq, inArray, type SQL } from 'drizzle-orm';
import { alias } from 'drizzle-orm/pg-core';

import { cardListChoices, cardListPredicates } from './card-list-filters.ts';
import { PostgresCardMetadataRepository } from './card-metadata.ts';
import { bumpCollections, lockCollections } from './collection-transactions.ts';
import {
  cursorTimestamp,
  descendingPageAfter,
  cardSearchSortKey,
  searchOrder,
  validateCardListSortCursor,
} from './search-sort.ts';
import { proxyURLForOriginURL } from '../../card-images/keys.ts';
import { resolvePrintingLanguages, type PrintingLanguageFilter } from '../../card-pricing/printing-languages.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { pricedCardMetadata } from '../../card-pricing/utils/pricing.ts';
import { printingKey } from '../../card-pricing/utils/printing-key.ts';
import type { Database } from '../../db/index.ts';
import { binderPage, cardCollection, collectionSlot } from '../../db/schema/cards.ts';
import { cardMetadata, cardPrice, wishlist } from '../../db/schema/index.ts';
import type { ForexDisplayContext } from '../../forex/display.ts';
import { rarityCursorScope } from '../../schemas/rarity-filter.ts';
import { searchSortScope } from '../../schemas/search-sort.ts';
import { cursorPage } from '../../utils/pagination.ts';
import type { WishlistRepository } from '../../wishlist/repository.ts';
import { WishlistCardSchema } from '../../wishlist/schemas/responses.ts';
import { encodeWishlistCursor } from '../../wishlist/utils/pagination.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

const PAGE_SIZE = 50;
const savedPrice = alias(cardPrice, 'saved_price');
const savedPriceId = eq(savedPrice.id, jsonText(wishlist.card, 'id'));

type Transaction = Parameters<Parameters<Database['transaction']>[0]>[0];

async function wishlistLanguagePredicate(
  tx: Transaction,
  languageFilter: PrintingLanguageFilter | undefined,
  scope: SQL | undefined,
) {
  if (languageFilter == null) {
    return undefined;
  }

  if (languageFilter.catalog?.printingLanguages == null) {
    return anyOf(wishlist.printingKey, [], 'text');
  }

  const candidates = await tx
    .select({
      key: wishlist.printingKey,
      game: savedPrice.game,
      pricingSource: savedPrice.pricingSource,
      pricingCardId: savedPrice.pricingCardId,
    })
    .from(wishlist)
    .innerJoin(savedPrice, savedPriceId)
    .where(scope);

  const languages = resolvePrintingLanguages(
    languageFilter.catalog,
    candidates.filter(candidate => printingKey(candidate) === candidate.key),
  );

  const keys = compactMap(candidates, ({ key }) => {
    const language = languages.get(key);

    return language != null && languageFilter.codes.includes(language) ? key : undefined;
  });

  return anyOf(wishlist.printingKey, keys, 'text');
}

export class PostgresWishlistRepository implements WishlistRepository {
  private readonly db: Database;
  private readonly metadata: PostgresCardMetadataRepository;
  private readonly identity: AuthenticatedIdentity;

  constructor(db: Database, identity: AuthenticatedIdentity) {
    this.db = db;
    this.metadata = new PostgresCardMetadataRepository(db, identity);
    this.identity = identity;
  }

  async list(
    { cursor, game, query, set_name, illustrator, rarity, sort }: Parameters<WishlistRepository['list']>[0],
    baseURL: string,
    sortDisplay?: ForexDisplayContext,
    languageFilter?: PrintingLanguageFilter,
  ) {
    const sortScope = searchSortScope(sort, sortDisplay, [
      game,
      query,
      set_name?.toSorted(),
      illustrator?.toSorted(),
      rarity?.toSorted(),
    ]);

    validateCardListSortCursor(cursor, sortScope, sort);
    const rarityScope = rarityCursorScope(rarity ?? []);

    if (cursor != null && (cursor.rarityScope !== rarityScope || cursor.languageScope !== languageFilter?.scope)) {
      throw new InvalidValidation(undefined, [{ path: ['cursor'], message: 'Invalid pagination cursor' }]);
    }

    const savedGame = jsonText(wishlist.card, 'game');
    const savedName = jsonText(wishlist.card, 'name');
    const savedSet = jsonText(wishlist.card, 'set_name');
    const savedRarity = trim(jsonText(wishlist.card, 'rarity'));
    const credit = coalesce<string | null>(cardMetadata.illustrator, jsonText(wishlist.card, 'illustrator'));

    const englishSearchAlias = coalesce<string | null>(
      cardMetadata.englishSearchAlias,
      this.metadata.cachedEnglishSearchAlias(savedPrice),
      jsonText(wishlist.card, 'english_search_alias'),
    );

    const columns = {
      game: savedGame,
      setName: savedSet,
      illustrator: credit,
      rarity: savedRarity,
      name: savedName,
      englishSearchAlias,
      cardNumber: jsonText(wishlist.card, 'card_number'),
    };

    const filters = cardListPredicates(columns, {
      game,
      query,
      setNames: set_name ?? [],
      illustrators: illustrator ?? [],
      rarities: rarity,
    });

    const ownership = and(eq(wishlist.userId, this.identity.requireUserId()), filters.game);

    const metadataIdentity = and(
      eq(savedGame, CARD_GAME_MAP.POKEMON),
      eq(savedPrice.game, CARD_GAME_MAP.POKEMON),
      eq(cardMetadata.pricingSource, savedPrice.pricingSource),
      eq(cardMetadata.game, savedPrice.game),
      eq(cardMetadata.pricingCardId, savedPrice.pricingCardId),
    );

    const defaultAfter =
      cursor != null
        ? descendingPageAfter(wishlist.savedAt, wishlist.printingKey, {
            timestamp: cursor.savedAt,
            id: cursor.printingKey,
          })
        : undefined;

    return this.db.transaction(
      async tx => {
        const languageMatches = await wishlistLanguagePredicate(tx, languageFilter, ownership);

        const sets = await tx
          .selectDistinct({ name: savedSet.as('name') })
          .from(wishlist)
          .where(and(ownership, filters.setChoice))
          .orderBy(({ name }) => name);

        const illustrators = await tx
          .selectDistinct({ name: credit.as('name') })
          .from(wishlist)
          .leftJoin(savedPrice, savedPriceId)
          .leftJoin(cardMetadata, metadataIdentity)
          .where(and(ownership, filters.illustratorChoice(savedGame)))
          .orderBy(({ name }) => name);

        const rarities = await tx
          .selectDistinct({ name: savedRarity })
          .from(wishlist)
          .where(and(ownership, filters.rarityChoice));

        const { key, quote } = cardSearchSortKey(
          tx,
          sort,
          { source: savedPrice.pricingSource, game: savedPrice.game, pricingCardID: savedPrice.pricingCardId },
          columns,
          sortDisplay,
        );

        const sorted =
          sort != null
            ? searchOrder(
                sort,
                key,
                wishlist.printingKey,
                cursor != null ? { value: cursor.sortValue, id: cursor.printingKey } : undefined,
              )
            : undefined;

        const pageQuery = tx
          .select({
            card: wishlist.card,
            illustrator: credit,
            englishSearchAlias,
            pricingIdentity: {
              pricingSource: savedPrice.pricingSource,
              game: savedPrice.game,
              pricingCardId: savedPrice.pricingCardId,
            },
            printingKey: wishlist.printingKey,
            savedAt: cursorTimestamp(wishlist.savedAt),
            sortValue: key,
          })
          .from(wishlist)
          .leftJoin(savedPrice, savedPriceId)
          .leftJoin(cardMetadata, metadataIdentity);

        const source =
          quote != null
            ? pageQuery.leftJoinLateral(quote, eq(quote.pricingCardID, savedPrice.pricingCardId))
            : pageQuery;

        const rows = await source
          .where(and(ownership, filters.matches, languageMatches, sorted?.after ?? defaultAfter))
          .orderBy(...(sorted?.ordering ?? [descNullsLast(wishlist.savedAt), descNullsLast(wishlist.printingKey)]))
          .limit(PAGE_SIZE + 1);

        const { page, nextCursor } = cursorPage(rows, PAGE_SIZE, row => {
          return encodeWishlistCursor({
            savedAt: row.savedAt,
            printingKey: row.printingKey,
            rarityScope,
            languageScope: languageFilter?.scope,
            sortScope,
            sortValue: row.sortValue ?? undefined,
          });
        });

        const entries = page.map(
          ({ card: { originImageURL, ...card }, illustrator, englishSearchAlias, pricingIdentity }) => ({
            card: {
              ...card,
              illustrator: illustrator ?? undefined,
              english_search_alias: englishSearchAlias ?? undefined,
              image_url: originImageURL != null ? proxyURLForOriginURL(originImageURL, baseURL) : undefined,
            },
            pricingIdentity:
              pricingIdentity != null && printingKey(pricingIdentity) === card.printing_key
                ? pricingIdentity
                : undefined,
          }),
        );

        const pageWithChoices = {
          entries,
          ...cardListChoices(sets, illustrators, rarities),
        };

        return { ...pageWithChoices, nextCursor };
      },
      { isolationLevel: 'repeatable read', accessMode: 'read only' },
    );
  }

  async savedPrintingKeys(printingKeys: readonly string[]): Promise<ReadonlySet<string>> {
    const userId = this.identity.requireUserId();
    const keys = [...new Set(printingKeys)];

    if (keys.length === 0) {
      return new Set();
    }

    const rows = await this.db
      .select({ printingKey: wishlist.printingKey })
      .from(wishlist)
      .where(and(eq(wishlist.userId, userId), inArray(wishlist.printingKey, keys)));

    return new Set(rows.map(row => row.printingKey));
  }

  async save(pricedCardId: string): Promise<boolean> {
    const userId = this.identity.requireUserId();
    const [pricedCard] = await this.db.select().from(cardPrice).where(eq(cardPrice.id, pricedCardId)).limit(1);

    if (pricedCard == null) {
      return false;
    }

    const card = WishlistCardSchema.parse(pricedCardMetadata(pricedCard));
    await this.db
      .insert(wishlist)
      .values({ userId, printingKey: card.printing_key, card: { ...card, originImageURL: pricedCard.prices.image } })
      .onConflictDoNothing({ target: [wishlist.userId, wishlist.printingKey] });

    return true;
  }

  async remove(printingKey: string): Promise<void> {
    await this.db.transaction(async tx => {
      await lockCollections(tx, this.identity);
      const owner = this.identity.requireUserId();

      const affected = await tx
        .selectDistinct({ id: cardCollection.id })
        .from(collectionSlot)
        .innerJoin(binderPage, eq(binderPage.id, collectionSlot.pageId))
        .innerJoin(cardCollection, eq(cardCollection.id, binderPage.collectionId))
        .where(
          and(
            eq(cardCollection.userId, owner),
            eq(collectionSlot.wishlistUserId, owner),
            eq(collectionSlot.wishlistPrintingKey, printingKey),
          ),
        );

      await tx.delete(wishlist).where(this.ownedPrinting(printingKey));
      await bumpCollections(
        tx,
        this.identity,
        affected.map(entry => entry.id),
      );
    });
  }

  private ownedPrinting(printingKey: string) {
    return and(eq(wishlist.userId, this.identity.requireUserId()), eq(wishlist.printingKey, printingKey));
  }
}
