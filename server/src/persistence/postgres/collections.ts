import crypto from 'node:crypto';

import { compactMap } from '@kamaalio/kamaal/arrays';
import { caseOn, cast, excluded } from 'drizzle-extensions/postgres';
import { and, desc, eq, inArray, isNull, ne, or, sum, count } from 'drizzle-orm';
import type { z } from 'zod';

import { PostgresCardTagRepository, matchesBackupTags } from './card-tags.ts';
import type { PostgresCardRepository } from './cards.ts';
import { COLLECTION_BATCH_SIZE } from './collection-batches.ts';
import { PostgresCollectionBackupRepository } from './collection-export.ts';
import { serializeCollectionLayout, serializeCollectionSlot } from './collection-layout.ts';
import { runCollectionOperation } from './collection-operation.ts';
import { PostgresCollectionSlotRepository } from './collection-slots.ts';
import {
  bumpCollections,
  clearPlacements,
  ensureUnfiled,
  lockCollections,
  membershipFilter,
  type Transaction,
} from './collection-transactions.ts';
import { importMatches } from '../../cards/policies.ts';
import type { BackupWriter } from '../../collections/backup-stream.ts';
import { SINGLE_DISPLAY_PAGE_COUNT } from '../../collections/constants.ts';
import { BinderPageNotFound, CollectionNotFound, LayoutConflict } from '../../collections/exceptions.ts';
import { COLLECTION_KIND_RULES, collectionSlotColumnLimit, isOwnedSlotQuantityValid } from '../../collections/kinds.ts';
import type { CollectionRepository } from '../../collections/repository.ts';
import type {
  CreateCollectionSchema,
  SaveLayout,
  SaveSlot,
  UpdateCollectionSchema,
} from '../../collections/schemas/payloads.ts';
import type { Collection, CollectionBackup } from '../../collections/schemas/responses.ts';
import type { CollectionPolicy } from '../../collections/types.ts';
import type { Database } from '../../db/index.ts';
import { binderPage, collectionSlot, cardCollection, card, cardPurchaseBatch } from '../../db/schema/cards.ts';
import { wishlist } from '../../db/schema/wishlist.ts';
import type { AuthenticatedIdentity, RepositoryDiagnostics } from '../contracts.ts';

interface CollectionRepositoryOptions {
  db: Database;
  identity: AuthenticatedIdentity;
  diagnostics: RepositoryDiagnostics;
  policy: CollectionPolicy;
  cardRepository: PostgresCardRepository;
}

export class PostgresCollectionRepository implements CollectionRepository {
  private readonly db: Database;
  private readonly identity: AuthenticatedIdentity;
  private readonly diagnostics: RepositoryDiagnostics;
  private readonly policy: CollectionPolicy;
  private readonly cardRepository: PostgresCardRepository;
  private readonly tagRepository: PostgresCardTagRepository;
  private readonly slotRepository: PostgresCollectionSlotRepository;
  private readonly backupRepository: PostgresCollectionBackupRepository;

  constructor({ db, identity, diagnostics, policy, cardRepository }: CollectionRepositoryOptions) {
    this.db = db;
    this.identity = identity;
    this.diagnostics = diagnostics;
    this.policy = policy;
    this.cardRepository = cardRepository;
    this.tagRepository = new PostgresCardTagRepository(db, identity);
    this.slotRepository = new PostgresCollectionSlotRepository(identity);
    this.backupRepository = new PostgresCollectionBackupRepository(identity, this.tagRepository);
  }

  private async transaction<T>(action: (tx: Transaction) => Promise<T>, admitted: boolean) {
    if (admitted) {
      return runCollectionOperation({ db: this.db, identity: this.identity, policy: this.policy, action });
    }

    return this.db.transaction(async tx => {
      await lockCollections(tx, this.identity);
      await ensureUnfiled(tx, this.identity);

      return action(tx);
    });
  }

  private async owned(tx: Transaction, id: string) {
    const [owned] = await tx
      .select()
      .from(cardCollection)
      .where(and(eq(cardCollection.id, id), eq(cardCollection.userId, this.identity.requireUserId())));

    if (owned == null) {
      throw new CollectionNotFound();
    }

    return owned;
  }

