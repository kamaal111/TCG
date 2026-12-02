import { compactMap } from '@kamaalio/kamaal/arrays';

import type { HonoContext } from '../context.ts';
import type { PricedCardResponse } from './schemas/responses.ts';
import { CARD_GAME_MAP } from './types.ts';
import type { Currency } from '../forex/currencies.ts';
import {
  displayPriceHeadline,
  displayPricedCard,
  formatDisplayPrice,
  type ForexDisplayContext,
} from '../forex/display.ts';
import { normalizeCardNumber } from './utils/query.ts';

export async function displayPricingResults(
  c: HonoContext,
  matches: readonly PricedCardResponse[],
  display: ForexDisplayContext,
) {
  const keys = compactMap(matches, card => card.printing_key);
  const savedKeys = await c.get('wishlistRepository').savedPrintingKeys(keys);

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
    if (variant.game !== CARD_GAME_MAP.ONE_PIECE || variant.headline == null) {
      continue;
    }

    const headline = displayPriceHeadline(variant.headline, display);
    const number = normalizeCardNumber(variant.card_number);
    const byCurrency = ranges.get(number) ?? new Map();
    const range = byCurrency.get(headline.currency);
    const amount = headline.amount;
    byCurrency.set(headline.currency, {
      minimum: Math.min(range?.minimum ?? amount, amount),
      maximum: Math.max(range?.maximum ?? amount, amount),
    });
    ranges.set(number, byCurrency);
  }

  const headlines = new Map<string, string>();

  for (const [number, byCurrency] of ranges) {
    const currency = byCurrency.has(display.currency) ? display.currency : byCurrency.keys().next().value;
    const range = currency != null ? byCurrency.get(currency) : undefined;

    if (currency == null || range == null) {
      continue;
    }

    headlines.set(
      number,
      formatDisplayPrice({ amount: range.minimum, currency }, display.locale, {
        maximum: range.maximum,
        conversionUnavailable: currency !== display.currency,
      }),
    );
  }

  return entries.map(card => {
    if (card.game !== CARD_GAME_MAP.ONE_PIECE || card.display == null) {
      return card;
    }

    const headlineText = headlines.get(normalizeCardNumber(card.card_number));

    if (headlineText == null) {
      return card;
    }

    return { ...card, display: { ...card.display, headline_text: headlineText } };
  });
}
