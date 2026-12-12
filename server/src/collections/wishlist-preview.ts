import type { CollectionWishlistPreview } from './types.ts';
import { proxyURLForOriginURL } from '../card-images/domain/keys.ts';

export function serializeCollectionWishlistPreview(row: CollectionWishlistPreview, baseURL: string) {
  return {
    key: row.key,
    name: row.name ?? '',
    image_url: row.origin != null ? proxyURLForOriginURL(row.origin, baseURL) : undefined,
    owned_in: row.ownedIn ?? undefined,
  };
}
