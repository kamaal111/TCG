import { serializeOwnedCardDetails } from '../../cards/utils/cards.ts';
import type { CardPresentation } from '../../cards/utils/cards.ts';
import type { CollectionPage } from '../repository.ts';
import { serializeCollectionWishlistPreview } from '../wishlist-preview.ts';

export async function serializeCollectionPage(dependencies: CardPresentation, page: CollectionPage) {
  const cards = await serializeOwnedCardDetails(dependencies, page.cards);
  const baseURL = dependencies.baseURL;

  return {
    cards,
    slots: page.slots,
    wishlist: page.wishlist.map(printing => serializeCollectionWishlistPreview(printing, baseURL)),
  };
}
