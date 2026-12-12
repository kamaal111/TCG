import assert from 'node:assert/strict';
import crypto from 'node:crypto';

import { compactMap } from '@kamaalio/kamaal/arrays';
import { omit } from '@kamaalio/kamaal/objects';
import { InvalidValidation } from '@tcg/http/exceptions';
import type { CardImportProgress } from '@tcg/http/progress';
import { cursorPage } from '@tcg/pagination';
import {
  anyOf,
  caseOn,
  cast,
  collate,
  descNullsLast,
  excluded,
  expression,
  jsonbToTextRecordset,
  now,
  qualifiedColumn,
} from 'drizzle-extensions/postgres';
import {
  and,
  eq,
  exists,
  getColumns,
  gt,
  ilike,
  inArray,
  isNotNull,
  isNull,
  notInArray,
  or,
  sum,
  type SQL,
} from 'drizzle-orm';

import { aggregateCardListChoices, cardListChoices, cardListPredicates } from './card-list-filters.ts';
import { PostgresCardMetadataRepository } from './card-metadata.ts';
import { PostgresCardTagRepository, selectCardTags } from './card-tags.ts';
import { PostgresCollectionSlotRepository } from './collection-slots.ts';
import {
  bumpCollections,
  clearPlacements,
  collectionMembership,
  lockCollections,
  membershipFilter,
  reconcilePlacements,
} from './collection-transactions.ts';
import {
  cursorTimestamp,
  descendingPageAfter,
  cardSearchSortKey,
  searchOrder,
  validateCardListSortCursor,
} from './search-sort.ts';
import { resolvePrintingLanguages, type PrintingLanguageFilter } from '../../card-pricing/printing-languages.ts';
import { savedPrintingKey } from '../../card-pricing/printing-reference.ts';
import type { OwnedCardPriceResponse } from '../../card-pricing/schemas/responses.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { conditionValue } from '../../card-pricing/utils/conditions.ts';
import { marketPurchaseAmount } from '../../cards/domain/purchase-price.ts';
import { CardNotFound, InvalidCatalogPrinting } from '../../cards/exceptions.ts';
import {
  pricingLinkFields,
  decimalScale,
  cardFields,
  purchaseBatchFields,
  importMatches,
  sameCardIdentity,
} from '../../cards/policies.ts';
import type { CardRepository, ResolvedCSVCard } from '../../cards/repository.ts';
import { OWNED_CARD_UPDATED_SORT } from '../../cards/schemas/list-filters.ts';
import type { ImportCard, UpdateCard } from '../../cards/schemas/payloads.ts';
import type { DeleteCardsResponse, ImportCardsResponse } from '../../cards/schemas/responses.ts';
import type { CardTag, CardTagSelection, NewCardTag } from '../../cards/schemas/tags.ts';
import type { CardWithPurchases, CardCollection, CatalogPrinting, ConditionQuantity } from '../../cards/types.ts';
import { CardCursorTimestampSchema, encodeCardCursor } from '../../cards/utils/pagination.ts';
import { purchaseQuantities } from '../../cards/utils/quantities.ts';
import { DEFAULT_COLLECTION_POLICY, DEFAULT_IMPORT_POLICY, type ApplicationConfig } from '../../config.ts';
import type { Database } from '../../db/index.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card, cardMetadata, cardConditionQuantity, cardPurchaseBatch } from '../../db/schema/cards.ts';
import { rarityCursorScope } from '../../schemas/rarity-filter.ts';
import { searchSortScope, validateSortCursor } from '../../schemas/search-sort.ts';
import { literalSubstringPattern } from '../../utils/search.ts';
import type { AuthenticatedIdentity, RepositoryDiagnostics } from '../contracts.ts';

type Transaction = Parameters<Parameters<Database['transaction']>[0]>[0];

async function ownedLanguagePredicate(
  tx: Transaction,
  languageFilter: PrintingLanguageFilter | undefined,
  scope: SQL | undefined,
) {
  if (languageFilter == null) {
    return undefined;
  }

  if (languageFilter.catalog?.printingLanguages == null) {
    return anyOf(card.id, [], 'uuid');
  }

  const candidates = await tx
    .select({
      id: card.id,
      game: card.game,
      pricingSource: card.pricingSource,
      pricingCardId: card.pricingCardId,
    })
    .from(card)
    .where(and(scope, isNotNull(card.pricingCardId)));

  const languages = resolvePrintingLanguages(languageFilter.catalog, candidates);

  const ids = compactMap(candidates, candidate => {
    const language = languages.get(savedPrintingKey(candidate) ?? '');

    return language != null && languageFilter.codes.includes(language) ? candidate.id : undefined;
  });

  return anyOf(card.id, ids, 'uuid');
}

type PurchaseWrite = typeof cardPurchaseBatch.$inferInsert;

type CardPolicy = Pick<
  ApplicationConfig,
  'CARD_IMPORT_BATCH_SIZE' | 'CARD_IMPORT_PURCHASE_BATCH_SIZE' | 'COLLECTION_MAX_PAGES'
>;

export const DEFAULT_CARD_POLICY = {
  ...DEFAULT_IMPORT_POLICY,
  COLLECTION_MAX_PAGES: DEFAULT_COLLECTION_POLICY.COLLECTION_MAX_PAGES,
};

export class PostgresCardRepository implements CardRepository {
  private readonly db: Database;
  private readonly metadata: PostgresCardMetadataRepository;
  private readonly tagRepository: PostgresCardTagRepository;
  private readonly slotRepository: PostgresCollectionSlotRepository;
  private readonly identity: AuthenticatedIdentity;
  private readonly diagnostics: RepositoryDiagnostics;
  private readonly config: CardPolicy;

