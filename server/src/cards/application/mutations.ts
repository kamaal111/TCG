import { zip } from '@kamaalio/kamaal/arrays';
import type { z } from 'zod';

import type { CardPricingService } from '../../card-pricing/service.ts';
import type { ForexService } from '../../forex/service.ts';
import { isNonEmpty } from '../../utils/type-utils.ts';
import { InvalidCatalogPrinting } from '../exceptions.ts';
import type { CardRepository, ResolvedCSVCard } from '../repository.ts';
import type { CreateCardSchema, ImportCardsSchema, UpdateCard } from '../schemas/payloads.ts';
import { serializeCardWithPrice, serializeOwnedPriceUpdate } from '../utils/cards.ts';

type Writes = Pick<CardRepository, 'create' | 'update' | 'getMany' | 'backfillPurchasePrices' | 'importCards'>;

type Pricing = Pick<CardPricingService, 'catalogPrintings' | 'priceOwnedCards'>;

export class CardMutations {
  private readonly repository: Writes;
  private readonly pricing: Pricing;
  private readonly forex: Pick<ForexService, 'displayContext'>;

  constructor(repository: Writes, pricing: Pricing, forex: Pick<ForexService, 'displayContext'>) {
    this.repository = repository;
    this.pricing = pricing;
    this.forex = forex;
  }

  async create(payload: z.infer<typeof CreateCardSchema>) {
    const { priced_card_id, automatic_placement, ...values } = payload;
    const printings = await this.pricing.catalogPrintings([priced_card_id]);
    const printing = printings.get(priced_card_id.toLowerCase());

    if (printing == null) {
      throw new InvalidCatalogPrinting([['priced_card_id']], 'create');
    }

    const [createdCard, display] = await Promise.all([
      this.repository.create(values, printing, automatic_placement),
      this.forex.displayContext(),
    ]);

    if (display.isErr()) {
      throw display.error;
    }

    const [price] = await this.pricing.priceOwnedCards([createdCard], {});

    await this.repository.backfillPurchasePrices([createdCard], [price]);

    const response = serializeCardWithPrice(createdCard, price, display.value);

    return { response, display: display.value };
  }

  async update(cardId: string, values: UpdateCard) {
    const [updatedCard, display] = await Promise.all([
      this.repository.update(cardId, values),
      this.forex.displayContext(),
    ]);

    if (updatedCard == null) {
      return undefined;
    }

    if (display.isErr()) {
      throw display.error;
    }

    const [price] = await this.pricing.priceOwnedCards([updatedCard], { allowUnavailable: true });

    await this.repository.backfillPurchasePrices([updatedCard], [price]);

    const response = serializeCardWithPrice(updatedCard, price, display.value);

    return { response, display: display.value };
  }

  async refreshPrices(card_ids: string[]) {
    const repository = this.repository;
    const cards = await repository.getMany(card_ids);

    if (!isNonEmpty(cards)) {
      return undefined;
    }

    const display = await this.forex.displayContext();

    if (display.isErr()) {
      throw display.error;
    }

    const prices = await this.pricing.priceOwnedCards(cards, { allowUnavailable: true });
    await repository.backfillPurchasePrices(cards, prices);

    const updates = zip([...cards], [...prices], true).map(([card, price]) => {
      return serializeOwnedPriceUpdate(card, price, display.value);
    });

    return { updates, display: display.value };
  }

  async importCards(cards: z.infer<typeof ImportCardsSchema>['cards']) {
    const printings = await this.pricing.catalogPrintings(cards.map(card => card.priced_card_id));
    const resolved: ResolvedCSVCard[] = [];
    const missing: (string | number)[][] = [];

    for (const [sourceIndex, { priced_card_id, ...values }] of cards.entries()) {
      const printing = printings.get(priced_card_id.toLowerCase());

      if (printing == null) {
        missing.push(['cards', sourceIndex, 'priced_card_id']);
      } else {
        resolved.push({ ...values, printing, sourceIndex });
      }
    }

    if (missing.length > 0) {
      throw new InvalidCatalogPrinting(missing, 'import');
    }

    return this.repository.importCards(resolved);
  }
}
