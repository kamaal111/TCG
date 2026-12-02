import { parseAccept } from 'hono/utils/accept';

const FALLBACK_NUMBER_LOCALE = 'en-US';
const QUALITY_WEIGHT = /^(?:0(?:\.\d{0,3})?|1(?:\.0{0,3})?)$/;

export function resolveNumberLocale(acceptLanguage: string | undefined): string {
  for (const { type, q, params } of parseAccept(acceptLanguage ?? '')) {
    const weight = params.q ?? params.Q;

    if (q <= 0 || type === '*' || (weight != null && !QUALITY_WEIGHT.test(weight))) {
      continue;
    }

    try {
      const [locale] = Intl.NumberFormat.supportedLocalesOf(type);

      if (locale != null) {
        return locale;
      }
    } catch (error) {
      if (!(error instanceof RangeError)) {
        throw error;
      }
    }
  }

  return FALLBACK_NUMBER_LOCALE;
}