  constructor(db: Database, identity: AuthenticatedIdentity, diagnostics: RepositoryDiagnostics, config: CardPolicy) {
    this.db = db;
    this.metadata = new PostgresCardMetadataRepository(db, identity);
    this.tagRepository = new PostgresCardTagRepository(db, identity);
    this.slotRepository = new PostgresCollectionSlotRepository(identity);
    this.identity = identity;
    this.diagnostics = diagnostics;
    this.config = config;
  }

  private get userId() {
    return this.identity.requireUserId();
  }

  listTags(query: Parameters<CardRepository['listTags']>[0]) {
    return this.tagRepository.list(query);
  }

  updateTag(tagId: string, values: NewCardTag) {
    return this.tagRepository.update(tagId, values);
  }

  async listSetOwnership(game: typeof card.$inferSelect.game) {
    return await this.db
      .selectDistinct({
        pricingCardId: card.pricingCardId,
        pricingSource: card.pricingSource,
        setName: card.setName,
        cardNumber: card.cardNumber,
      })
      .from(card)
      .where(
        and(
          eq(card.userId, this.userId),
          eq(card.game, game),
          exists(
            this.db
              .select({ id: cardConditionQuantity.id })
              .from(cardConditionQuantity)
              .where(and(eq(cardConditionQuantity.cardId, card.id), gt(cardConditionQuantity.quantity, 0))),
          ),
        ),
      );
  }

  async listPrintingOwnership(pricedCardIds: readonly string[]): Promise<Map<string, ConditionQuantity[]>> {
    if (pricedCardIds.length === 0) {
      return new Map();
    }

    const quantities = await this.db
      .select({
        pricedCardId: cardPrice.id,
        condition: cardConditionQuantity.condition,
        quantity: sum(cardConditionQuantity.quantity).mapWith(Number),
      })
      .from(cardPrice)
      .innerJoin(
        card,
        and(
          eq(card.userId, this.userId),
          eq(card.game, cardPrice.game),
          eq(card.pricingSource, cardPrice.pricingSource),
          eq(card.pricingCardId, cardPrice.pricingCardId),
        ),
      )
      .innerJoin(cardConditionQuantity, eq(cardConditionQuantity.cardId, card.id))
      .where(and(inArray(cardPrice.id, pricedCardIds), gt(cardConditionQuantity.quantity, 0)))
      .groupBy(cardPrice.id, cardConditionQuantity.condition)
      .orderBy(cardConditionQuantity.condition);

    const ownership = new Map<string, ConditionQuantity[]>();

    for (const { pricedCardId, condition, quantity } of quantities) {
      assert(quantity != null);

      const totals = ownership.get(pricedCardId) ?? [];
      totals.push({ condition, quantity });
      ownership.set(pricedCardId, totals);
    }

    return ownership;
  }

