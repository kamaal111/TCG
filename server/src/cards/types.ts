import type { CardGame, CardCondition } from '@tcg/domain';

import type { CardListPageInfo } from './list-page.ts';
import type { CardTag } from './schemas/tags.ts';
import type { Currency } from '../forex/currencies.ts';

export * from '@tcg/domain';

export interface OwnedCard {
  id: string;
  importSourceId: string | null;
  collectionId?: string | null;
  allocationAdjustments?: number;
  userId: string;
  game: CardGame;
  name: string;
  setName: string;
  cardNumber: string;
  pricingCardId: string | null;
  pricingSource: string | null;
  illustrator?: string | null;
  rarity?: string | null;
  englishSearchAlias?: string | null;
  notes: string | null;
  createdAt: Date;
  updatedAt: Date;
}

export type CardIdentity = Pick<OwnedCard, 'game' | 'name' | 'setName' | 'cardNumber'>;

export type CatalogPrinting = CardIdentity &
  Pick<OwnedCard, 'illustrator'> & {
    pricingCardId: string;
    pricingSource: string;
  };

export interface PurchaseBatch {
  id: string;
  cardId: string;
  condition: CardCondition;
  quantity: number;
  purchasePrice: string | null;
  currency: Currency | null;
  automaticPriceDate: string | null;
}

export interface ConditionQuantity {
  condition: CardCondition;
  quantity: number;
}

export type CardWithPurchases = OwnedCard & { purchaseBatches: PurchaseBatch[]; tags?: CardTag[] };

export interface CardCollection extends CardListPageInfo {
  cards: CardWithPurchases[];
}

export interface SetOwnershipCard {
  pricingCardId: string | null;
  pricingSource: string | null;
  setName: string;
  cardNumber: string;
}
