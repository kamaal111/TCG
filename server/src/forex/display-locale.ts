import { parseAccept } from 'hono/utils/accept';

const FALLBACK_NUMBER_LOCALE = 'en-US';
const QUALITY_WEIGHT = /^(?:0(?:\.\d{0,3})?|1(?:\.0{0,3})?)$/;

export const DISPLAY_TIME_ZONE_HEADER = 'TCG-Time-Zone';

export function resolveDisplayLocale(acceptLanguage: string | undefined): string {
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

export function resolveDisplayTimeZone(header: string | undefined): string {
  const timeZone = header?.trim();

  if (timeZone != null && /^[a-z]/i.test(timeZone)) {
    try {
      return new Intl.DateTimeFormat(FALLBACK_NUMBER_LOCALE, { timeZone }).resolvedOptions().timeZone;
    } catch (error) {
      if (!(error instanceof RangeError)) {
        throw error;
      }
    }
  }

  return 'UTC';
}
