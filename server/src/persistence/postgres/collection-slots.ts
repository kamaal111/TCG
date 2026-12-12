import crypto from 'node:crypto';

import { caseOn, cast, jsonText } from 'drizzle-extensions/postgres';
import { and, desc, eq, inArray, isNotNull, or } from 'drizzle-orm';

import { COLLECTION_BATCH_SIZE } from './collection-batches.ts';
import { bumpCollections, ensureUnfiled, type Transaction } from './collection-transactions.ts';
import { printingKey } from '../../card-pricing/utils/printing-key.ts';
import { UNALLOCATED_SLOT_QUANTITY } from '../../collections/constants.ts';
import { COLLECTION_KIND_RULES } from '../../collections/domain/kinds.ts';
import { BinderFull, CollectionNotFound } from '../../collections/exceptions.ts';
import type { CollectionWishlistPreview } from '../../collections/types.ts';
import type { Database } from '../../db/index.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { binderPage, card, cardCollection, collectionSlot } from '../../db/schema/cards.ts';
import { wishlist } from '../../db/schema/wishlist.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

interface PlacementOptions {
  tx: Transaction;
  collectionId: string | null;
  cardId: string;
  quantity: number;
  maximumPages: number;
}

interface Acquisition {
  card: Pick<typeof card.$inferSelect, 'id' | 'game' | 'pricingSource' | 'pricingCardId' | 'collectionId'>;
  quantity: number;
  explicitHome?: boolean;
}

export class PostgresCollectionSlotRepository {
  private readonly identity: AuthenticatedIdentity;

  constructor(identity: AuthenticatedIdentity) {
    this.identity = identity;
  }

  async placeCardInBinder({ tx, collectionId, cardId, quantity, maximumPages }: PlacementOptions) {
    const [collection] =
      collectionId == null
        ? [await ensureUnfiled(tx, this.identity)]
        : await tx
            .select()
            .from(cardCollection)
            .where(and(eq(cardCollection.id, collectionId), eq(cardCollection.userId, this.identity.requireUserId())));

    if (collection == null) {
      throw new CollectionNotFound();
    }

    const [lastOccupied] = await tx
      .select({ position: binderPage.position, row: collectionSlot.row, column: collectionSlot.column })
      .from(binderPage)
      .innerJoin(collectionSlot, eq(collectionSlot.pageId, binderPage.id))
      .where(
        and(
          eq(binderPage.collectionId, collection.id),
          or(
            isNotNull(collectionSlot.cardId),
            isNotNull(collectionSlot.label),
            isNotNull(collectionSlot.wishlistPrintingKey),
          ),
        ),
      )
      .orderBy(desc(binderPage.position), desc(collectionSlot.row), desc(collectionSlot.column))
      .limit(1);

    const capacity = collection.rows * collection.columns;
    const nextSlot = lastOccupied == null ? 0 : (lastOccupied.row - 1) * collection.columns + lastOccupied.column;
    const position = (lastOccupied?.position ?? 0) + Math.floor(nextSlot / capacity);
    const slotIndex = nextSlot % capacity;
    const row = Math.floor(slotIndex / collection.columns) + 1;
    const column = (slotIndex % collection.columns) + 1;

    const [page] = await tx
      .select({ id: binderPage.id })
      .from(binderPage)
      .where(and(eq(binderPage.collectionId, collection.id), eq(binderPage.position, position)))
      .limit(1);

    if (page != null) {
      await tx
        .insert(collectionSlot)
        .values({ pageId: page.id, cardId, row, column, quantity })
        .onConflictDoUpdate({
          target: [collectionSlot.pageId, collectionSlot.row, collectionSlot.column],
          set: { cardId, quantity },
        });

      return;
    }

    if (position >= maximumPages) {
      throw new BinderFull();
    }

    const pageId = crypto.randomUUID();
    await tx.insert(binderPage).values({ id: pageId, collectionId: collection.id, position });
    await tx.insert(collectionSlot).values({ pageId, cardId, row, column, quantity });
  }

  async wishlistPreviews(
    db: Pick<Database, 'selectDistinctOn'>,
    printingKeys: readonly string[],
  ): Promise<CollectionWishlistPreview[]> {
    if (printingKeys.length === 0) {
      return [];
    }

    const userId = this.identity.requireUserId();

    return db
      .selectDistinctOn([wishlist.printingKey], {
        key: wishlist.printingKey,
        name: jsonText(wishlist.card, 'name'),
        origin: jsonText(wishlist.card, 'originImageURL'),
        ownedIn: cardCollection.name,
      })
      .from(wishlist)
      .leftJoin(cardPrice, eq(cardPrice.id, jsonText(wishlist.card, 'id')))
      .leftJoin(
        card,
        and(
          eq(card.userId, userId),
          eq(card.game, cardPrice.game),
          eq(card.pricingSource, cardPrice.pricingSource),
          eq(card.pricingCardId, cardPrice.pricingCardId),
        ),
      )
      .leftJoin(cardCollection, and(eq(cardCollection.id, card.collectionId), eq(cardCollection.userId, userId)))
      .where(and(eq(wishlist.userId, userId), inArray(wishlist.printingKey, [...printingKeys])))
      .orderBy(wishlist.printingKey, card.createdAt, card.id);
  }

