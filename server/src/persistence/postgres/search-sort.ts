import {
  caseWhen,
  cast,
  collate,
  compareRows,
  divideNumeric,
  jsonFirstMatch,
  jsonText,
  jsonType,
  jsonValue,
  lower,
  multiplyNumeric,
  nullValue,
  roundNumeric,
  toChar,
} from 'drizzle-extensions/postgres';
import { and, asc, desc, eq, gt, isNull, lt, or, type SQLWrapper } from 'drizzle-orm';
import type { AnyPgColumn } from 'drizzle-orm/pg-core';

import type { Database } from '../../db/index.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { exchangeRateUnits } from '../../forex/conversion.ts';
import type { ForexDisplayContext } from '../../forex/display.ts';
import { isDescendingSort, isPriceSort, type CardSearchSort, type SearchSort } from '../../schemas/search-sort.ts';

export function cachedMarketAmount(prices: SQLWrapper, display: ForexDisplayContext) {
  const conditionPrices = jsonValue(prices, 'conditionPrices');

  // Older cache entries store their near-mint quote in the top-level market field.
  const market = caseWhen(
    [
      {
        when: eq(jsonType(conditionPrices), 'array'),
        result: jsonFirstMatch(conditionPrices, '$[*] ? (@.condition == "near_mint")'),
      },
    ],
    jsonValue(prices, 'market'),
  );

  const { rates, target } = sortExchangeRates(display);
  const amount = jsonValue(market, 'market');
  const source = cast<string>(jsonText(cast(rates, 'jsonb'), jsonText(market, 'currency')), 'numeric');
  const roundedAmount = roundNumeric(cast<string>(amount, 'numeric'), 6);
  const converted = divideNumeric(multiplyNumeric(roundedAmount, cast<string>(target, 'numeric')), source);

  return caseWhen<string | null>([{ when: eq(jsonType(amount), 'number'), result: roundNumeric(converted, 6) }], null);
}

function sortExchangeRates({ currency, snapshot }: ForexDisplayContext) {
  const target = exchangeRateUnits(snapshot?.rates[currency]);

  // A quote in the display currency remains comparable without an exchange rate.
  if (target == null) {
    return { rates: JSON.stringify({ [currency]: '1' }), target: '1' };
  }

  const rates = Object.entries(snapshot?.rates ?? {}).flatMap(([source, rate]) => {
    const units = exchangeRateUnits(rate);

    return units != null ? [[source, units.toString()] as const] : [];
  });

  return { rates: JSON.stringify(Object.fromEntries(rates)), target: target.toString() };
}

export function latestCachedMarket(
  db: Pick<Database, 'select'>,
  identity: { source: SQLWrapper; game: SQLWrapper; pricingCardID: SQLWrapper },
  display: ForexDisplayContext,
) {
  // The cache index covers the printing identity and the newest pricing date.
  return db
    .select({
      pricingCardID: cardPrice.pricingCardId,
      amount: cachedMarketAmount(cardPrice.prices, display).as('market_amount'),
    })
    .from(cardPrice)
    .where(
      and(
        eq(cardPrice.pricingSource, identity.source),
        eq(cardPrice.game, identity.game),
        eq(cardPrice.pricingCardId, identity.pricingCardID),
      ),
    )
    .orderBy(desc(cardPrice.pricedOn))
    .limit(1)
    .as('sort_quote');
}

export function cardSearchSortKey(
  db: Pick<Database, 'select'>,
  sort: CardSearchSort | undefined,
  identity: { source: SQLWrapper; game: SQLWrapper; pricingCardID: SQLWrapper },
  name: SQLWrapper,
  display: ForexDisplayContext | undefined,
) {
  if (sort == null) {
    return { key: nullValue(), quote: undefined };
  }

  if (isPriceSort(sort)) {
    const quote = display != null ? latestCachedMarket(db, identity, display) : undefined;

    return { key: quote?.amount ?? nullValue(), quote };
  }

  return { key: collate(lower(name), 'C'), quote: undefined };
}

export function searchOrder(
  sort: SearchSort,
  key: SQLWrapper,
  id: SQLWrapper,
  cursor: { value: string | undefined; id: string } | undefined,
) {
  const descending = isDescendingSort(sort);
  const direction = descending ? desc : asc;
  const compare = descending ? lt : gt;
  const ordering = [asc(isNull(key)), direction(key), asc(id)];

  if (cursor == null) {
    return { ordering, after: undefined };
  }

  const afterID = gt(id, cursor.id);

  if (cursor.value == null) {
    // Once a page reaches unpriced rows, continue by ID within that group.
    return { ordering, after: and(isNull(key), afterID) };
  }

  const value = cursor.value;

  return {
    ordering,
    after: or(compare(key, value), and(eq(key, value), afterID), isNull(key)),
  };
}

export function cursorTimestamp(timestamp: AnyPgColumn<{ notNull: true }>) {
  // PostgreSQL timestamps retain microseconds that JavaScript Dates would discard.
  return toChar(timestamp, 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"');
}

export function descendingPageAfter(timestamp: SQLWrapper, id: SQLWrapper, cursor: { timestamp: string; id: string }) {
  // PostgreSQL can seek directly into the composite timestamp and ID index.
  return compareRows([timestamp, id], '<', [cast<string>(cursor.timestamp, 'timestamp'), cursor.id]);
}