  /**
   * Returns one owned-card page and all game-scoped set choices from one
   * database snapshot. Set choices do not depend on the set filter or cursor.
   */
  async listCollection(options: Parameters<CardRepository['listCollection']>[0]): Promise<CardCollection> {
    const { limit, cursor, sort, sortDisplay, languageFilter } = options;

    const sortScope = searchSortScope(sort, sortDisplay, [
      options.collection_id,
      options.query,
      options.game,
      options.setNames.toSorted(),
      options.illustrators.toSorted(),
      options.rarities?.toSorted() ?? [],
    ]);

    const sortsByUpdate = sort === OWNED_CARD_UPDATED_SORT.ASCENDING || sort === OWNED_CARD_UPDATED_SORT.DESCENDING;

    if (sortsByUpdate) {
      validateSortCursor(cursor, sortScope, value => CardCursorTimestampSchema.safeParse(value).success);
    } else {
      validateCardListSortCursor(cursor, sortScope, sort);
    }

    const rarityScope = rarityCursorScope(options.rarities ?? []);

    if (
      cursor != null &&
      (cursor.rarityScope !== rarityScope ||
        cursor.tagId !== options.tag_id ||
        cursor.languageScope !== languageFilter?.scope)
    ) {
      throw new InvalidValidation(undefined, [{ path: ['cursor'], message: 'Invalid pagination cursor' }]);
    }

    const columns = {
      game: card.game,
      setName: card.setName,
      illustrator: cardMetadata.illustrator,
      rarity: cardMetadata.rarity,
      name: card.name,
      englishSearchAlias: cardMetadata.englishSearchAlias,
      cardNumber: card.cardNumber,
    };

    const match = options.catalogMatches;
    const name = match?.qualifier ? literalSubstringPattern(match.qualifier) : undefined;

    const catalogIds =
      match != null
        ? compactMap([...match.idsBySource], ([source, ids]) => {
            return ids.length > 0
              ? and(eq(card.pricingSource, source), anyOf(card.pricingCardId, ids, 'text'))
              : undefined;
          })
        : [];

    const catalogMatch =
      catalogIds.length > 0
        ? and(
            eq(card.game, CARD_GAME_MAP.POKEMON),
            or(...catalogIds),
            name != null ? or(ilike(columns.name, name), ilike(columns.englishSearchAlias, name)) : undefined,
          )
        : undefined;

    const filters = cardListPredicates(columns, { ...options, catalogMatch });

    const defaultAfter =
      cursor != null
        ? descendingPageAfter(card.createdAt, card.id, { timestamp: cursor.createdAt, id: cursor.id })
        : undefined;

    const result = await this.db.transaction(
      async tx => {
        const selectedCollection =
          options.collection_id != null
            ? await collectionMembership(tx, this.identity, options.collection_id)
            : undefined;

        const ownership = and(
          eq(card.userId, this.userId),
          filters.game,
          selectedCollection !== undefined ? membershipFilter(selectedCollection) : undefined,
        );

        const tag = options.tag_id != null ? this.tagRepository.assignmentPredicate(tx, options.tag_id) : undefined;

        const languageMatches = await ownedLanguagePredicate(tx, languageFilter, and(ownership, tag));

        const metadataIdentity = and(
          eq(cardMetadata.game, card.game),
          eq(cardMetadata.pricingSource, card.pricingSource),
          eq(cardMetadata.pricingCardId, card.pricingCardId),
        );

        const { key, quote } = sortsByUpdate
          ? { key: collate(cursorTimestamp(card.updatedAt), 'C'), quote: undefined }
          : cardSearchSortKey(
              tx,
              sort,
              { source: card.pricingSource, game: card.game, pricingCardID: card.pricingCardId },
              columns,
              sortDisplay,
            );

        const sorted =
          sort != null
            ? searchOrder(sort, key, card.id, cursor != null ? { value: cursor.sortValue, id: cursor.id } : undefined)
            : undefined;

        const pageQuery = tx
          .select({
            ...getColumns(card),
            illustrator: cardMetadata.illustrator,
            rarity: cardMetadata.rarity,
            englishSearchAlias: cardMetadata.englishSearchAlias,
            cursorCreatedAt: cursorTimestamp(card.createdAt),
            sortValue: key,
          })
          .from(card)
          .leftJoin(cardMetadata, metadataIdentity);

        const source =
          quote != null ? pageQuery.leftJoinLateral(quote, eq(quote.pricingCardID, card.pricingCardId)) : pageQuery;

        const rows = await source
          .where(and(ownership, filters.matches, tag, languageMatches, sorted?.after ?? defaultAfter))
          .orderBy(...(sorted?.ordering ?? [descNullsLast(card.createdAt), descNullsLast(card.id)]))
          .limit(limit + 1);

        const { page, nextCursor } = cursorPage(rows, limit, row => {
          return encodeCardCursor({
            createdAt: row.cursorCreatedAt,
            id: row.id,
            rarityScope,
            languageScope: languageFilter?.scope,
            tagId: options.tag_id,
            sortScope,
            sortValue: row.sortValue ?? undefined,
          });
        });

        const cards: CardWithPurchases[] = page.map(card => {
          const ownedCard = omit(card, ['cursorCreatedAt', 'sortValue']);

          return { ...ownedCard, purchaseBatches: [] };
        });

        const cardsById = new Map(cards.map(ownedCard => [ownedCard.id, ownedCard]));

        if (cards.length > 0) {
          const batches = await tx
            .select({
              id: cardPurchaseBatch.id,
              cardId: cardPurchaseBatch.cardId,
              condition: cardPurchaseBatch.condition,
              quantity: cardPurchaseBatch.quantity,
              purchasePrice: cardPurchaseBatch.purchasePrice,
              currency: cardPurchaseBatch.currency,
              automaticPriceDate: cardPurchaseBatch.automaticPriceDate,
            })
            .from(cardPurchaseBatch)
            .innerJoin(card, eq(cardPurchaseBatch.cardId, card.id))
            .where(
              and(
                eq(card.userId, this.userId),
                inArray(
                  card.id,
                  cards.map(ownedCard => ownedCard.id),
                ),
              ),
            )
            .orderBy(cardPurchaseBatch.createdAt, cardPurchaseBatch.id);

          for (const batch of batches) {
            cardsById.get(batch.cardId)?.purchaseBatches.push(batch);
          }
        }

        const choices =
          options.include_filter_options === false
            ? cardListChoices([], [], [])
            : await this.listFilterChoices(tx, ownership, filters);

        const pageWithChoices = { cards: await this.tagRepository.withTags(tx, cards), ...choices };

        return { ...pageWithChoices, nextCursor };
      },
      { isolationLevel: 'repeatable read', accessMode: 'read only' },
    );

    return options.backfillEnglishAliases
      ? { ...result, cards: await this.metadata.backfillEnglishSearchAliases(result.cards) }
      : result;
  }

  private async listFilterChoices(
    tx: Transaction,
    ownership: ReturnType<typeof and>,
    filters: ReturnType<typeof cardListPredicates>,
  ) {
    const sets = await tx
      .selectDistinct({ name: card.setName })
      .from(card)
      .where(and(ownership, filters.setChoice))
      .orderBy(card.setName);

    const ownedIdentities = tx
      .selectDistinct({ game: card.game, pricingSource: card.pricingSource, pricingCardId: card.pricingCardId })
      .from(card)
      .where(and(ownership, isNotNull(card.pricingCardId)))
      .as('owned_identities');

    const [metadataChoices] = await tx
      .select({
        illustrators: aggregateCardListChoices(cardMetadata.illustrator, filters.illustratorChoice(cardMetadata.game)),
        rarities: aggregateCardListChoices(cardMetadata.rarity, filters.rarityChoice),
      })
      .from(ownedIdentities)
      .innerJoin(
        cardMetadata,
        and(
          eq(cardMetadata.game, ownedIdentities.game),
          eq(cardMetadata.pricingSource, ownedIdentities.pricingSource),
          eq(cardMetadata.pricingCardId, ownedIdentities.pricingCardId),
        ),
      );

    return cardListChoices(
      sets,
      metadataChoices?.illustrators?.map(name => ({ name })) ?? [],
      metadataChoices?.rarities?.map(name => ({ name })) ?? [],
    );
  }