  private async read(tx: Transaction, id: string, includeSlots?: boolean): Promise<Collection> {
    const collection = await tx.query.cardCollection.findFirst({
      where: { id, userId: this.identity.requireUserId() },
      columns: { id: true, name: true, kind: true, isUnfiled: true, columns: true, rows: true, revision: true },
      with: { pages: { columns: { id: true }, orderBy: { position: 'asc' } } },
    });

    if (collection == null) {
      throw new CollectionNotFound();
    }

    const { pages } = collection;

    const slots =
      includeSlots === false || pages.length === 0
        ? []
        : await tx
            .select()
            .from(collectionSlot)
            .where(
              inArray(
                collectionSlot.pageId,
                pages.map(page => page.id),
              ),
            )
            .orderBy(collectionSlot.row, collectionSlot.column);

    return serializeCollectionLayout(
      collection,
      pages,
      Map.groupBy(slots, slot => slot.pageId),
    );
  }

  private readTransaction<T>(action: (tx: Transaction) => Promise<T>) {
    return this.db.transaction(action, { isolationLevel: 'repeatable read', accessMode: 'read only' });
  }

  list() {
    return this.db.transaction(async tx => {
      await ensureUnfiled(tx, this.identity);

      return tx
        .select({
          id: cardCollection.id,
          name: cardCollection.name,
          is_unfiled: cardCollection.isUnfiled,
          kind: cardCollection.kind,
          revision: cardCollection.revision,
        })
        .from(cardCollection)
        .where(eq(cardCollection.userId, this.identity.requireUserId()))
        .orderBy(desc(cardCollection.isUnfiled), cardCollection.name, cardCollection.id);
    });
  }

  get(id: string, includeSlots: boolean) {
    return this.readTransaction(async tx => {
      const collection = await this.read(tx, id, includeSlots);

      const rules = COLLECTION_KIND_RULES[collection.kind];
      const first = collection.pages[0];

      const initialPage =
        !includeSlots && rules.hasFixedSlots && rules.fixedPageCount === SINGLE_DISPLAY_PAGE_COUNT && first != null
          ? await this.readPage(tx, first.id)
          : undefined;

      return { collection, initialPage };
    });
  }

  create({ name, kind, layout }: z.infer<typeof CreateCollectionSchema>) {
    return this.transaction(async tx => {
      const [created] = await tx
        .insert(cardCollection)
        .values({ name, kind, userId: this.identity.requireUserId() })
        .returning();

      if (created == null) {
        throw new CollectionNotFound();
      }

      if (layout != null) {
        await this.writeLayout(tx, created, { ...layout, revision: created.revision });
      }

      return this.read(tx, created.id);
    }, false);
  }

  update(id: string, values: z.infer<typeof UpdateCollectionSchema>) {
    return this.transaction(async tx => {
      const owned = await this.owned(tx, id);

      if (owned.revision !== values.revision) {
        throw new LayoutConflict('This collection changed. Refresh it and try again.');
      }

      if (owned.isUnfiled) {
        throw new LayoutConflict('Unfiled cannot be renamed.');
      }

      await tx
        .update(cardCollection)
        .set({ name: values.name, revision: owned.revision + 1 })
        .where(eq(cardCollection.id, owned.id));

      return this.read(tx, id);
    }, false);
  }

