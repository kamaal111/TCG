import { convertMoney } from './conversion.ts';
import type { Currency } from './currencies.ts';
import type { ForexSnapshot } from './schemas/responses.ts';
import type { ConditionPriceResponse, PricedCardResponse } from '../card-pricing/schemas/responses.ts';

export interface ForexDisplayContext {
  currency: Currency;
  locale: string;
  snapshot?: ForexSnapshot;
}

interface DisplayAmount {
  amount: number;
  currency: Currency;
}

export function displayPriceHeadline(
  headline: NonNullable<PricedCardResponse['headline']>,
  context: ForexDisplayContext,
) {
  const amount = convertDisplayAmount(headline.amount, headline.currency, context);

  return amount == null ? headline : { ...headline, amount, currency: context.currency };
}

function convertDisplayAmount(amount: number, source: Currency, context: ForexDisplayContext): number | undefined {
  if (source === context.currency) {
    return amount;
  }

  const converted = convertMoney(amount.toFixed(6), { source, target: context.currency, snapshot: context.snapshot });

  return converted != null ? Number(converted) : undefined;
}

export function formatDisplayPrice(
  price: DisplayAmount,
  locale: string,
  options: { maximum?: number; conversionUnavailable?: boolean },
): string {
  const { amount, currency } = price;
  const format = new Intl.NumberFormat(locale, { style: 'currency', currency });
  const minimum = format.format(amount);

  const text =
    options.maximum == null || options.maximum === amount ? minimum : `${minimum}–${format.format(options.maximum)}`;

  return options.conversionUnavailable ? `${text} (${currency})` : text;
}

export function displayPurchase(amount: string, source: Currency, context: ForexDisplayContext) {
  const converted = convertMoney(amount, { source, target: context.currency, snapshot: context.snapshot });

  return {
    amount: converted ?? amount,
    currency: converted != null ? context.currency : source,
    conversion_unavailable: converted == null,
  };
}

export function displayPricedCard(card: PricedCardResponse, context: ForexDisplayContext): PricedCardResponse {
  const convert = (amount: number, source: Currency) => convertDisplayAmount(amount, source, context);
  const headline = card.headline != null ? displayPriceHeadline(card.headline, context) : undefined;
  const headlineConversionUnavailable = headline != null && headline.currency !== context.currency;

  const displayQuote = <Quote extends Omit<ConditionPriceResponse, 'condition'>>(market: Quote) => {
    const low = market.low != null ? convert(market.low, market.currency) : undefined;
    const average = market.market != null ? convert(market.market, market.currency) : undefined;
    const change7d = market.trend_7d != null ? convert(market.trend_7d.price_change, market.currency) : undefined;
    const change30d = market.trend_30d != null ? convert(market.trend_30d.price_change, market.currency) : undefined;

    const unavailable = [
      [market.low, low],
      [market.market, average],
      [market.trend_7d?.price_change, change7d],
      [market.trend_30d?.price_change, change30d],
    ].some(([original, converted]) => original != null && converted == null);

    return {
      unavailable,
      quote: !unavailable
        ? {
            ...market,
            currency: context.currency,
            low,
            market: average,
            trend_7d:
              market.trend_7d != null && change7d != null ? { ...market.trend_7d, price_change: change7d } : undefined,
            trend_30d:
              market.trend_30d != null && change30d != null
                ? { ...market.trend_30d, price_change: change30d }
                : undefined,
          }
        : market,
    };
  };

  const market = card.market != null ? displayQuote(card.market) : undefined;
  const conditionPrices = card.condition_prices?.map(quote => displayQuote(quote).quote);

  const conditionValues = card.condition_values?.map(value => {
    const amount = convert(value.amount, value.currency);

    return amount == null
      ? { ...value, conversion_unavailable: true }
      : { ...value, amount, currency: context.currency };
  });

  return {
    ...card,
    display: {
      preferred_currency: context.currency,
      conversion_unavailable: headlineConversionUnavailable || market?.unavailable === true,
      headline,
      headline_text:
        headline != null
          ? formatDisplayPrice(headline, context.locale, { conversionUnavailable: headlineConversionUnavailable })
          : undefined,
      market: market?.quote,
      condition_prices: conditionPrices,
      condition_values: conditionValues,
      graded_prices: card.graded_prices?.map(quote => displayQuote(quote).quote),
    },
  };
}