  /**
   * Gets a card when it is owned by the current session user.
   *
   * @param cardId Card identifier.
   * @returns The card with its purchases, or undefined when absent.
   */
  async get(cardId: string): Promise<CardWithPurchases | undefined> {
    return this.db.transaction(
      async tx => {
        const cards = await this.readCards(tx, [cardId]);
        const [found] = await this.tagRepository.withTags(tx, cards);

        return found;
      },
      { isolationLevel: 'repeatable read', accessMode: 'read only' },
    );
  }

  getMany(cardIds: string[]): Promise<CardWithPurchases[]> {
    return this.readCards(this.db, cardIds);
  }

  private async readCards(db: Pick<Database, 'query'>, cardIds: string[]) {
    const cards = await db.query.card.findMany({
      where: { id: { in: cardIds }, userId: this.userId },
      with: {
        purchaseBatches: { orderBy: { createdAt: 'asc', id: 'asc' } },
        metadata: { columns: { illustrator: true, rarity: true, englishSearchAlias: true } },
      },
    });

    return cards.map(({ metadata, ...owned }) => ({
      ...owned,
      illustrator: metadata?.illustrator,
      rarity: metadata?.rarity,
      englishSearchAlias: metadata?.englishSearchAlias,
    }));
  }

  async getArtworkOrigins(cardIds: string[]) {
    const cards = await this.db.query.card.findMany({
      where: { id: { in: cardIds }, userId: this.userId },
      columns: { id: true },
      with: { cachedPrices: { columns: { prices: true }, orderBy: { pricedOn: 'desc' }, limit: 1 } },
    });

    return cards.map(({ id, cachedPrices: [cached] }) => ({ id, origin: cached?.prices.image ?? undefined }));
  }

  /**
   * Creates a card and its purchases for the current session user.
   *
   * @param values Card fields and purchases to persist.
   * @returns The created card with its purchases.
   */
  create(
    values: UpdateCard,
    { illustrator, ...identity }: CatalogPrinting,
    automaticPlacement?: boolean,
  ): Promise<CardWithPurchases> {
    if (values.purchases.some(batch => batch.id != null)) {
      throw new CardNotFound();
    }

    return this.db.transaction(async tx => {
      await lockCollections(tx, this.identity);
      const collectionId = await collectionMembership(tx, this.identity, values.collection_id);

      const ownedPrinting = { userId: this.userId, collectionId, ...identity };

      const [createdCard] = await tx
        .insert(card)
        .values({ ...ownedPrinting, notes: values.notes ?? null })
        .returning();

      assert(createdCard, 'Card insert did not return a row');

      await tx.insert(cardConditionQuantity).values(conditionQuantityRows(createdCard.id, values.purchases));

      const purchaseBatches = await tx
        .insert(cardPurchaseBatch)
        .values(values.purchases.map(batch => purchaseBatchFields(createdCard.id, batch)))
        .returning();

      const quantity = values.purchases.reduce((total, purchase) => total + purchase.quantity, 0);

      const placements = await this.slotRepository.fillWishlistSlots(tx, [
        {
          card: createdCard,
          quantity,
          explicitHome: automaticPlacement == null ? values.collection_id !== undefined : !automaticPlacement,
        },
      ]);

      const home = placements.get(createdCard.id);

      if (home !== undefined) {
        if (home !== collectionId) {
          await tx
            .update(card)
            .set({ collectionId: home, updatedAt: createdCard.updatedAt })
            .where(eq(card.id, createdCard.id));
        }
      } else {
        await this.slotRepository.placeCardInBinder({
          tx,
          collectionId,
          cardId: createdCard.id,
          quantity,
          maximumPages: this.config.COLLECTION_MAX_PAGES,
        });
        await bumpCollections(tx, this.identity, [collectionId]);
      }

      const selection = values.tags ?? [];

      const tags = selection.length > 0 ? await this.tagRepository.resolveForEdit(tx, selection) : [];

      await this.tagRepository.writeChanges(tx, [{ cardId: createdCard.id, before: [], after: tags }]);

      return {
        ...createdCard,
        collectionId: home === undefined ? collectionId : home,
        illustrator,
        purchaseBatches,
        tags,
      };
    });
  }

  importCards(inputs: ResolvedCSVCard[]): Promise<ImportCardsResponse> {
    return this.writeImportedCards(inputs);
  }

  restoreCards(inputs: ImportCard[], transaction: Transaction): Promise<ImportCardsResponse> {
    return this.writeImportedCards(inputs, transaction);
  }