  private async writeLayout(tx: Transaction, owned: typeof cardCollection.$inferSelect, values: SaveLayout) {
    const id = owned.id;

    if (owned.revision !== values.revision) {
      throw new LayoutConflict('This collection changed. Refresh it and try again.');
    }

    const owner = this.identity.requireUserId();
    const { ownsCards, fixedPageCount, usesHalfColumns } = COLLECTION_KIND_RULES[owned.kind];
    const maxColumn = collectionSlotColumnLimit(owned.kind, values.columns);

    if (fixedPageCount != null && values.pages.length !== fixedPageCount) {
      throw new LayoutConflict('The layout has the wrong number of pages.');
    }

    const layoutSlots = values.pages.flatMap(page => page.slots);
    const ids = [...new Set(compactMap(layoutSlots, slot => slot.card_id))];
    const keys = [...new Set(compactMap(layoutSlots, slot => slot.wishlist_printing_key))];

    const cards =
      ids.length === 0
        ? []
        : await tx
            .select({ id: card.id, quantity: sum(cardPurchaseBatch.quantity) })
            .from(card)
            .leftJoin(cardPurchaseBatch, eq(cardPurchaseBatch.cardId, card.id))
            .where(
              and(
                eq(card.userId, owner),
                inArray(card.id, ids),
                ownsCards ? membershipFilter(owned.isUnfiled ? null : id) : undefined,
              ),
            )
            .groupBy(card.id);

    const wishlisted =
      keys.length === 0
        ? []
        : await tx
            .select({ key: wishlist.printingKey })
            .from(wishlist)
            .where(and(eq(wishlist.userId, owner), inArray(wishlist.printingKey, keys)));

    if (cards.length !== ids.length || wishlisted.length !== keys.length) {
      throw new CollectionNotFound();
    }

    const totals = new Map(cards.map(entry => [entry.id, Number(entry.quantity ?? 0)]));
    const allocations = new Map<string, number>();
    const slotIds = new Set<string>();

    for (const page of values.pages) {
      const positions = new Map<number, Set<number>>();

      for (const slot of page.slots) {
        const columns = positions.get(slot.row) ?? new Set<number>();

        if (
          slot.column > maxColumn ||
          columns.has(slot.column) ||
          (usesHalfColumns && (columns.has(slot.column - 1) || columns.has(slot.column + 1)))
        ) {
          throw new LayoutConflict('Collection slots overlap or are outside the layout.');
        }

        columns.add(slot.column);
        positions.set(slot.row, columns);

        if (slot.id != null) {
          if (slotIds.has(slot.id)) {
            throw new LayoutConflict('Duplicate slot.');
          }

          slotIds.add(slot.id);
        }

        if (slot.card_id == null) {
          continue;
        }

        if (!isOwnedSlotQuantityValid(owned.kind, slot.quantity)) {
          throw new LayoutConflict('Invalid slot quantity.');
        }

        const used = (allocations.get(slot.card_id) ?? 0) + slot.quantity;

        if (used > (totals.get(slot.card_id) ?? 0)) {
          throw new LayoutConflict('Not enough unplaced copies are available.');
        }

        allocations.set(slot.card_id, used);
      }
    }

    const priorPages = await tx.select().from(binderPage).where(eq(binderPage.collectionId, id));
    const priorById = new Map(priorPages.map(page => [page.id, page]));
    const retainedPageIds = new Set(values.pages.map(page => page.id));
    const removed = priorPages.filter(page => !retainedPageIds.has(page.id)).map(page => page.id);

    const priorSlots =
      priorPages.length === 0
        ? []
        : await tx
            .select()
            .from(collectionSlot)
            .where(
              inArray(
                collectionSlot.pageId,
                priorPages.map(page => page.id),
              ),
            );

    const priorSlotsById = new Map(priorSlots.map(slot => [slot.id, slot]));
    const priorSlotsByPosition = new Map(priorSlots.map(slot => [`${slot.pageId}:${slot.row}:${slot.column}`, slot]));

    if (removed.length > 0) {
      await tx.delete(binderPage).where(inArray(binderPage.id, removed));
    }

    const changedPages = compactMap(values.pages, (page, position) => {
      return priorById.get(page.id)?.position === position ? undefined : { id: page.id, collectionId: id, position };
    });

    const offset = Math.max(priorPages.length, values.pages.length) + 1;

    const moved = compactMap(changedPages, page => {
      const prior = priorById.get(page.id);

      return prior != null ? { id: prior.id, position: prior.position + offset } : undefined;
    });

    if (moved.length > 0) {
      await tx
        .update(binderPage)
        .set({
          position: caseOn<number>(
            binderPage.id,
            moved.map(page => ({
              when: cast<string>(page.id, 'uuid'),
              result: cast<number>(page.position, 'integer'),
            })),
            binderPage.position,
          ),
        })
        .where(
          inArray(
            binderPage.id,
            moved.map(page => page.id),
          ),
        );
    }

    for (let start = 0; start < changedPages.length; start += COLLECTION_BATCH_SIZE) {
      const batch = changedPages.slice(start, start + COLLECTION_BATCH_SIZE);

      const pagesWritten = await tx
        .insert(binderPage)
        .values(batch)
        .onConflictDoUpdate({
          target: binderPage.id,
          set: { position: excluded(binderPage.position) },
          setWhere: eq(binderPage.collectionId, id),
        })
        .returning({ id: binderPage.id });

      if (pagesWritten.length !== batch.length) {
        throw new CollectionNotFound();
      }
    }

    const unchanged = new Set<string>();
    const inserted: (typeof collectionSlot.$inferInsert)[] = [];
    const plannedAt = new Date().toISOString();

    for (const page of values.pages) {
      for (const slot of page.slots) {
        const prior =
          slot.id == null
            ? priorSlotsByPosition.get(`${page.id}:${slot.row}:${slot.column}`)
            : priorSlotsById.get(slot.id);

        const cardId = slot.card_id ?? null;
        const label = slot.label ?? null;
        const key = slot.wishlist_printing_key ?? null;

        if (
          prior != null &&
          prior.pageId === page.id &&
          prior.row === slot.row &&
          prior.column === slot.column &&
          prior.cardId === cardId &&
          prior.label === label &&
          prior.wishlistPrintingKey === key &&
          prior.quantity === slot.quantity
        ) {
          unchanged.add(prior.id);
          continue;
        }

        inserted.push({
          id: slot.id ?? prior?.id,
          pageId: page.id,
          row: slot.row,
          column: slot.column,
          cardId,
          quantity: slot.quantity,
          label,
          wishlistUserId: key != null ? owner : null,
          wishlistPrintingKey: key,
          plannedAt: key != null ? reservedAt(prior, key, plannedAt) : null,
        });
      }
    }

    const deletedSlots = priorSlots.filter(slot => !unchanged.has(slot.id) && retainedPageIds.has(slot.pageId));

    for (let start = 0; start < deletedSlots.length; start += COLLECTION_BATCH_SIZE) {
      await tx.delete(collectionSlot).where(
        inArray(
          collectionSlot.id,
          deletedSlots.slice(start, start + COLLECTION_BATCH_SIZE).map(slot => slot.id),
        ),
      );
    }

    for (let start = 0; start < inserted.length; start += COLLECTION_BATCH_SIZE) {
      const batch = inserted.slice(start, start + COLLECTION_BATCH_SIZE);

      const written = await tx
        .insert(collectionSlot)
        .values(batch)
        .onConflictDoNothing()
        .returning({ id: collectionSlot.id });

      if (written.length !== batch.length) {
        throw new CollectionNotFound();
      }
    }

    await tx
      .update(cardCollection)
      .set({ columns: values.columns, rows: values.rows, revision: owned.revision + 1 })
      .where(eq(cardCollection.id, id));
  }

