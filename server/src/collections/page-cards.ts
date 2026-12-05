import type { CollectionPage } from './repository.ts';
import { serializeCollectionWishlistPreview } from './wishlist-preview.ts';
import { serializeOwnedCardDetails } from '../cards/utils/cards.ts';
import type { HonoContext } from '../context.ts';

export async function serializeCollectionPage(c: HonoContext, page: CollectionPage) {
  const cards = await serializeOwnedCardDetails(c, page.cards);
  const baseURL = c.get('config').PUBLIC_BASE_URL;

  return {
    cards,
    slots: page.slots,
    wishlist: page.wishlist.map(printing => serializeCollectionWishlistPreview(printing, baseURL)),
  };
}