  private async writeImportedCards(
    inputs: readonly (ImportCard | ResolvedCSVCard)[],
    transaction?: Transaction,
  ): Promise<ImportCardsResponse> {
    const started = performance.now();
    const uniqueInputs = new Map(inputs.map(input => [input.id, input]));
    const entries = uniqueInputs.values().toArray();
    const logger = this.diagnostics.cardsLogger;

    const progress: CardImportProgress = {
      stage: 'validated',
      lastCompletedStage: 'validated',
      transactionStatus: 'pending',
    };

    this.diagnostics.setImportProgress(progress);
    logger.info(
      {
        event: 'cards.import.validated',
        outcome: 'success',
        received_count: inputs.length,
        unique_count: entries.length,
      },
      'Validated cards for import.',
    );

    try {
      const run =
        transaction == null
          ? this.db.transaction.bind(this.db)
          : async (action: (tx: Transaction) => Promise<ImportCardsResponse>) => action(transaction);

      const response = await run(async tx => {
        let adjustments = 0;
        let importedCount = 0;
        let updatedCount = 0;
        let skippedCount = inputs.length - entries.length;
        const batchSize = this.config.CARD_IMPORT_BATCH_SIZE;
        const purchaseBatchSize = this.config.CARD_IMPORT_PURCHASE_BATCH_SIZE;
        const batchCount = Math.ceil(entries.length / batchSize);
        const processedOwnedIds = new Set<string>();

        progress.stage = 'lock_acquisition';
        const lockStarted = performance.now();
        await lockCollections(tx, this.identity);
        progress.lastCompletedStage = 'lock_acquired';
        logger.info(
          { event: 'cards.import.lock_acquired', outcome: 'success', duration_ms: performance.now() - lockStarted },
          'Acquired the owned-card import lock.',
        );

        progress.stage = 'ownership_resolution';
        const sourceIds = entries.map(input => input.id);

        const lockedCards = await tx
          .select()
          .from(card)
          .where(
            and(
              eq(card.userId, this.userId),
              or(anyOf(card.id, sourceIds, 'uuid'), anyOf(card.importSourceId, sourceIds, 'uuid')),
            ),
          )
          .orderBy(card.id)
          .for('update');

        const ownedById = new Map(lockedCards.map(row => [row.id, row]));

        const ownedBySource = new Map(
          compactMap(lockedCards, row => {
            return row.importSourceId != null ? ([row.importSourceId, row] as const) : undefined;
          }),
        );

        const conflicts = compactMap(inputs, input => {
          if (!('printing' in input)) {
            return undefined;
          }

          const existing = ownedById.get(input.id) ?? ownedBySource.get(input.id);
          const printing = input.printing;

          const agrees =
            existing == null ||
            (sameCardIdentity(existing, printing) &&
              (existing.pricingCardId == null ||
                (existing.pricingCardId === printing.pricingCardId &&
                  existing.pricingSource === printing.pricingSource)));

          return !agrees ? ['cards', input.sourceIndex, 'priced_card_id'] : undefined;
        });

        if (conflicts.length > 0) {
          throw new InvalidCatalogPrinting(conflicts, 'conflict');
        }

        for (let offset = 0; offset < entries.length; offset += batchSize) {
          const batchStarted = performance.now();
          const chunk = entries.slice(offset, offset + batchSize);
          const chunkIds = new Set(chunk.map(input => input.id));
          const batchIndex = Math.floor(offset / batchSize) + 1;
          progress.stage = 'ownership_resolution';

          const owned = lockedCards.filter(
            row => chunkIds.has(row.id) || (row.importSourceId != null && chunkIds.has(row.importSourceId)),
          );

          const previousPurchases =
            owned.length > 0
              ? await tx
                  .select(getColumns(cardPurchaseBatch))
                  .from(cardPurchaseBatch)
                  .innerJoin(card, eq(card.id, cardPurchaseBatch.cardId))
                  .where(
                    and(
                      eq(card.userId, this.userId),
                      inArray(
                        card.id,
                        owned.map(row => row.id),
                      ),
                    ),
                  )
              : [];

          const purchasesByCard = Map.groupBy(previousPurchases, purchase => purchase.cardId);

          const taggedSources = compactMap(chunk, input => {
            return !('printing' in input) && input.tags !== undefined ? { id: input.id, tags: input.tags } : undefined;
          });

          const taggedIds = new Set(taggedSources.map(({ id }) => id));

          const resolvedTags = await this.tagRepository.resolveSelections(
            tx,
            taggedSources.flatMap(({ tags }) => tags),
          );

          const previousTags = await this.tagRepository.readForCards(
            tx,
            compactMap(owned, row => {
              return taggedIds.has(row.id) || (row.importSourceId != null && taggedIds.has(row.importSourceId))
                ? row.id
                : undefined;
            }),
          );

          const tagChanges: { cardId: string; before: CardTag[]; after: CardTag[] }[] = [];
          const candidates = chunk.filter(input => !ownedById.has(input.id) && !ownedBySource.has(input.id));
          progress.lastCompletedStage = 'ownership_resolved';
          logger.info(
            {
              event: 'cards.import.ownership_resolved',
              outcome: 'success',
              batch_index: batchIndex,
              batch_count: batchCount,
              owned_count: owned.length,
              new_count: candidates.length,
            },
            'Resolved card ownership for the import batch.',
          );

          progress.stage = 'batch_preparation';

          const created =
            candidates.length > 0
              ? await tx
                  .insert(card)
                  .values(
                    candidates.map(input => ({
                      ...cardFields(input),
                      id: crypto.randomUUID(),
                      userId: this.userId,
                      importSourceId: input.id,
                      createdAt: new Date(input.created_at),
                      updatedAt: new Date(input.updated_at),
                    })),
                  )
                  .returning()
              : [];

          const createdBySource = new Map(
            compactMap(created, row => (row.importSourceId != null ? ([row.importSourceId, row] as const) : undefined)),
          );

          const purchases: (typeof cardPurchaseBatch.$inferInsert)[] = [];
          const quantities: (typeof cardConditionQuantity.$inferInsert)[] = [];
          const reconciliations: { cardId: string; total: number }[] = [];
          const changedCollections = new Set<string | null>();
          let batchUpdatedCount = 0;
          let batchSkippedCount = 0;

          for (const input of chunk) {
            const existing = ownedById.get(input.id) ?? ownedBySource.get(input.id);
            const target = existing ?? createdBySource.get(input.id);
            assert(target, 'Imported card must have an owned target');

            if (processedOwnedIds.has(target.id)) {
              batchSkippedCount += 1;
              continue;
            }

            const previous = purchasesByCard.get(target.id) ?? [];
            const selection = !('printing' in input) ? input.tags : undefined;
            const beforeTags = previousTags.get(target.id) ?? [];
            const afterTags = selection === undefined ? beforeTags : selectCardTags(resolvedTags, selection, 'restore');

            const tagsMatch =
              beforeTags.length === afterTags.length &&
              beforeTags.every((tag, index) => tag.id === afterTags[index]?.id);

            const detailsMatch = existing != null && importMatches(existing, previous, input);

            if (tagsMatch && detailsMatch) {
              batchSkippedCount += 1;
              continue;
            }

            processedOwnedIds.add(target.id);

            if (!tagsMatch) {
              tagChanges.push({ cardId: target.id, before: beforeTags, after: afterTags });
            }

            if (detailsMatch) {
              changedCollections.add(existing.collectionId);
              batchUpdatedCount += 1;
              continue;
            }

            const previousIds = new Set(previous.map(purchase => purchase.id));

            if (existing != null) {
              const importedFields = cardFields(input);

              const fields =
                'printing' in input
                  ? { notes: input.notes ?? null }
                  : {
                      ...importedFields,
                      ...pricingLinkFields(existing, importedFields),
                      createdAt: new Date(input.created_at),
                    };

              await tx
                .update(card)
                .set({
                  ...fields,
                  updatedAt: new Date(input.updated_at),
                })
                .where(and(eq(card.id, target.id), eq(card.userId, this.userId)));

              const retainedIds = compactMap(input.purchases, purchase => {
                return previousIds.has(purchase.id) ? purchase.id : undefined;
              });

              await clearReplacedPurchases(tx, target.id, retainedIds);
              reconciliations.push({
                cardId: target.id,
                total: input.purchases.reduce((sum, p) => sum + p.quantity, 0),
              });
              changedCollections.add(existing.collectionId);
              batchUpdatedCount += 1;
            }

            purchases.push(
              ...input.purchases.map(purchase => ({
                ...purchaseBatchFields(target.id, purchase),
                id: previousIds.has(purchase.id) ? purchase.id : crypto.randomUUID(),
                automaticPriceDate: purchase.automatic_price_date,
              })),
            );
            quantities.push(...conditionQuantityRows(target.id, input.purchases));
          }

          await this.tagRepository.writeChanges(tx, tagChanges);
          adjustments += await reconcilePlacements(tx, this.identity, reconciliations);
          await bumpCollections(tx, this.identity, [...changedCollections]);

          for (let index = 0; index < purchases.length; index += purchaseBatchSize) {
            await upsertPurchases(tx, purchases.slice(index, index + purchaseBatchSize));
          }

          if (quantities.length > 0) {
            await tx.insert(cardConditionQuantity).values(quantities);
          }

          if (transaction == null) {
            const placements = await this.slotRepository.fillWishlistSlots(
              tx,
              compactMap(candidates, input => {
                const entry = createdBySource.get(input.id);

                return entry != null
                  ? {
                      card: entry,
                      quantity: input.purchases.reduce((sum, purchase) => sum + purchase.quantity, 0),
                    }
                  : undefined;
              }),
            );

            const destinations = [...placements].filter(([, home]) => home != null);

            if (destinations.length > 0) {
              await tx
                .update(card)
                .set({
                  updatedAt: card.updatedAt,
                  collectionId: caseOn<string>(
                    card.id,
                    destinations.map(([id, home]) => ({
                      when: cast<string>(id, 'uuid'),
                      result: cast<string>(home, 'uuid'),
                    })),
                    card.collectionId,
                  ),
                })
                .where(
                  and(
                    eq(card.userId, this.userId),
                    inArray(
                      card.id,
                      destinations.map(([id]) => id),
                    ),
                  ),
                );
            }
          }

          importedCount += created.length;
          updatedCount += batchUpdatedCount;
          skippedCount += batchSkippedCount;
          progress.lastCompletedStage = 'batch_prepared';
          logger.info(
            {
              event: 'cards.import.batch_prepared',
              outcome: 'success',
              batch_index: batchIndex,
              batch_count: batchCount,
              result_count: created.length,
              updated_count: batchUpdatedCount,
              skipped_count: batchSkippedCount,
              purchase_count: purchases.length,
              duration_ms: performance.now() - batchStarted,
              transaction_status: 'pending',
            },
            'Prepared import batch writes; the transaction has not committed yet.',
          );
        }

        progress.stage = 'commit';

        return {
          imported_count: importedCount,
          updated_count: updatedCount,
          skipped_count: skippedCount,
          allocation_adjustments: adjustments > 0 ? adjustments : undefined,
        };
      });

      if (transaction != null) {
        return response;
      }

      progress.stage = 'completed';
      progress.lastCompletedStage = 'completed';
      progress.transactionStatus = 'committed';
      logger.info(
        {
          event: 'cards.import',
          outcome: 'success',
          result_count: response.imported_count,
          updated_count: response.updated_count,
          skipped_count: response.skipped_count,
          duration_ms: performance.now() - started,
          transaction_status: 'committed',
        },
        'Committed the owned-card import.',
      );

      return response;
    } catch (error) {
      progress.transactionStatus = 'rolled_back';
      throw error;
    }
  }

