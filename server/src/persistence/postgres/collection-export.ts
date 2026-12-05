import { alwaysTrue, cast, coalesce, compareRows } from 'drizzle-extensions/postgres';
import { and, eq, exists, gt, gte, inArray, isNotNull, isNull, ne, notInArray, or } from 'drizzle-orm';

import type { PostgresCardTagRepository } from './card-tags.ts';
import { COLLECTION_BATCH_SIZE } from './collection-batches.ts';
import { ensureUnfiled, type Transaction } from './collection-transactions.ts';
import { serializeCard, serializePurchase } from '../../cards/utils/cards.ts';
import type { BackupWriter } from '../../collections/backup-stream.ts';
import { COLLECTION_BACKUP_VERSION, UNALLOCATED_SLOT_QUANTITY } from '../../collections/constants.ts';
import { CollectionNotFound } from '../../collections/exceptions.ts';
import { binderPage, collectionSlot, card, cardCollection, cardPurchaseBatch } from '../../db/schema/cards.ts';
import { wishlist } from '../../db/schema/wishlist.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

export class PostgresCollectionBackupRepository {
  private readonly identity: AuthenticatedIdentity;
  private readonly tagRepository: Pick<PostgresCardTagRepository, 'readForCards'>;

  constructor(identity: AuthenticatedIdentity, tagRepository: Pick<PostgresCardTagRepository, 'readForCards'>) {
    this.identity = identity;
    this.tagRepository = tagRepository;
  }

