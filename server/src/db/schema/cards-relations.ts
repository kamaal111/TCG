import { defineRelationsPart } from 'drizzle-orm';

import { user } from './better-auth.ts';
import { cardPrice } from './card-pricing.ts';
import {
  binderPage,
  collectionSlot,
  card,
  cardCollection,
  cardConditionQuantity,
  cardMetadata,
  cardPurchaseBatch,
  cardTag,
  cardTagAssignment,
} from './cards.ts';

export const cardsRelations = defineRelationsPart(
  {
    user,
    card,
    cardMetadata,
    cardConditionQuantity,
    cardPurchaseBatch,
    cardTag,
    cardTagAssignment,
    cardPrice,
    cardCollection,
    binderPage,
    collectionSlot,
  },
  r => ({
    card: {
      cachedPrices: r.many.cardPrice({
        from: [r.card.pricingSource, r.card.game, r.card.pricingCardId],
        to: [r.cardPrice.pricingSource, r.cardPrice.game, r.cardPrice.pricingCardId],
      }),
      metadata: r.one.cardMetadata({
        from: [r.card.pricingSource, r.card.game, r.card.pricingCardId],
        to: [r.cardMetadata.pricingSource, r.cardMetadata.game, r.cardMetadata.pricingCardId],
      }),
      tags: r.many.cardTag({
        from: r.card.id.through(r.cardTagAssignment.cardId),
        to: r.cardTag.id.through(r.cardTagAssignment.tagId),
      }),
      user: r.one.user({ from: r.card.userId, to: r.user.id }),
      purchaseBatches: r.many.cardPurchaseBatch({ from: r.card.id, to: r.cardPurchaseBatch.cardId }),
      quantities: r.many.cardConditionQuantity({
        from: r.card.id,
        to: r.cardConditionQuantity.cardId,
      }),
    },
    cardCollection: {
      pages: r.many.binderPage({ from: r.cardCollection.id, to: r.binderPage.collectionId }),
    },
    binderPage: {
      slots: r.many.collectionSlot({ from: r.binderPage.id, to: r.collectionSlot.pageId }),
    },
    collectionSlot: {
      card: r.one.card({ from: r.collectionSlot.cardId, to: r.card.id }),
    },
    cardMetadata: {},
    cardTag: {},
    cardTagAssignment: {},
    cardPurchaseBatch: {
      card: r.one.card({ from: r.cardPurchaseBatch.cardId, to: r.card.id }),
    },
    cardConditionQuantity: {
      card: r.one.card({ from: r.cardConditionQuantity.cardId, to: r.card.id }),
    },
  }),
);