  /**
   * Replaces a card and its purchases when owned by the current session user.
   *
   * @param cardId Card identifier.
   * @param values Replacement card fields and purchases.
   * @returns The updated card with its purchases, or undefined when absent.
   */
  update(cardId: string, values: UpdateCard): Promise<CardWithPurchases | undefined> {
    return this.db.transaction(async tx => {
      await lockCollections(tx, this.identity);

      const [ownedCard] = await tx
        .select()
        .from(card)
        .where(and(eq(card.id, cardId), eq(card.userId, this.userId)))
        .for('update');

      if (ownedCard == null) {
        return undefined;
      }

      const previousTags = (await this.tagRepository.readForCards(tx, [cardId])).get(cardId) ?? [];

      const tags = values.tags === undefined ? previousTags : await this.tagRepository.resolveForEdit(tx, values.tags);

      const collectionId =
        values.collection_id === undefined
          ? ownedCard.collectionId
          : await collectionMembership(tx, this.identity, values.collection_id);

      const referencedCollections = await this.slotRepository.collectionsReferencingCards(tx, [cardId]);

      if (collectionId !== ownedCard.collectionId) {
        await clearPlacements(tx, this.identity, [cardId]);
      }

      const previousBatches = await tx.select().from(cardPurchaseBatch).where(eq(cardPurchaseBatch.cardId, cardId));
      const previousById = new Map(previousBatches.map(batch => [batch.id, batch]));

      if (values.purchases.some(batch => batch.id != null && !previousById.has(batch.id))) {
        throw new CardNotFound();
      }

      const [updatedCard] = await tx
        .update(card)
        .set({
          notes: values.notes ?? null,
          collectionId,
          updatedAt: new Date(),
        })
        .where(and(eq(card.id, cardId), eq(card.userId, this.userId)))
        .returning();

      if (updatedCard == null) {
        return undefined;
      }

      const retainedIds = compactMap(values.purchases, batch => batch.id);
      await clearReplacedPurchases(tx, cardId, retainedIds);
      await tx.insert(cardConditionQuantity).values(conditionQuantityRows(cardId, values.purchases));

      const purchases = values.purchases.map(batch => {
        const previous = batch.id != null ? previousById.get(batch.id) : undefined;

        const unchangedPrice =
          previous?.purchasePrice === (batch.purchase_price != null ? decimalScale(batch.purchase_price) : null) &&
          previous?.currency === batch.currency;

        const fields = purchaseBatchFields(cardId, batch);

        if (previous == null) {
          return fields;
        }

        return { ...fields, automaticPriceDate: unchangedPrice ? previous.automaticPriceDate : null };
      });

      const purchaseBatches = await upsertPurchases(tx, purchases).returning();
      const quantity = values.purchases.reduce((total, purchase) => total + purchase.quantity, 0);

      const allocationAdjustments = await reconcilePlacements(tx, this.identity, [
        {
          cardId,
          total: quantity,
        },
      ]);

      if (collectionId !== ownedCard.collectionId) {
        await this.slotRepository.placeCardInBinder({
          tx,
          collectionId,
          cardId,
          quantity,
          maximumPages: this.config.COLLECTION_MAX_PAGES,
        });
      }

      await bumpCollections(tx, this.identity, [
        ownedCard.collectionId,
        collectionId,
        ...referencedCollections.map(reference => reference.id),
      ]);

      if (values.tags !== undefined) {
        await this.tagRepository.writeChanges(tx, [{ cardId, before: previousTags, after: tags }]);
      }

      return {
        ...updatedCard,
        tags,
        purchaseBatches,
        allocationAdjustments: allocationAdjustments > 0 ? allocationAdjustments : undefined,
      };
    });
  }

