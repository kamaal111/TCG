import { sha256Hex } from '@tcg/crypto/sha256';
import type { z } from 'zod';

import { ownedCardContentHash, serializeCardWithPrice } from './cards.ts';
import { OWNED_CARD_PRICE_STATUSES } from '../../card-pricing/schemas/responses.ts';
import { serializeOwnedCardPrice, serializePricedCard } from '../../card-pricing/utils/pricing.ts';
import type { Collection } from '../../collections/schemas/responses.ts';
import { serializeCollectionWishlistPreview } from '../../collections/wishlist-preview.ts';
import type { HonoContext } from '../../context.ts';
import type { OfflineCollectionIDs } from '../offline-collection-repository.ts';
import type { ManifestSchema } from '../schemas/offline-collection.ts';
import type { CardWithPriceResponse } from '../schemas/responses.ts';

export function hashOfflineRecord(value: CardWithPriceResponse | Collection | z.infer<typeof ManifestSchema>) {
  return sha256Hex(JSON.stringify(value));
}

export async function readOfflineRecords(c: HonoContext, ids: OfflineCollectionIDs | undefined) {
  const [snapshot, display] = await Promise.all([
    c.get('offlineCollectionRepository').read(ids),
    c.get('forexService').displayContext(),
  ]);

  const presentation = display.isOk() ? display.value : c.get('forexService').displayContextWithoutRates();

  const cards = snapshot.cards.map(({ owned, price }) => {
    const cached = price != null ? serializePricedCard(owned.game, price, c.get('config').PUBLIC_BASE_URL) : undefined;

    if (cached == null) {
      return serializeCardWithPrice(
        owned,
        { card_id: owned.id, status: OWNED_CARD_PRICE_STATUSES.UNAVAILABLE },
        presentation,
      );
    }

    return serializeCardWithPrice(owned, serializeOwnedCardPrice(owned.id, cached), presentation);
  });

  const cardContentHashes = new Map(snapshot.cards.map(({ owned }) => [owned.id, ownedCardContentHash(owned)]));

  const baseURL = c.get('config').PUBLIC_BASE_URL;
  const wishlist = new Map(snapshot.wishlist.map(row => [row.key, serializeCollectionWishlistPreview(row, baseURL)]));

  const collections = snapshot.collections.map(collection => {
    const keys = new Set(
      collection.pages.flatMap(page => {
        return page.slots.flatMap(slot => (slot.wishlist_printing_key == null ? [] : [slot.wishlist_printing_key]));
      }),
    );

    const previews = [...keys].flatMap(key => {
      const row = wishlist.get(key);

      return row == null ? [] : [row];
    });

    return { ...collection, wishlist_previews: previews.length > 0 ? previews : undefined };
  });

  return { cards, collections, cardContentHashes };
}

export function offlineEntriesFor(records: Awaited<ReturnType<typeof readOfflineRecords>>) {
  return [
    ...records.cards.map(card => ({
      kind: 'card' as const,
      id: card.id,
      hash: hashOfflineRecord(card),
      content_hash: records.cardContentHashes.get(card.id),
    })),
    ...records.collections.map(collection => ({
      kind: 'collection' as const,
      id: collection.id,
      layout_revision: collection.revision,
      hash: hashOfflineRecord(collection),
    })),
  ].sort((left, right) => left.kind.localeCompare(right.kind) || left.id.localeCompare(right.id));
}
