import { EmptyFilter } from 'drizzle-orm';

import { PostgresCardMetadataRepository } from './card-metadata.ts';
import { serializeCollectionLayout } from './collection-layout.ts';
import { PostgresCollectionSlotRepository } from './collection-slots.ts';
import type { OfflineCollectionIDs, OfflineCollectionRepository } from '../../cards/offline-collection-repository.ts';
import type { Database } from '../../db/index.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

type OfflineQueryDatabase = Pick<Database, 'query'>;

export class PostgresOfflineCollectionRepository implements OfflineCollectionRepository {
  private readonly db: Database;
  private readonly metadata: PostgresCardMetadataRepository;
  private readonly slotRepository: PostgresCollectionSlotRepository;
  private readonly identity: AuthenticatedIdentity;

  constructor(db: Database, identity: AuthenticatedIdentity) {
    this.db = db;
    this.metadata = new PostgresCardMetadataRepository(db, identity);
    this.slotRepository = new PostgresCollectionSlotRepository(identity);
    this.identity = identity;
  }

  async read(ids: OfflineCollectionIDs | undefined) {
    if (ids?.collections.length === 0) {
      return { cards: await this.readCards(this.db, ids.cards), collections: [], wishlist: [] };
    }

    if (ids?.cards.length === 0) {
      return { cards: [], ...(await this.readCollections(this.db, ids.collections)) };
    }

    return this.db.transaction(
      async tx => ({
        cards: await this.readCards(tx, ids?.cards),
        ...(await this.readCollections(tx, ids?.collections)),
      }),
      { isolationLevel: 'repeatable read', accessMode: 'read only' },
    );
  }

  private async readCards(db: OfflineQueryDatabase, ids: string[] | undefined) {
    if (ids?.length === 0) {
      return [];
    }

    const cards = await db.query.card.findMany({
      where: { userId: this.identity.requireUserId(), id: ids != null ? { in: ids } : EmptyFilter },
      extras: {
        cachedAlias: owned => this.metadata.cachedEnglishSearchAlias(owned),
      },
      with: {
        metadata: { columns: { illustrator: true, rarity: true, englishSearchAlias: true } },
        purchaseBatches: {
          columns: { createdAt: false, updatedAt: false },
          orderBy: { createdAt: 'asc', id: 'asc' },
        },
        cachedPrices: { orderBy: { pricedOn: 'desc' }, limit: 1 },
        tags: { columns: { id: true, name: true, colorHex: true }, orderBy: { nameKey: 'asc' } },
      },
    });

    return cards.map(({ metadata, cachedPrices, cachedAlias, tags, ...owned }) => ({
      owned: {
        ...owned,
        tags: tags.map(({ id, name, colorHex }) => ({ id, name, color_hex: colorHex })),
        illustrator: metadata?.illustrator,
        rarity: metadata?.rarity,
        englishSearchAlias: metadata?.englishSearchAlias ?? cachedAlias,
      },
      price: cachedPrices[0],
    }));
  }

  private async readCollections(
    db: OfflineQueryDatabase & Pick<Database, 'selectDistinctOn'>,
    ids: string[] | undefined,
  ) {
    const owner = this.identity.requireUserId();

    const collections = await db.query.cardCollection.findMany({
      where: { userId: owner, id: ids != null ? { in: ids } : EmptyFilter },
      with: {
        pages: {
          orderBy: { position: 'asc' },
          with: {
            slots: {
              where: { OR: [{ cardId: { isNull: true } }, { card: { userId: owner } }] },
              orderBy: { row: 'asc', column: 'asc' },
            },
          },
        },
      },
    });

    const keys = new Set<string>();

    const layouts = collections.map(collection => {
      for (const page of collection.pages) {
        for (const slot of page.slots) {
          if (slot.wishlistPrintingKey != null) {
            keys.add(slot.wishlistPrintingKey);
          }
        }
      }

      const slotsByPage = new Map(collection.pages.map(page => [page.id, page.slots]));

      return serializeCollectionLayout(collection, collection.pages, slotsByPage);
    });

    return { collections: layouts, wishlist: await this.slotRepository.wishlistPreviews(db, [...keys]) };
  }
}
