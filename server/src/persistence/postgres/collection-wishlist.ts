import { jsonText } from 'drizzle-extensions/postgres';
import { and, eq, inArray } from 'drizzle-orm';

import type { CollectionWishlistPreview } from '../../collections/types.ts';
import type { Database } from '../../db/index.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card, cardCollection } from '../../db/schema/cards.ts';
import { wishlist } from '../../db/schema/wishlist.ts';

export async function collectionWishlistPreviews(
  db: Pick<Database, 'selectDistinctOn'>,
  userId: string,
  printingKeys: readonly string[],
): Promise<CollectionWishlistPreview[]> {
  if (printingKeys.length === 0) {
    return [];
  }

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