  async exportTo(tx: Transaction, writer: BackupWriter, ids: string[] | undefined) {
    const userId = this.identity.requireUserId();
    const unfiled = await ensureUnfiled(tx, this.identity);
    const selection = and(eq(cardCollection.userId, userId), ids != null ? inArray(cardCollection.id, ids) : undefined);

    if (ids != null) {
      const owned = await tx.select({ id: cardCollection.id }).from(cardCollection).where(selection);

      if (owned.length !== new Set(ids).size) {
        throw new CollectionNotFound();
      }
    }

    const selectedSlots = tx
      .select({ cardId: collectionSlot.cardId, wishlistKey: collectionSlot.wishlistPrintingKey })
      .from(collectionSlot)
      .innerJoin(binderPage, eq(binderPage.id, collectionSlot.pageId))
      .innerJoin(cardCollection, eq(cardCollection.id, binderPage.collectionId))
      .where(selection)
      .as('selected_slots');

    const referencedCard = exists(
      tx.select({ id: selectedSlots.cardId }).from(selectedSlots).where(eq(selectedSlots.cardId, card.id)),
    );

    const dependencies =
      ids != null
        ? await tx
            .selectDistinct({
              id: coalesce<string>(cardCollection.importSourceId, cardCollection.id),
              name: cardCollection.name,
              kind: cardCollection.kind,
              is_unfiled: cardCollection.isUnfiled,
              columns: cardCollection.columns,
              rows: cardCollection.rows,
              revision: cardCollection.revision,
            })
            .from(cardCollection)
            .innerJoin(
              card,
              and(
                eq(card.userId, userId),
                or(
                  eq(card.collectionId, cardCollection.id),
                  and(isNull(card.collectionId), eq(cardCollection.id, unfiled.id)),
                ),
              ),
            )
            .where(and(eq(cardCollection.userId, userId), notInArray(cardCollection.id, ids), referencedCard))
        : [];

    writer.ready();
    await writer.write(`{"version":${COLLECTION_BACKUP_VERSION},"collections":[`);
    let collectionCursor: string | undefined;
    let collectionSeparator = '';

    while (true) {
      const batch = await tx
        .select()
        .from(cardCollection)
        .where(and(selection, collectionCursor != null ? gt(cardCollection.id, collectionCursor) : undefined))
        .orderBy(cardCollection.id)
        .limit(COLLECTION_BATCH_SIZE);

      if (batch.length === 0) {
        break;
      }

      const ids = batch.map(collection => collection.id);
      const pages = this.exportPages(tx, ids);
      const slots = this.exportSlots(tx, ids);
      let nextPage = await pages.next();
      let nextSlot = await slots.next();

      for (const collection of batch) {
        const { id, importSourceId, name, kind, isUnfiled, columns, rows, revision } = collection;
        const fields = { id: importSourceId ?? id, name, kind, is_unfiled: isUnfiled, columns, rows, revision };
        await writer.write(collectionSeparator + JSON.stringify(fields).slice(0, -1) + ',"pages":[');
        let pageSeparator = '';

        while (!nextPage.done && nextPage.value.collectionId === collection.id) {
          const page = nextPage.value;
          await writer.write(pageSeparator + JSON.stringify({ id: page.id }).slice(0, -1) + ',"slots":[');
          let slotSeparator = '';

          while (!nextSlot.done && nextSlot.value.pageId === page.id) {
            const value = nextSlot.value;

            const slot = {
              id: value.id,
              row: value.row,
              column: value.column,
              quantity: value.card_id == null ? UNALLOCATED_SLOT_QUANTITY : value.quantity,
              card_id: value.card_id ?? undefined,
              label: value.label ?? undefined,
              wishlist_printing_key: value.wishlist_printing_key ?? undefined,
            };

            await writer.write(slotSeparator + JSON.stringify(slot));
            slotSeparator = ',';
            nextSlot = await slots.next();
          }

          await writer.write(']}');
          pageSeparator = ',';
          nextPage = await pages.next();
        }

        await writer.write(']}');
        collectionSeparator = ',';
        collectionCursor = id;
      }

      if (batch.length < COLLECTION_BATCH_SIZE) {
        break;
      }
    }

    for (const dependency of dependencies) {
      await writer.write(
        collectionSeparator +
          JSON.stringify({
            ...dependency,
            pages: [],
            dependency_only: true,
          }),
      );
      collectionSeparator = ',';
    }

    await writer.write('],"cards":[');
    let cardCursor: { timestamp: string; id: string } | undefined;
    let cardSeparator = '';

    while (true) {
      const batch = await tx
        .select({
          card,
          cursorTimestamp: cast<string>(card.createdAt, 'text'),
          sourceCollectionId: coalesce<string>(cardCollection.importSourceId, cardCollection.id),
        })
        .from(card)
        .innerJoin(
          cardCollection,
          and(
            eq(cardCollection.userId, card.userId),
            or(
              eq(card.collectionId, cardCollection.id),
              and(isNull(card.collectionId), eq(cardCollection.id, unfiled.id)),
            ),
          ),
        )
        .where(
          and(
            eq(card.userId, userId),
            ids == null ? selection : or(selection, referencedCard),
            cardCursor != null
              ? compareRows([card.createdAt, card.id], '>', [cardCursor.timestamp, cardCursor.id])
              : undefined,
          ),
        )
        .orderBy(card.createdAt, card.id)
        .limit(COLLECTION_BATCH_SIZE);

      const last = batch.at(-1);

      if (last == null) {
        break;
      }

      cardCursor = { timestamp: last.cursorTimestamp, id: last.card.id };
      const ordered = batch.toSorted((a, b) => a.card.id.localeCompare(b.card.id));

      const purchases = this.exportPurchases(
        tx,
        ordered.map(entry => entry.card.id),
      );

      const tags = await this.tagRepository.readForCards(
        tx,
        ordered.map(entry => entry.card.id),
      );

      let nextPurchase = await purchases.next();

      for (const entry of ordered) {
        const fields = serializeCard({ ...entry.card, purchaseBatches: [] });
        const { purchases: _purchases, ...core } = fields;
        await writer.write(
          cardSeparator +
            JSON.stringify({
              ...core,
              tags: (tags.get(entry.card.id) ?? []).map(({ name, color_hex }) => ({ name, color_hex })),
              id: entry.card.importSourceId ?? entry.card.id,
              collection_id: entry.sourceCollectionId,
            }).slice(0, -1) +
            ',"purchases":[',
        );
        let purchaseSeparator = '';

        while (!nextPurchase.done && nextPurchase.value.cardId === entry.card.id) {
          const purchase = nextPurchase.value;
          await writer.write(purchaseSeparator + JSON.stringify(serializePurchase(purchase)));
          purchaseSeparator = ',';
          nextPurchase = await purchases.next();
        }

        await writer.write(']}');
        cardSeparator = ',';
      }

      if (batch.length < COLLECTION_BATCH_SIZE) {
        break;
      }
    }

    await writer.write('],"wishlist":[');

    const keys = tx
      .select({ key: selectedSlots.wishlistKey })
      .from(selectedSlots)
      .where(isNotNull(selectedSlots.wishlistKey));

    let wishlistSeparator = '';
    let wishlistCursor: string | undefined;

    while (true) {
      const rows = await tx
        .select()
        .from(wishlist)
        .where(
          and(
            eq(wishlist.userId, userId),
            inArray(wishlist.printingKey, keys),
            wishlistCursor != null ? gt(wishlist.printingKey, wishlistCursor) : undefined,
          ),
        )
        .orderBy(wishlist.printingKey)
        .limit(COLLECTION_BATCH_SIZE);

      for (const row of rows) {
        const { originImageURL, ...printing } = row.card;
        await writer.write(wishlistSeparator + JSON.stringify({ ...printing, origin_image_url: originImageURL }));
        wishlistCursor = row.printingKey;
        wishlistSeparator = ',';
      }

      if (rows.length < COLLECTION_BATCH_SIZE) {
        break;
      }
    }

    await writer.write(']');
  }

