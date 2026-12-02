import { err, ok, type Result } from 'neverthrow';

import { ForexCollector, type ForexCollectionResult } from './collector.ts';
import { DISPLAY_TIME_ZONE_HEADER, resolveDisplayLocale, resolveDisplayTimeZone } from './display-locale.ts';
import { createDisplayFormatter, type ForexDisplayContext } from './display.ts';
import type { ForexError } from './errors.ts';
import { ExchangeRatesReadFailed, ExchangeRatesUnavailable, type ForexException } from './exceptions.ts';
import type { HonoContext } from '../context.ts';
import type { ForexSnapshot } from './schemas/responses.ts';

export class ForexService {
  private readonly c: HonoContext;
  private readonly collector: ForexCollector;

  constructor(c: HonoContext) {
    this.c = c;
    this.collector = new ForexCollector(this.repository, c.get('forexClient'));
  }

  private get repository() {
    return this.c.get('forexRepository');
  }

  async findLatestSnapshot(): Promise<Result<ForexSnapshot | undefined, ForexException>> {
    return (await this.repository.latestSnapshot()).mapErr(error => new ExchangeRatesReadFailed(this.c, error));
  }

  async displayContext(): Promise<Result<ForexDisplayContext, ForexException>> {
    return (await this.findLatestSnapshot()).map(snapshot => this.requestDisplayContext(snapshot));
  }

  displayContextWithoutRates(): ForexDisplayContext {
    return this.requestDisplayContext(undefined);
  }

  private requestDisplayContext(snapshot: ForexSnapshot | undefined): ForexDisplayContext {
    const currency = this.c.get('preferredCurrency');
    const locale = resolveDisplayLocale(this.c.req.header('Accept-Language'));
    const timeZone = resolveDisplayTimeZone(this.c.req.header(DISPLAY_TIME_ZONE_HEADER));
    this.c.header('Vary', 'Accept-Language', { append: true });
    this.c.header('Vary', DISPLAY_TIME_ZONE_HEADER, { append: true });

    return { currency, format: createDisplayFormatter(locale, timeZone), snapshot };
  }

  async latestSnapshot(): Promise<Result<ForexSnapshot, ForexException>> {
    const result = await this.findLatestSnapshot();

    if (result.isErr()) {
      return err(result.error);
    }

    const snapshot = result.value;

    if (snapshot == null) {
      return err(new ExchangeRatesUnavailable(this.c));
    }

    return ok(snapshot);
  }

  collectLatest(now: Date): Promise<Result<ForexCollectionResult, ForexError>> {
    return this.collector.collectLatest(now);
  }
}