  save(id: string, values: SaveLayout) {
    return this.transaction(async tx => {
      const destination = await this.owned(tx, id);

      if (destination.revision !== values.revision) {
        throw new LayoutConflict('This collection changed. Refresh it and try again.');
      }

      if (values.move_from_unfiled_card_id != null) {
        if (destination.isUnfiled || !COLLECTION_KIND_RULES[destination.kind].ownsCards) {
          throw new LayoutConflict('Choose a named collection for this card.');
        }

        const cardId = values.move_from_unfiled_card_id;
        const userId = this.identity.requireUserId();

        const [moved] = await tx
          .update(card)
          .set({ collectionId: id })
          .where(and(eq(card.id, cardId), eq(card.userId, userId), isNull(card.collectionId)))
          .returning({ id: card.id });

        if (moved == null) {
          const [ownedCard] = await tx
            .select({ id: card.id })
            .from(card)
            .where(and(eq(card.id, cardId), eq(card.userId, userId)));

          if (ownedCard == null) {
            throw new CollectionNotFound();
          }

          throw new LayoutConflict('This card is no longer unfiled.');
        }

        await clearPlacements(tx, this.identity, [cardId]);
        await bumpCollections(tx, this.identity, [null]);
      }

      await this.writeLayout(tx, destination, values);

      return this.read(tx, id);
    }, true);
  }