  private async *exportPages(tx: Transaction, ids: string[]) {
    let cursor: { collectionId: string; position: number } | undefined;

    while (true) {
      const pages = await tx
        .select()
        .from(binderPage)
        .where(
          and(
            inArray(binderPage.collectionId, ids),
            cursor != null
              ? compareRows([binderPage.collectionId, binderPage.position], '>', [cursor.collectionId, cursor.position])
              : undefined,
          ),
        )
        .orderBy(binderPage.collectionId, binderPage.position)
        .limit(COLLECTION_BATCH_SIZE);

      for (const page of pages) {
        cursor = page;
        yield page;
      }

      if (pages.length < COLLECTION_BATCH_SIZE) {
        return;
      }
    }
  }

  private async *exportSlots(tx: Transaction, ids: string[]) {
    let cursor: { collectionId: string; position: number; row: number; column: number } | undefined;

    while (true) {
      const pages = tx
        .select({ id: binderPage.id, collectionId: binderPage.collectionId, position: binderPage.position })
        .from(binderPage)
        .where(
          and(
            inArray(binderPage.collectionId, ids),
            cursor != null
              ? or(
                  gt(binderPage.collectionId, cursor.collectionId),
                  and(eq(binderPage.collectionId, cursor.collectionId), gte(binderPage.position, cursor.position)),
                )
              : undefined,
          ),
        )
        .orderBy(binderPage.collectionId, binderPage.position)
        .as('export_pages');

      // A bounded lateral lookup keeps each page on the slot-position index.
      const pageSlots = tx
        .select({
          id: collectionSlot.id,
          label: collectionSlot.label,
          wishlistKey: collectionSlot.wishlistPrintingKey,
          row: collectionSlot.row,
          column: collectionSlot.column,
          quantity: collectionSlot.quantity,
          cardId: collectionSlot.cardId,
        })
        .from(collectionSlot)
        .where(
          and(
            eq(collectionSlot.pageId, pages.id),
            cursor != null
              ? or(
                  ne(pages.collectionId, cursor.collectionId),
                  ne(pages.position, cursor.position),
                  compareRows([collectionSlot.row, collectionSlot.column], '>', [cursor.row, cursor.column]),
                )
              : undefined,
          ),
        )
        .orderBy(collectionSlot.row, collectionSlot.column)
        .limit(COLLECTION_BATCH_SIZE)
        .as('page_slots');

      const slots = await tx
        .select({
          pageId: pages.id,
          collectionId: pages.collectionId,
          position: pages.position,
          id: pageSlots.id,
          label: pageSlots.label,
          wishlist_printing_key: pageSlots.wishlistKey,
          row: pageSlots.row,
          column: pageSlots.column,
          quantity: pageSlots.quantity,
          card_id: coalesce<string>(card.importSourceId, card.id),
        })
        .from(pages)
        .innerJoinLateral(pageSlots, alwaysTrue())
        .leftJoin(card, eq(card.id, pageSlots.cardId))
        // Preserve the constant collection sort key outside the ordered subquery.
        .where(inArray(pages.collectionId, ids))
        .orderBy(pages.collectionId, pages.position, pageSlots.row, pageSlots.column)
        .limit(COLLECTION_BATCH_SIZE);

      for (const slot of slots) {
        cursor = slot;
        yield slot;
      }

      if (slots.length < COLLECTION_BATCH_SIZE) {
        return;
      }
    }
  }

  private async *exportPurchases(tx: Transaction, ids: string[]) {
    let cursor: { cardId: string; id: string } | undefined;

    while (true) {
      const purchases = await tx
        .select()
        .from(cardPurchaseBatch)
        .where(
          and(
            inArray(cardPurchaseBatch.cardId, ids),
            cursor != null
              ? compareRows([cardPurchaseBatch.cardId, cardPurchaseBatch.id], '>', [cursor.cardId, cursor.id])
              : undefined,
          ),
        )
        .orderBy(cardPurchaseBatch.cardId, cardPurchaseBatch.id)
        .limit(COLLECTION_BATCH_SIZE);

      for (const purchase of purchases) {
        cursor = purchase;
        yield purchase;
      }

      if (purchases.length < COLLECTION_BATCH_SIZE) {
        return;
      }
    }
  }
}
