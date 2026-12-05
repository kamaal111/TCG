import type { CardsPaginationQuery, CardGame } from './schemas/params.ts';
import type { ImportCard, UpdateCard } from './schemas/payloads.ts';
import type { DeleteCardsResponse, ImportCardsResponse } from './schemas/responses.ts';
import type { CardTag, CardTagSelection, CardTagsQuery, NewCardTag } from './schemas/tags.ts';
import type { CardWithPurchases, CardCollection, CatalogPrinting, ConditionQuantity } from './types.ts';
import type { OwnedCardPriceResponse } from '../card-pricing/schemas/responses.ts';
import type { ForexDisplayContext } from '../forex/display.ts';

export type { CardWithPurchases } from './types.ts';

export type ResolvedCSVCard = Omit<
  ImportCard,
  'game' | 'name' | 'set_name' | 'card_number' | 'collection_id' | 'tags'
> & {
  printing: CatalogPrinting;
  sourceIndex: number;
};

export interface SetOwnershipCard {
  pricingCardId: string | null;
  pricingSource: string | null;
  setName: string;
  cardNumber: string;
}

/** Each mutation is atomic; collection pages and set choices share a snapshot. */
export interface CardRepository {
  listTags(query: CardTagsQuery): Promise<{ entries: CardTag[]; next_cursor: string | null }>;
  updateTag(tagId: string, values: NewCardTag): Promise<CardTag | undefined>;
  listSetOwnership(game: CardGame): Promise<SetOwnershipCard[]>;
  listCatalogPrintingOwnership(
    game: CardGame,
    pricingIds: readonly string[],
  ): Promise<Map<string, ConditionQuantity[]>>;
  listPrintingOwnership(pricedCardIds: readonly string[]): Promise<Map<string, ConditionQuantity[]>>;
  listCollection(
    options: CardsPaginationQuery & {
      game?: CardGame;
      setNames: string[];
      illustrators: string[];
      rarities?: string[];
      collection_id?: string;
      query?: string;
      catalogMatches?: Readonly<{ pricingIds: readonly string[]; qualifier: string }>;
      tag_id?: string;
      include_filter_options?: boolean;
      backfillEnglishAliases?: boolean;
      sort?: string;
      sortDisplay?: ForexDisplayContext;
    },
  ): Promise<CardCollection>;
  get(cardId: string): Promise<CardWithPurchases | undefined>;
  getMany(cardIds: string[]): Promise<CardWithPurchases[]>;
  getArtworkOrigins(cardIds: string[]): Promise<{ id: string; origin?: string }[]>;
  create(values: UpdateCard, printing: CatalogPrinting, automaticPlacement?: boolean): Promise<CardWithPurchases>;
  update(cardId: string, values: UpdateCard): Promise<CardWithPurchases | undefined>;
  replaceTags(cardId: string, selections: readonly CardTagSelection[]): Promise<CardWithPurchases | undefined>;
  importCards(inputs: ResolvedCSVCard[]): Promise<ImportCardsResponse>;
  backfillPurchasePrices(cards: CardWithPurchases[], prices: readonly OwnedCardPriceResponse[]): Promise<void>;
  delete(cardIds: string[]): Promise<DeleteCardsResponse>;
}