  async fillWishlistSlots(tx: Transaction, acquisitions: readonly Acquisition[]) {
    const keys = new Map<string, Acquisition[]>();

    for (const entry of acquisitions) {
      const { pricingSource, game, pricingCardId } = entry.card;

      if (pricingSource == null || pricingCardId == null) {
        continue;
      }

      const key = printingKey({ pricingSource, game, pricingCardId });
      const entries = keys.get(key) ?? [];
      entries.push(entry);
      keys.set(key, entries);
    }

    const placements = new Map<string, string | null>();

    if (keys.size === 0) {
      return placements;
    }

    const userId = this.identity.requireUserId();

    const waiting = await tx
      .select({
        id: collectionSlot.id,
        key: collectionSlot.wishlistPrintingKey,
        collection: cardCollection.id,
        kind: cardCollection.kind,
        unfiled: cardCollection.isUnfiled,
      })
      .from(collectionSlot)
      .innerJoin(binderPage, eq(binderPage.id, collectionSlot.pageId))
      .innerJoin(cardCollection, eq(cardCollection.id, binderPage.collectionId))
      .where(
        and(
          eq(collectionSlot.wishlistUserId, userId),
          eq(cardCollection.userId, userId),
          inArray(collectionSlot.wishlistPrintingKey, [...keys.keys()]),
        ),
      )
      .orderBy(collectionSlot.plannedAt, collectionSlot.id);

    const changed: { id: string; cardId: string; quantity: number }[] = [];
    const touched = new Set<string>();

    for (const [key, slots] of Map.groupBy(waiting, slot => slot.key)) {
      if (key == null) {
        continue;
      }

      const entries = keys.get(key) ?? [];
      const first = entries[0];

      if (first == null) {
        continue;
      }

      const homes = [];

      for (const slot of slots) {
        touched.add(slot.collection);

        if (COLLECTION_KIND_RULES[slot.kind].ownsCards) {
          homes.push(slot);
        } else {
          changed.push({ id: slot.id, cardId: first.card.id, quantity: UNALLOCATED_SLOT_QUANTITY });
        }
      }

      const selected = first.explicitHome
        ? homes.filter(slot => (!slot.unfiled ? slot.collection : null) === first.card.collectionId)
        : homes;

      for (const [index, entry] of entries.entries()) {
        const match = selected[index];

        if (match == null) {
          break;
        }

        placements.set(entry.card.id, !match.unfiled ? match.collection : null);
        changed.push({ id: match.id, cardId: entry.card.id, quantity: entry.quantity });
      }
    }

    for (let start = 0; start < changed.length; start += COLLECTION_BATCH_SIZE) {
      const batch = changed.slice(start, start + COLLECTION_BATCH_SIZE);
      await tx
        .update(collectionSlot)
        .set({
          cardId: caseOn<string>(
            collectionSlot.id,
            batch.map(slot => ({
              when: cast<string>(slot.id, 'uuid'),
              result: cast<string>(slot.cardId, 'uuid'),
            })),
            collectionSlot.cardId,
          ),
          quantity: caseOn<number>(
            collectionSlot.id,
            batch.map(slot => ({
              when: cast<string>(slot.id, 'uuid'),
              result: cast<number>(slot.quantity, 'integer'),
            })),
            collectionSlot.quantity,
          ),
          wishlistUserId: null,
          wishlistPrintingKey: null,
          plannedAt: null,
        })
        .where(
          and(
            eq(collectionSlot.wishlistUserId, userId),
            inArray(
              collectionSlot.id,
              batch.map(slot => slot.id),
            ),
          ),
        );
    }

    await bumpCollections(tx, this.identity, [...touched]);

    return placements;
  }

  async collectionsReferencingCards(tx: Transaction, cardIds: readonly string[]) {
    if (cardIds.length === 0) {
      return [];
    }

    return tx
      .selectDistinct({ id: cardCollection.id })
      .from(collectionSlot)
      .innerJoin(binderPage, eq(binderPage.id, collectionSlot.pageId))
      .innerJoin(cardCollection, eq(cardCollection.id, binderPage.collectionId))
      .where(
        and(
          eq(cardCollection.userId, this.identity.requireUserId()),
          isNotNull(collectionSlot.cardId),
          inArray(collectionSlot.cardId, [...cardIds]),
        ),
      );
  }
}