  replaceTags(cardId: string, selections: readonly CardTagSelection[]): Promise<CardWithPurchases | undefined> {
    return this.db.transaction(async tx => {
      await lockCollections(tx, this.identity);
      const owner = and(eq(card.id, cardId), eq(card.userId, this.userId));
      const [owned] = await tx.select({ collectionId: card.collectionId }).from(card).where(owner).for('update');

      if (owned == null) {
        return undefined;
      }

      const before = (await this.tagRepository.readForCards(tx, [cardId])).get(cardId) ?? [];
      const tags = await this.tagRepository.resolveForEdit(tx, selections);

      if (before.length !== tags.length || before.some((tag, index) => tag.id !== tags[index]?.id)) {
        await this.tagRepository.writeChanges(tx, [{ cardId, before, after: tags }]);
        await tx.update(card).set({ updatedAt: new Date() }).where(owner);
        await bumpCollections(tx, this.identity, [owned.collectionId]);
      }

      const [updated] = await this.readCards(tx, [cardId]);

      return updated != null ? { ...updated, tags } : undefined;
    });
  }

  /** Fills missing costs with this request's daily average in one conditional write. */
  async backfillPurchasePrices(cards: CardWithPurchases[], prices: readonly OwnedCardPriceResponse[]): Promise<void> {
    const priceById = new Map(prices.map(price => [price.card_id, price]));

    const candidates = cards.flatMap(owned => {
      const price = priceById.get(owned.id)?.priced_card;

      if (price == null) {
        return [];
      }

      return compactMap(owned.purchaseBatches, batch => {
        const value = batch.purchasePrice == null ? conditionValue(price.condition_values, batch.condition) : undefined;
        const amount = value != null ? marketPurchaseAmount(value.amount) : null;

        return amount != null && value != null
          ? {
              card_id: owned.id,
              game: owned.game,
              name: owned.name,
              card_number: owned.cardNumber,
              batch_id: batch.id,
              condition: batch.condition,
              amount,
              currency: value.currency,
              priced_on: price.priced_on.slice(0, 10),
            }
          : undefined;
      });
    });

    if (candidates.length === 0) {
      return;
    }

    const inputAlias = 'input';

    const input = this.db.$with('purchase_price_input').as(
      this.db
        .select({
          cardId: cast<string>(qualifiedColumn<string>(inputAlias, 'card_id'), 'uuid').as('card_id'),
          game: qualifiedColumn<string>(inputAlias, 'game').as('game'),
          name: qualifiedColumn<string>(inputAlias, 'name').as('name'),
          cardNumber: qualifiedColumn<string>(inputAlias, 'card_number').as('card_number'),
          batchId: cast<string>(qualifiedColumn<string>(inputAlias, 'batch_id'), 'uuid').as('batch_id'),
          condition: qualifiedColumn<string>(inputAlias, 'condition').as('condition'),
          amount: qualifiedColumn<string>(inputAlias, 'amount').as('amount'),
          currency: qualifiedColumn<string>(inputAlias, 'currency').as('currency'),
          pricedOn: qualifiedColumn<string>(inputAlias, 'priced_on').as('priced_on'),
        })
        .from(
          jsonbToTextRecordset(candidates, inputAlias, [
            'card_id',
            'game',
            'name',
            'card_number',
            'batch_id',
            'condition',
            'amount',
            'currency',
            'priced_on',
          ]),
        ),
    );

    const eligible = this.db.$with('eligible_purchase_prices').as(
      this.db
        .select({
          cardId: input.cardId,
          batchId: input.batchId,
          condition: input.condition,
          amount: input.amount,
          currency: input.currency,
          pricedOn: input.pricedOn,
        })
        .from(input)
        .innerJoin(
          card,
          and(
            eq(card.id, input.cardId),
            eq(cast<string>(card.game, 'text'), input.game),
            eq(card.name, input.name),
            eq(card.cardNumber, input.cardNumber),
          ),
        )
        .where(eq(card.userId, this.userId))
        .orderBy(card.id)
        .for('update', { of: card }),
    );

    const result = await this.db
      .with(input, eligible)
      .update(cardPurchaseBatch)
      .set({
        purchasePrice: cast<string>(eligible.amount, 'numeric'),
        currency: expression<string>(eligible.currency),
        automaticPriceDate: cast<string>(eligible.pricedOn, 'date'),
        updatedAt: now(),
      })
      .from(eligible)
      .where(
        and(
          eq(cardPurchaseBatch.cardId, eligible.cardId),
          eq(cardPurchaseBatch.id, eligible.batchId),
          eq(cast<string>(cardPurchaseBatch.condition, 'text'), eligible.condition),
          isNull(cardPurchaseBatch.purchasePrice),
        ),
      )
      .returning({
        id: cardPurchaseBatch.id,
        purchasePrice: cardPurchaseBatch.purchasePrice,
        currency: cardPurchaseBatch.currency,
        automaticPriceDate: cardPurchaseBatch.automaticPriceDate,
      });

    const updated = new Map(result.map(row => [row.id, row]));

    for (const owned of cards) {
      for (const batch of owned.purchaseBatches) {
        const row = updated.get(batch.id);

        if (row != null) {
          batch.purchasePrice = row.purchasePrice;
          batch.currency = row.currency;
          batch.automaticPriceDate = row.automaticPriceDate;
        }
      }
    }
  }

