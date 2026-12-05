import { caseOn, cast } from 'drizzle-extensions/postgres';
import { and, eq, inArray, isNotNull } from 'drizzle-orm';

import { COLLECTION_BATCH_SIZE } from './collection-batches.ts';
import { bumpCollections, type Transaction } from './collection-transactions.ts';
import { printingKey } from '../../card-pricing/utils/printing-key.ts';
import type { card } from '../../db/schema/cards.ts';
import { binderPage, cardCollection, collectionSlot } from '../../db/schema/cards.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

interface Acquisition {
  card: Pick<typeof card.$inferSelect, 'id' | 'game' | 'pricingSource' | 'pricingCardId' | 'collectionId'>;
  quantity: number;
  explicitHome?: boolean;
}

export async function fillWishlistSlots(
  tx: Transaction,
  identity: AuthenticatedIdentity,
  acquisitions: readonly Acquisition[],
) {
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

  const userId = identity.requireUserId();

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

    const regular = [];

    for (const slot of slots) {
      touched.add(slot.collection);

      if (slot.kind === 'regular') {
        regular.push(slot);
      } else {
        changed.push({ id: slot.id, cardId: first.card.id, quantity: 0 });
      }
    }

    const selected = first.explicitHome
      ? regular.filter(slot => (slot.unfiled ? null : slot.collection) === first.card.collectionId)
      : regular;

    for (const [index, entry] of entries.entries()) {
      const match = selected[index];

      if (match == null) {
        break;
      }

      placements.set(entry.card.id, match.unfiled ? null : match.collection);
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

  await bumpCollections(tx, identity, [...touched]);

  return placements;
}

export async function collectionsReferencingCards(
  tx: Transaction,
  identity: AuthenticatedIdentity,
  cardIds: readonly string[],
) {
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
        eq(cardCollection.userId, identity.requireUserId()),
        isNotNull(collectionSlot.cardId),
        inArray(collectionSlot.cardId, [...cardIds]),
      ),
    );
}