  saveSlot({ id, pageId, values }: { id: string; pageId: string; values: SaveSlot }) {
    return this.transaction(async tx => {
      const owned = await this.owned(tx, id);

      if (owned.revision !== values.revision) {
        throw new LayoutConflict('This collection changed. Refresh it and try again.');
      }

      const [page] = await tx
        .select({ id: binderPage.id })
        .from(binderPage)
        .where(and(eq(binderPage.id, pageId), eq(binderPage.collectionId, id)));

      if (page == null) {
        throw new BinderPageNotFound();
      }

      const owner = this.identity.requireUserId();
      const { slot } = values;
      const { ownsCards, hasFixedSlots } = COLLECTION_KIND_RULES[owned.kind];
      const maxColumn = collectionSlotColumnLimit(owned.kind, owned.columns);

      if (slot.row > owned.rows || slot.column > maxColumn) {
        throw new LayoutConflict('Position is outside the layout.');
      }

      const position = and(
        eq(collectionSlot.pageId, pageId),
        eq(collectionSlot.row, slot.row),
        eq(collectionSlot.column, slot.column),
      );

      const [prior] = await tx.select().from(collectionSlot).where(position);

      if (hasFixedSlots && prior == null) {
        throw new LayoutConflict('Add the position in Edit Layout first.');
      }

      if (slot.id != null && slot.id !== prior?.id) {
        throw new CollectionNotFound();
      }

      const cardId = slot.card_id ?? null;

      if (cardId != null) {
        const [entry] = await tx
          .select({ id: card.id })
          .from(card)
          .where(
            and(
              eq(card.id, cardId),
              eq(card.userId, owner),
              ownsCards ? membershipFilter(owned.isUnfiled ? null : id) : undefined,
            ),
          );

        if (entry == null) {
          throw new CollectionNotFound();
        }

        if (!isOwnedSlotQuantityValid(owned.kind, slot.quantity)) {
          throw new LayoutConflict('Invalid slot quantity.');
        }

        if (ownsCards) {
          const [purchase] = await tx
            .select({ total: sum(cardPurchaseBatch.quantity) })
            .from(cardPurchaseBatch)
            .where(eq(cardPurchaseBatch.cardId, cardId));

          const [allocated] = await tx
            .select({ total: sum(collectionSlot.quantity) })
            .from(collectionSlot)
            .where(and(eq(collectionSlot.cardId, cardId), prior != null ? ne(collectionSlot.id, prior.id) : undefined));

          if (slot.quantity + Number(allocated?.total ?? 0) > Number(purchase?.total ?? 0)) {
            throw new LayoutConflict('Not enough unplaced copies are available.');
          }
        }
      }

      const key = slot.wishlist_printing_key ?? null;

      if (key != null) {
        const [printing] = await tx
          .select({ key: wishlist.printingKey })
          .from(wishlist)
          .where(and(eq(wishlist.userId, owner), eq(wishlist.printingKey, key)));

        if (printing == null) {
          throw new CollectionNotFound();
        }
      }

      const replacement = {
        cardId,
        quantity: slot.quantity,
        label: slot.label ?? null,
        wishlistPrintingKey: key,
        wishlistUserId: key != null ? owner : null,
        plannedAt: key != null ? reservedAt(prior, key, new Date().toISOString()) : null,
      };

      if (!hasFixedSlots && cardId == null && key == null && replacement.label == null) {
        if (prior != null) {
          await tx.delete(collectionSlot).where(position);
        }
      } else {
        await tx
          .insert(collectionSlot)
          .values({ ...replacement, pageId, row: slot.row, column: slot.column })
          .onConflictDoUpdate({
            target: [collectionSlot.pageId, collectionSlot.row, collectionSlot.column],
            set: replacement,
          });
      }

      await bumpCollections(tx, this.identity, [id]);

      return this.read(tx, id, false);
    }, false);
  }

  delete(id: string) {
    return this.transaction(async tx => {
      const owned = await this.owned(tx, id);

      if (owned.isUnfiled) {
        throw new LayoutConflict('Unfiled cannot be deleted.');
      }

      await tx
        .update(card)
        .set({ collectionId: null })
        .where(and(eq(card.userId, this.identity.requireUserId()), eq(card.collectionId, id)));
      await tx.delete(cardCollection).where(eq(cardCollection.id, id));
      await bumpCollections(tx, this.identity, [null]);
    }, false);
  }

  page(id: string, pageId: string) {
    return this.readTransaction(async tx => {
      const [page] = await tx
        .select({ id: binderPage.id })
        .from(binderPage)
        .innerJoin(cardCollection, eq(binderPage.collectionId, cardCollection.id))
        .where(
          and(
            eq(binderPage.id, pageId),
            eq(cardCollection.id, id),
            eq(cardCollection.userId, this.identity.requireUserId()),
          ),
        );

      if (page == null) {
        const collection = await tx.query.cardCollection.findFirst({
          where: { id, userId: this.identity.requireUserId() },
          columns: { id: true },
        });

        if (collection == null) {
          throw new CollectionNotFound();
        }

        throw new BinderPageNotFound();
      }

      return this.readPage(tx, page.id);
    });
  }

