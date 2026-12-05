import { convertMoney } from './conversion.ts';
import type { Currency } from './currencies.ts';
import type { ForexSnapshot } from './schemas/responses.ts';
import type { ConditionPriceResponse, PricedCardResponse } from '../card-pricing/schemas/responses.ts';

export interface ForexDisplayContext {
  currency: Currency;
  format: ReturnType<typeof createDisplayFormatter>;
  snapshot?: ForexSnapshot;
}

interface DisplayAmount {
  amount: number | string;
  currency: Currency;
}

interface CurrencyFormatter {
  // Node's Intl formatter accepts decimal strings without a binary floating-point conversion.
  format(value: number | string): string;
}

export function createDisplayFormatter(locale: string, timeZone: string) {
  const currencyFormats = new Map<Currency, CurrencyFormatter>();
  const pricingDay = new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' });
  const fetchTime = new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeStyle: 'short', timeZone });

  const price = ({ amount, currency }: DisplayAmount) => {
    let format = currencyFormats.get(currency);

    if (format == null) {
      format = new Intl.NumberFormat(locale, { style: 'currency', currency });
      currencyFormats.set(currency, format);
    }

    return format.format(amount);
  };

  return {
    price,
    pricingDay: (value: string) => pricingDay.format(new Date(value)),
    fetchTime: (value: string) => fetchTime.format(new Date(value)),
  };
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
  format: ForexDisplayContext['format'],
  options: { maximum?: number; conversionUnavailable?: boolean },
): string {
  const { amount, currency } = price;
  const minimum = format.price(price);

  const text =
    options.maximum == null || options.maximum === amount
      ? minimum
      : `${minimum}–${format.price({ amount: options.maximum, currency })}`;

  return options.conversionUnavailable ? `${text} (${currency})` : text;
}

export function displayPurchase(amount: string, source: Currency, context: ForexDisplayContext) {
  const converted = convertMoney(amount, { source, target: context.currency, snapshot: context.snapshot });
  const displayedAmount = converted ?? amount;
  const currency = converted != null ? context.currency : source;

  return {
    amount: displayedAmount,
    currency,
    amount_text: context.format.price({ amount: displayedAmount, currency }),
    conversion_unavailable: converted == null,
  };
}

export function displayPricedCard(card: PricedCardResponse, context: ForexDisplayContext): PricedCardResponse {
  if (card.priced_on == null || card.fetched_at == null) {
    return card;
  }

  const convert = (amount: number, source: Currency) => convertDisplayAmount(amount, source, context);
  const headline = card.headline != null ? displayPriceHeadline(card.headline, context) : undefined;
  const headlineConversionUnavailable = headline != null && headline.currency !== context.currency;

  const convertQuote = <Quote extends Omit<ConditionPriceResponse, 'condition'>>(market: Quote) => {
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

  const displayQuote = <Quote extends Omit<ConditionPriceResponse, 'condition'>>(market: Quote) => {
    const { unavailable, quote } = convertQuote(market);
    const priceText = (amount: number) => context.format.price({ amount, currency: quote.currency });

    const displayMovement = (movement: ConditionPriceResponse['trend_7d']) => {
      return movement != null ? { ...movement, price_change_text: priceText(movement.price_change) } : undefined;
    };

    return {
      unavailable,
      quote: {
        ...quote,
        low_text: quote.low != null ? priceText(quote.low) : undefined,
        market_text: quote.market != null ? priceText(quote.market) : undefined,
        trend_7d: displayMovement(quote.trend_7d),
        trend_30d: displayMovement(quote.trend_30d),
      },
    };
  };

  const market = card.market != null ? displayQuote(card.market) : undefined;
  const conditionPrices = card.condition_prices?.map(quote => displayQuote(quote).quote);

  const conditionValues = card.condition_values?.map(value => {
    const amount = convert(value.amount, value.currency);

    const displayedValue =
      amount != null ? { ...value, amount, currency: context.currency } : { ...value, conversion_unavailable: true };

    return { ...displayedValue, amount_text: context.format.price(displayedValue) };
  });

  return {
    ...card,
    display: {
      preferred_currency: context.currency,
      conversion_unavailable: headlineConversionUnavailable || market?.unavailable === true,
      headline: headline != null ? { ...headline, amount_text: context.format.price(headline) } : undefined,
      priced_on_text: context.format.pricingDay(card.priced_on),
      fetched_at_text: context.format.fetchTime(card.fetched_at),
      headline_text:
        headline != null
          ? formatDisplayPrice(headline, context.format, { conversionUnavailable: headlineConversionUnavailable })
          : undefined,
      market: market?.quote,
      condition_prices: conditionPrices,
      condition_values: conditionValues,
      graded_prices: card.graded_prices?.map(quote => displayQuote(quote).quote),
    },
  };
}
