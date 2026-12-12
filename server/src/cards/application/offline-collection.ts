import { compactMap } from '@kamaalio/kamaal/arrays';
import { sha256Hex } from '@tcg/crypto/sha256';
import type { z } from 'zod';

import type { CardCatalog } from '../../card-pricing/catalog.ts';
import { resolvePrintingLanguages } from '../../card-pricing/printing-languages.ts';
import { catalogPrintingId, savedPrintingKey } from '../../card-pricing/printing-reference.ts';
import { OWNED_CARD_PRICE_STATUSES } from '../../card-pricing/schemas/responses.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { serializeOwnedCardPrice, serializePricedCard } from '../../card-pricing/utils/pricing.ts';
import type { Collection } from '../../collections/schemas/responses.ts';
import { serializeCollectionWishlistPreview } from '../../collections/wishlist-preview.ts';
import type { ForexService } from '../../forex/service.ts';
import { OFFLINE_RECORD_KIND_MAP } from '../constants.ts';
import type { OfflineCollectionRepository } from '../offline-collection-repository.ts';
import type { OfflineCollectionIDs } from '../offline-collection-repository.ts';
import type { ManifestSchema } from '../schemas/offline-collection.ts';
import type { CardWithPriceResponse } from '../schemas/responses.ts';
import { ownedCardContentHash, serializeCardWithPrice } from '../utils/cards.ts';

export function hashOfflineRecord(value: CardWithPriceResponse | Collection | z.infer<typeof ManifestSchema>) {
  return sha256Hex(JSON.stringify(value));
}

export interface OfflineRead {
  offlineCollectionRepository: Pick<OfflineCollectionRepository, 'read'>;
  forexService: Pick<ForexService, 'displayContext' | 'displayContextWithoutRates'>;
  cardCatalog?: CardCatalog;
  baseURL: string;
}

export async function readOfflineRecords(dependencies: OfflineRead, ids: OfflineCollectionIDs | undefined) {
  const [snapshot, display] = await Promise.all([
    dependencies.offlineCollectionRepository.read(ids),
    dependencies.forexService.displayContext(),
  ]);

  const presentation = display.isOk() ? display.value : dependencies.forexService.displayContextWithoutRates();
  const catalog = dependencies.cardCatalog;

  const pokemonReferences = snapshot.cards.filter(({ owned }) => owned.game === CARD_GAME_MAP.POKEMON);
  const pricingIds = new Set(compactMap(pokemonReferences, ({ owned }) => catalogPrintingId(catalog, owned)));
  const identifiers = catalog?.searchIdentifiers(CARD_GAME_MAP.POKEMON, [...pricingIds]);

  const languages = resolvePrintingLanguages(
    catalog,
    snapshot.cards.map(({ owned }) => owned),
  );

  const cards = snapshot.cards.map(({ owned, price }) => {
    const cached = price != null ? serializePricedCard(owned.game, price, dependencies.baseURL) : undefined;

    const priceFields =
      cached != null
        ? serializeOwnedCardPrice(owned.id, cached)
        : ({ card_id: owned.id, status: OWNED_CARD_PRICE_STATUSES.UNAVAILABLE } as const);

    const pricingId = owned.game === CARD_GAME_MAP.POKEMON ? catalogPrintingId(catalog, owned) : undefined;
    const searchIdentifiers = pricingId != null ? identifiers?.get(pricingId) : undefined;

    return {
      ...serializeCardWithPrice(owned, priceFields, presentation),
      search_identifiers: searchIdentifiers,
      language: languages.get(savedPrintingKey(owned) ?? ''),
    };
  });

  const cardContentHashes = new Map(
    snapshot.cards.map(({ owned }) => {
      return [owned.id, ownedCardContentHash(owned, languages.get(savedPrintingKey(owned) ?? ''))];
    }),
  );

  const baseURL = dependencies.baseURL;
  const wishlist = new Map(snapshot.wishlist.map(row => [row.key, serializeCollectionWishlistPreview(row, baseURL)]));

  const collections = snapshot.collections.map(collection => {
    const keys = new Set(collection.pages.flatMap(page => compactMap(page.slots, slot => slot.wishlist_printing_key)));
    const previews = compactMap([...keys], key => wishlist.get(key));

    return { ...collection, wishlist_previews: previews.length > 0 ? previews : undefined };
  });

  return { cards, collections, cardContentHashes };
}

export function offlineEntriesFor(records: Awaited<ReturnType<typeof readOfflineRecords>>) {
  return [
    ...records.cards.map(card => ({
      kind: OFFLINE_RECORD_KIND_MAP.CARD,
      id: card.id,
      hash: hashOfflineRecord(card),
      // Browse-cached cards don't carry the offline search metadata.
      content_hash: card.search_identifiers == null ? records.cardContentHashes.get(card.id) : undefined,
    })),
    ...records.collections.map(collection => ({
      kind: OFFLINE_RECORD_KIND_MAP.COLLECTION,
      id: collection.id,
      layout_revision: collection.revision,
      hash: hashOfflineRecord(collection),
    })),
  ].sort((left, right) => left.kind.localeCompare(right.kind) || left.id.localeCompare(right.id));
}