  private async readPage(tx: Transaction, pageId: string) {
    const slots = await tx
      .select()
      .from(collectionSlot)
      .where(eq(collectionSlot.pageId, pageId))
      .orderBy(collectionSlot.row, collectionSlot.column);

    const cardIds = [...new Set(compactMap(slots, slot => slot.cardId))];
    const keys = [...new Set(compactMap(slots, slot => slot.wishlistPrintingKey))];

    const userId = this.identity.requireUserId();

    const cards =
      cardIds.length === 0
        ? []
        : await tx.query.card.findMany({
            where: { userId, id: { in: cardIds } },
            with: { purchaseBatches: true, metadata: { columns: { illustrator: true } } },
          });

    const wishlisted = await this.slotRepository.wishlistPreviews(tx, keys);

    return {
      cards: await this.tagRepository.withTags(tx, cards),
      slots: slots.map(serializeCollectionSlot),
      wishlist: wishlisted,
    };
  }

  exportTo(writer: BackupWriter, ids?: string[]) {
    return this.transaction(tx => this.backupRepository.exportTo(tx, writer, ids), true);
  }

  preview(backup: CollectionBackup) {
    return this.transaction(async tx => {
      await ensureUnfiled(tx, this.identity);

      const collectionSources = backup.collections.map(collection => collection.id);

      const ownedCollections = await tx
        .select()
        .from(cardCollection)
        .where(
          and(
            eq(cardCollection.userId, this.identity.requireUserId()),
            or(
              eq(cardCollection.isUnfiled, true),
              inArray(cardCollection.id, collectionSources),
              inArray(cardCollection.importSourceId, collectionSources),
            ),
          ),
        );

      const sources = backup.cards.map(c => c.id);

      const ownedCards =
        sources.length === 0
          ? []
          : await tx
              .select()
              .from(card)
              .where(
                and(
                  eq(card.userId, this.identity.requireUserId()),
                  or(inArray(card.id, sources), inArray(card.importSourceId, sources)),
                ),
              );

      const cardsBySource = firstMatchIndex(ownedCards);
      const incomingByOwnedId = Map.groupBy(backup.cards, c => cardsBySource.get(c.id)?.id);

      const matchedIds = [
        ...new Set(
          backup.cards.flatMap(source => {
            const owned = cardsBySource.get(source.id);

            return owned != null ? [owned.id] : [];
          }),
        ),
      ];

      const purchases = [];

      for (let start = 0; start < matchedIds.length; start += COLLECTION_BATCH_SIZE) {
        const ids = matchedIds.slice(start, start + COLLECTION_BATCH_SIZE);

        const counts = await tx
          .select({ id: card.id, sourceId: card.importSourceId, quantity: count(cardPurchaseBatch.id) })
          .from(card)
          .leftJoin(cardPurchaseBatch, eq(cardPurchaseBatch.cardId, card.id))
          .where(and(eq(card.userId, this.identity.requireUserId()), inArray(card.id, ids)))
          .groupBy(card.id);

        const comparableIds = counts.flatMap(c => {
          const inputs = incomingByOwnedId.get(c.id) ?? [];

          return inputs.some(input => input.purchases.length === c.quantity) ? [c.id] : [];
        });

        if (comparableIds.length > 0) {
          purchases.push(
            ...(await tx.select().from(cardPurchaseBatch).where(inArray(cardPurchaseBatch.cardId, comparableIds))),
          );
        }
      }

      const purchasesByCard = Map.groupBy(purchases, p => p.cardId);

      const tagsByCard = await this.tagRepository.readForCards(
        tx,
        matchedIds.filter(id => incomingByOwnedId.get(id)?.some(input => input.tags !== undefined)),
      );

      let newCollections = 0;
      let updatedCollections = 0;
      let newCards = 0;
      let updatedCards = 0;
      let movedCards = 0;
      const mapping = new Map<string, string | null>();
      const collectionsBySource = firstMatchIndex(ownedCollections);
      const unfiled = ownedCollections.find(c => c.isUnfiled);

      const dependencies = new Set(
        backup.collections.filter(source => source.dependency_only).map(source => source.id),
      );

      for (const source of backup.collections) {
        const owned = source.is_unfiled ? unfiled : collectionsBySource.get(source.id);

        if (owned == null) {
          newCollections += 1;
        } else if (!source.dependency_only) {
          updatedCollections += 1;
        }

        mapping.set(source.id, source.is_unfiled ? null : (owned?.id ?? source.id));
      }

      for (const source of backup.cards) {
        const owned = cardsBySource.get(source.id);

        if (owned == null) {
          newCards += 1;
        } else if (!dependencies.has(source.collection_id)) {
          if (
            !importMatches(owned, purchasesByCard.get(owned.id) ?? [], source) ||
            !matchesBackupTags(tagsByCard.get(owned.id) ?? [], source.tags)
          ) {
            updatedCards += 1;
          }

          if (owned.collectionId !== mapping.get(source.collection_id)) {
            movedCards += 1;
          }
        }
      }

      return {
        new_collection_count: newCollections,
        updated_collection_count: updatedCollections,
        new_card_count: newCards,
        updated_card_count: updatedCards,
        moved_card_count: movedCards,
      };
    }, true);
  }

