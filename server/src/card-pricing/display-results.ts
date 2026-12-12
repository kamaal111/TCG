import { compactMap } from '@kamaalio/kamaal/arrays';

import type { WishlistRepository } from '../wishlist/repository.ts';
import type { PricedCardResponse } from './schemas/responses.ts';
import type { Currency } from '../forex/currencies.ts';
import {
  displayPriceHeadline,
  displayPricedCard,
  formatDisplayPrice,
  type ForexDisplayContext,
} from '../forex/display.ts';

export async function displayPricingResults(
  wishlist: Pick<WishlistRepository, 'savedPrintingKeys'>,
  matches: readonly PricedCardResponse[],
  display: ForexDisplayContext,
) {
  const keys = compactMap(matches, card => card.printing_key);
  const savedKeys = await wishlist.savedPrintingKeys(keys);

  return matches.map(card => ({
    ...displayPricedCard(card, display),
    is_wishlisted: card.printing_key != null && savedKeys.has(card.printing_key),
  }));
}

export function displayVariantPriceRanges(
  entries: readonly PricedCardResponse[],
  completeVariants: readonly PricedCardResponse[],
  display: ForexDisplayContext,
): PricedCardResponse[] {
  const ranges = new Map<string, Map<Currency, { minimum: number; maximum: number }>>();

  for (const variant of completeVariants) {
    if (variant.variant_group_key == null || variant.headline == null) {
      continue;
    }

    const headline = displayPriceHeadline(variant.headline, display);
    const key = variant.variant_group_key;
    const byCurrency = ranges.get(key) ?? new Map();
    const range = byCurrency.get(headline.currency);
    const amount = headline.amount;
    byCurrency.set(headline.currency, {
      minimum: Math.min(range?.minimum ?? amount, amount),
      maximum: Math.max(range?.maximum ?? amount, amount),
    });
    ranges.set(key, byCurrency);
  }

  const headlines = new Map<string, string>();

  for (const [key, byCurrency] of ranges) {
    const currency = byCurrency.has(display.currency) ? display.currency : byCurrency.keys().next().value;
    const range = currency != null ? byCurrency.get(currency) : undefined;

    if (currency == null || range == null) {
      continue;
    }

    headlines.set(
      key,
      formatDisplayPrice({ amount: range.minimum, currency }, display.format, {
        maximum: range.maximum,
        conversionUnavailable: currency !== display.currency,
      }),
    );
  }

  return entries.map(card => {
    if (card.variant_group_key == null || card.display == null) {
      return card;
    }

    const headlineText = headlines.get(card.variant_group_key);

    if (headlineText == null) {
      return card;
    }

    return { ...card, display: { ...card.display, headline_text: headlineText } };
  });
}
