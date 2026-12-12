import crypto from 'node:crypto';

import { advisoryTransactionLock, caseOn, cast, compareRows, increment } from 'drizzle-extensions/postgres';
import { and, eq, gt, inArray, isNull, or } from 'drizzle-orm';

import { COLLECTION_BATCH_SIZE } from './collection-batches.ts';
import { UNALLOCATED_SLOT_QUANTITY } from '../../collections/constants.ts';
import { CARD_HOME_COLLECTION_KINDS } from '../../collections/domain/kinds.ts';
import { CollectionNotFound } from '../../collections/exceptions.ts';
import type { Database } from '../../db/index.ts';
import { binderPage, collectionSlot, cardCollection, card } from '../../db/schema/cards.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

export type Transaction = Parameters<Parameters<Database['transaction']>[0]>[0];

export function collectionAccountLockKey(identity: AuthenticatedIdentity): string {
  return `cards.import:${identity.requireUserId()}`;
}

export async function lockCollections(tx: Transaction, identity: AuthenticatedIdentity) {
  await tx.execute(advisoryTransactionLock(collectionAccountLockKey(identity)));
}

export async function ensureUnfiled(tx: Transaction, identity: AuthenticatedIdentity) {
  const userId = identity.requireUserId();

  const find = () => {
    return tx
      .select()
      .from(cardCollection)
      .where(and(eq(cardCollection.userId, userId), eq(cardCollection.isUnfiled, true)));
  };

  const [existing] = await find();

  if (existing != null) {
    return existing;
  }

  await tx
    .insert(cardCollection)
    .values({ id: crypto.randomUUID(), userId, name: 'Unfiled', isUnfiled: true })
    .onConflictDoNothing();

  const [collection] = await find();

  if (collection == null) {
    throw new CollectionNotFound();
  }

  return collection;
}

export async function collectionMembership(
  tx: Transaction,
  identity: AuthenticatedIdentity,
  id: string | null | undefined,
) {
  if (id == null) {
    return null;
  }

  const [owned] = await tx
    .select()
    .from(cardCollection)
    .where(
      and(
        eq(cardCollection.id, id),
        eq(cardCollection.userId, identity.requireUserId()),
        inArray(cardCollection.kind, CARD_HOME_COLLECTION_KINDS),
      ),
    );

  if (owned == null) {
    throw new CollectionNotFound();
  }

  return !owned.isUnfiled ? owned.id : null;
}

export async function bumpCollections(
  tx: Transaction,
  identity: AuthenticatedIdentity,
  collectionIds: readonly (string | null)[],
) {
  if (collectionIds.length === 0) {
    return;
  }

  const ids = [...new Set(collectionIds.filter(id => id !== null))];
  await tx
    .update(cardCollection)
    .set({ revision: increment(cardCollection.revision) })
    .where(
      and(
        eq(cardCollection.userId, identity.requireUserId()),
        or(
          collectionIds.includes(null) ? eq(cardCollection.isUnfiled, true) : undefined,
          ids.length > 0 ? inArray(cardCollection.id, ids) : undefined,
        ),
      ),
    );
}

export async function clearPlacements(tx: Transaction, identity: AuthenticatedIdentity, cardIds: readonly string[]) {
  for (let start = 0; start < cardIds.length; start += COLLECTION_BATCH_SIZE) {
    const owned = tx
      .select({ id: card.id })
      .from(card)
      .where(
        and(
          inArray(card.id, cardIds.slice(start, start + COLLECTION_BATCH_SIZE)),
          eq(card.userId, identity.requireUserId()),
        ),
      );

    const allocations = and(inArray(collectionSlot.cardId, owned), gt(collectionSlot.quantity, 0));
    await tx.delete(collectionSlot).where(and(allocations, isNull(collectionSlot.label)));
    await tx.update(collectionSlot).set({ cardId: null, quantity: UNALLOCATED_SLOT_QUANTITY }).where(allocations);
  }
}

interface ReconcilePlacementsOptions {
  cardId: string;
  total: number;
}

export async function reconcilePlacements(
  tx: Transaction,
  identity: AuthenticatedIdentity,
  entries: readonly ReconcilePlacementsOptions[],
) {
  if (entries.length === 0) {
    return 0;
  }

  const remainingByCard = new Map(entries.map(entry => [entry.cardId, entry.total]));
  let removed = 0;
  let cursor: { cardId: string; position: number; row: number; column: number; id: string } | undefined;

  while (true) {
    const slots = await tx
      .select({ slot: collectionSlot, position: binderPage.position })
      .from(collectionSlot)
      .innerJoin(binderPage, eq(collectionSlot.pageId, binderPage.id))
      .innerJoin(card, eq(collectionSlot.cardId, card.id))
      .where(
        and(
          inArray(card.id, [...remainingByCard.keys()]),
          gt(collectionSlot.quantity, 0),
          eq(card.userId, identity.requireUserId()),
          cursor != null
            ? compareRows(
                [
                  collectionSlot.cardId,
                  binderPage.position,
                  collectionSlot.row,
                  collectionSlot.column,
                  collectionSlot.id,
                ],
                '>',
                [cursor.cardId, cursor.position, cursor.row, cursor.column, cursor.id],
              )
            : undefined,
        ),
      )
      .orderBy(collectionSlot.cardId, binderPage.position, collectionSlot.row, collectionSlot.column, collectionSlot.id)
      .limit(COLLECTION_BATCH_SIZE);

    const deleted: string[] = [];
    const emptied: string[] = [];
    const adjusted: { id: string; quantity: number }[] = [];

    for (const { slot, position } of slots) {
      const cardId = slot.cardId;

      if (cardId == null) {
        throw new CollectionNotFound();
      }

      const remaining = remainingByCard.get(cardId);

      if (remaining == null) {
        throw new CollectionNotFound();
      }

      const keep = Math.min(remaining, slot.quantity);
      remainingByCard.set(cardId, remaining - keep);
      removed += slot.quantity - keep;
      cursor = { ...slot, cardId, position };

      if (keep === 0) {
        (slot.label == null ? deleted : emptied).push(slot.id);
      } else if (keep !== slot.quantity) {
        adjusted.push({ id: slot.id, quantity: keep });
      }
    }

    if (deleted.length > 0) {
      await tx.delete(collectionSlot).where(inArray(collectionSlot.id, deleted));
    }

    if (emptied.length > 0) {
      await tx
        .update(collectionSlot)
        .set({ cardId: null, quantity: UNALLOCATED_SLOT_QUANTITY })
        .where(inArray(collectionSlot.id, emptied));
    }

    if (adjusted.length > 0) {
      const cases = adjusted.map(slot => ({
        when: cast<string>(slot.id, 'uuid'),
        result: cast<number>(slot.quantity, 'integer'),
      }));

      await tx
        .update(collectionSlot)
        .set({ quantity: caseOn<number>(collectionSlot.id, cases, collectionSlot.quantity) })
        .where(
          inArray(
            collectionSlot.id,
            adjusted.map(slot => slot.id),
          ),
        );
    }

    if (slots.length < COLLECTION_BATCH_SIZE) {
      return removed;
    }
  }
}

export function membershipFilter(collectionId: string | null) {
  return collectionId == null ? isNull(card.collectionId) : eq(card.collectionId, collectionId);
}