  async import(backup: CollectionBackup) {
    try {
      const result = await this.transaction(async tx => {
        const unfiled = await ensureUnfiled(tx, this.identity);
        const mapping = new Map<string, string>();

        const collectionSources = backup.collections.map(source => source.id);

        const existingCollections =
          collectionSources.length === 0
            ? []
            : await tx
                .select()
                .from(cardCollection)
                .where(
                  and(
                    eq(cardCollection.userId, this.identity.requireUserId()),
                    or(
                      inArray(cardCollection.id, collectionSources),
                      inArray(cardCollection.importSourceId, collectionSources),
                    ),
                  ),
                );

        const collectionsBySource = firstMatchIndex(existingCollections);
        const created: (typeof cardCollection.$inferInsert)[] = [];

        for (const source of backup.collections) {
          const existing = source.is_unfiled ? unfiled : collectionsBySource.get(source.id);
          const id = existing?.id ?? crypto.randomUUID();

          if (existing == null) {
            created.push({
              id,
              userId: this.identity.requireUserId(),
              importSourceId: source.id,
              name: source.name,
              kind: source.kind,
            });
          } else if (existing.isUnfiled && !source.is_unfiled) {
            throw new LayoutConflict('A named collection cannot replace Unfiled.');
          }

          if (existing != null && existing.kind !== source.kind) {
            throw new LayoutConflict('Collection kind does not match.');
          }

          mapping.set(source.id, id);
        }

        for (let start = 0; start < created.length; start += COLLECTION_BATCH_SIZE) {
          await tx.insert(cardCollection).values(created.slice(start, start + COLLECTION_BATCH_SIZE));
        }

        const wishlistRows = backup.wishlist ?? [];
        const userId = this.identity.requireUserId();

        for (let start = 0; start < wishlistRows.length; start += COLLECTION_BATCH_SIZE) {
          await tx
            .insert(wishlist)
            .values(
              wishlistRows.slice(start, start + COLLECTION_BATCH_SIZE).map(entry => {
                const { origin_image_url, ...printing } = entry;

                return {
                  userId,
                  printingKey: printing.printing_key,
                  card: { ...printing, originImageURL: origin_image_url },
                };
              }),
            )
            .onConflictDoNothing();
        }

        const dependencies = new Set(
          backup.collections.filter(source => source.dependency_only).map(source => source.id),
        );

        const sourceIds = backup.cards.filter(entry => dependencies.has(entry.collection_id)).map(entry => entry.id);

        const existingDependencies =
          sourceIds.length === 0
            ? []
            : await tx
                .select({
                  id: card.id,
                  source: card.importSourceId,
                })
                .from(card)
                .where(
                  and(
                    eq(card.userId, userId),
                    or(inArray(card.id, sourceIds), inArray(card.importSourceId, sourceIds)),
                  ),
                );

        const existingSourceIds = new Set(existingDependencies.flatMap(entry => [entry.id, entry.source]));

        const restore = backup.cards.filter(
          entry => !dependencies.has(entry.collection_id) || !existingSourceIds.has(entry.id),
        );

        const result = await this.cardRepository.restoreCards(restore, tx);

        const sources = backup.cards.map(c => c.id);

        const cards =
          sources.length === 0
            ? []
            : await tx
                .select()
                .from(card)
                .where(
                  and(
                    eq(card.userId, this.identity.requireUserId()),
                    or(inArray(card.id, sources), inArray(card.importSourceId, sources)),
                  ),
                );

        const cardMapping = new Map<string, string>();

        for (const c of cards) {
          cardMapping.set(c.id, c.id);

          if (c.importSourceId != null) {
            cardMapping.set(c.importSourceId, c.id);
          }
        }

        const cardsById = new Map(cards.map(c => [c.id, c]));

        const memberships = new Map<string | null, string[]>();
        const previousCollections = new Set<string | null>();

        for (const input of restore) {
          const id = cardMapping.get(input.id);
          const target = mapping.get(input.collection_id);

          if (id == null || target == null) {
            throw new CollectionNotFound();
          }

          const destination = target === unfiled.id ? null : target;
          const ids = memberships.get(destination) ?? [];
          ids.push(id);
          memberships.set(destination, ids);
          previousCollections.add(cardsById.get(id)?.collectionId ?? null);
        }

        await clearPlacements(tx, this.identity, [...memberships.values()].flat());

        for (const [collectionId, ids] of memberships) {
          for (let start = 0; start < ids.length; start += COLLECTION_BATCH_SIZE) {
            await tx
              .update(card)
              .set({ collectionId })
              .where(
                and(
                  inArray(card.id, ids.slice(start, start + COLLECTION_BATCH_SIZE)),
                  eq(card.userId, this.identity.requireUserId()),
                ),
              );
          }
        }

        await bumpCollections(tx, this.identity, [...previousCollections]);

        const names = backup.collections
          .filter(source => !source.dependency_only)
          .map(source => {
            const id = mapping.get(source.id);

            return { when: cast<string>(id ?? null, 'uuid'), result: source.is_unfiled ? 'Unfiled' : source.name };
          });

        if (names.length > 0) {
          await tx
            .update(cardCollection)
            .set({ name: caseOn<string>(cardCollection.id, names, cardCollection.name) })
            .where(
              and(
                eq(cardCollection.userId, this.identity.requireUserId()),
                inArray(cardCollection.id, [...mapping.values()]),
              ),
            );
        }

        const currentCollections = await tx
          .select()
          .from(cardCollection)
          .where(
            and(
              eq(cardCollection.userId, this.identity.requireUserId()),
              inArray(cardCollection.id, [...mapping.values()]),
            ),
          );

        const currentById = new Map(currentCollections.map(collection => [collection.id, collection]));

        for (const source of backup.collections) {
          if (source.dependency_only) {
            continue;
          }

          const id = mapping.get(source.id);
          const current = id != null ? currentById.get(id) : undefined;

          if (current == null) {
            throw new CollectionNotFound();
          }

          const pages = source.pages.map(p => ({
            id: crypto.randomUUID(),
            slots: p.slots.map(s => {
              const cardId = s.card_id != null ? cardMapping.get(s.card_id) : undefined;

              if (s.card_id != null && cardId == null) {
                throw new CollectionNotFound();
              }

              return { ...s, id: undefined, card_id: cardId };
            }),
          }));

          await this.writeLayout(tx, current, {
            revision: current.revision,
            columns: source.columns,
            rows: source.rows,
            pages,
          });
        }

        return { ...result, collection_count: mapping.size };
      }, true);

      this.diagnostics.setImportProgress({
        stage: 'completed',
        lastCompletedStage: 'completed',
        transactionStatus: 'committed',
      });

      return result;
    } catch (error) {
      this.diagnostics.setImportProgress({
        stage: 'commit',
        lastCompletedStage: 'batch_prepared',
        transactionStatus: 'rolled_back',
      });
      throw error;
    }
  }
}

function firstMatchIndex<T extends { id: string; importSourceId: string | null }>(entries: readonly T[]) {
  const index = new Map<string, T>();

  for (const entry of entries) {
    for (const key of [entry.id, entry.importSourceId]) {
      if (key != null && !index.has(key)) {
        index.set(key, entry);
      }
    }
  }

  return index;
}

function reservedAt(prior: typeof collectionSlot.$inferSelect | undefined, key: string, fallback: string) {
  return prior?.wishlistPrintingKey === key ? (prior.plannedAt ?? fallback) : fallback;
}
