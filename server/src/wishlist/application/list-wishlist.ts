import { compactMap } from '@kamaalio/kamaal/arrays';
import { ok } from 'neverthrow';

import type { CardCatalog } from '../../card-pricing/catalog.ts';
import { cardLanguageFilter } from '../../card-pricing/languages.ts';
import { printingLanguageFilter, resolvePrintingLanguages } from '../../card-pricing/printing-languages.ts';
import type { CardPricingService } from '../../card-pricing/service.ts';
import { displayPricedCard } from '../../forex/display.ts';
import type { ForexDisplayContext } from '../../forex/display.ts';
import type { ForexService } from '../../forex/service.ts';
import type { WishlistRepository } from '../repository.ts';
import type { WishlistQuery } from '../schemas/params.ts';

interface WishlistRead {
  repository: Pick<WishlistRepository, 'list'>;
  catalog?: CardCatalog;
  pricing: Pick<CardPricingService, 'priceWishlistEntries'>;
  forex: Pick<ForexService, 'displayContext'>;
  baseURL: string;
}

export async function listWishlist(
  query: WishlistQuery,
  sortDisplay: ForexDisplayContext | undefined,
  { repository, catalog, pricing, forex, baseURL }: WishlistRead,
) {
  const languageFilter = printingLanguageFilter(catalog, cardLanguageFilter(query.game, query.languages));

  const { entries, ...pageInfo } = await repository.list(query, baseURL, sortDisplay, languageFilter);

  const languages = resolvePrintingLanguages(
    catalog,
    compactMap(entries, entry => entry.pricingIdentity),
  );

  const savedEntries = entries.map(entry => ({
    ...entry,
    card: { ...entry.card, language: languages.get(entry.card.printing_key) },
  }));

  const prices = await pricing.priceWishlistEntries(savedEntries, sortDisplay != null);

  if (prices.size === 0) {
    return { entries: savedEntries.map(({ card }) => card), pageInfo, display: undefined };
  }

  const display = sortDisplay == null ? await forex.displayContext() : ok(sortDisplay);

  if (display.isErr()) {
    throw display.error;
  }

  const displayedEntries = savedEntries.map(({ card }) => {
    const price = prices.get(card.printing_key);

    if (price == null) {
      return card;
    }

    return displayPricedCard(
      {
        ...card,
        english_search_alias: card.english_search_alias ?? price.english_search_alias,
        headline: price.headline,
        market: price.market,
        condition_prices: price.condition_prices,
        condition_values: price.condition_values,
        graded_prices: price.graded_prices,
        priced_on: price.priced_on,
        fetched_at: price.fetched_at,
      },
      display.value,
    );
  });

  return { entries: displayedEntries, pageInfo, display: display.value };
}