  async delete(cardIds: string[]): Promise<DeleteCardsResponse> {
    const ids = new Set(cardIds).values().toArray();

    if (ids.length === 0) {
      return { deleted_ids: [], not_found_ids: [] };
    }

    const deleted = await this.db.transaction(async tx => {
      await lockCollections(tx, this.identity);

      const owned = await tx
        .select()
        .from(card)
        .where(and(inArray(card.id, ids), eq(card.userId, this.userId)));

      const ownedIds = owned.map(entry => entry.id);
      const references = await this.slotRepository.collectionsReferencingCards(tx, ownedIds);
      await clearPlacements(tx, this.identity, ownedIds);
      await bumpCollections(tx, this.identity, [
        ...owned.map(c => c.collectionId),
        ...references.map(entry => entry.id),
      ]);

      return tx
        .delete(card)
        .where(and(inArray(card.id, ids), eq(card.userId, this.userId)))
        .returning({ id: card.id });
    });

    const deletedIds = new Set(deleted.map(row => row.id));

    return ids.reduce<DeleteCardsResponse>(
      (acc, id) => {
        if (deletedIds.has(id)) {
          acc.deleted_ids.push(id);
        } else {
          acc.not_found_ids.push(id);
        }

        return acc;
      },
      { deleted_ids: [], not_found_ids: [] },
    );
  }
}

/** Both callers hold an owned-card row lock before replacing its purchases. */
async function clearReplacedPurchases(tx: Transaction, cardId: string, retainedIds: string[]): Promise<void> {
  await tx.delete(cardConditionQuantity).where(eq(cardConditionQuantity.cardId, cardId));
  await tx
    .delete(cardPurchaseBatch)
    .where(
      and(
        eq(cardPurchaseBatch.cardId, cardId),
        retainedIds.length > 0 ? notInArray(cardPurchaseBatch.id, retainedIds) : undefined,
      ),
    );
}

function upsertPurchases(tx: Transaction, purchases: PurchaseWrite[]) {
  return tx
    .insert(cardPurchaseBatch)
    .values(purchases)
    .onConflictDoUpdate({
      target: cardPurchaseBatch.id,
      set: {
        condition: excluded(cardPurchaseBatch.condition),
        quantity: excluded(cardPurchaseBatch.quantity),
        purchasePrice: excluded(cardPurchaseBatch.purchasePrice),
        currency: excluded(cardPurchaseBatch.currency),
        automaticPriceDate: excluded(cardPurchaseBatch.automaticPriceDate),
        updatedAt: new Date(),
      },
    });
}

function conditionQuantityRows(cardId: string, purchases: UpdateCard['purchases']) {
  return purchaseQuantities(purchases).map(quantity => ({ cardId, ...quantity }));
}
