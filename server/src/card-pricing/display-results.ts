import { compactMap } from '@kamaalio/kamaal/arrays';

import type { HonoContext } from '../context.ts';
import type { PricedCardResponse } from './schemas/responses.ts';
import { displayPricedCard, type ForexDisplayContext } from '../forex/display.ts';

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
