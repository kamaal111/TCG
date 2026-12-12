import type { ExceptionContext } from '@tcg/http/exceptions';
import { err, ok, type Result } from 'neverthrow';

import type { ForexClient } from './client.ts';
import { ForexCollector, type ForexCollectionResult } from './collector.ts';
import type { Currency } from './currencies.ts';
import { resolveDisplayLocale, resolveDisplayTimeZone } from './display-locale.ts';
import { createDisplayFormatter, type ForexDisplayContext } from './display.ts';
import type { ForexError } from './errors.ts';
import { ExchangeRatesReadFailed, ExchangeRatesUnavailable, type ForexException } from './exceptions.ts';
import type { ForexRepository } from './repository.ts';
import type { ForexSnapshot } from './schemas/responses.ts';

export interface ForexServiceDependencies {
  exception: ExceptionContext;
  forexRepository: ForexRepository;
  forexClient: ForexClient;
  displayPreferences: () => { currency: Currency; language?: string; timeZone?: string };
}

export class ForexService {
  private readonly dependencies: ForexServiceDependencies;
  private readonly collector: ForexCollector;

  constructor(c: ForexServiceDependencies) {
    this.dependencies = c;
    this.collector = new ForexCollector(this.repository, c.forexClient);
  }

  private get repository() {
    return this.dependencies.forexRepository;
  }

  async findLatestSnapshot(): Promise<Result<ForexSnapshot | undefined, ForexException>> {
    return (await this.repository.latestSnapshot()).mapErr(
      error => new ExchangeRatesReadFailed(this.dependencies.exception, error),
    );
  }

  async displayContext(): Promise<Result<ForexDisplayContext, ForexException>> {
    return (await this.findLatestSnapshot()).map(snapshot => this.requestDisplayContext(snapshot));
  }

  displayContextWithoutRates(): ForexDisplayContext {
    return this.requestDisplayContext(undefined);
  }

  private requestDisplayContext(snapshot: ForexSnapshot | undefined): ForexDisplayContext {
    const { currency, language, timeZone: zone } = this.dependencies.displayPreferences();
    const locale = resolveDisplayLocale(language);
    const timeZone = resolveDisplayTimeZone(zone);

    return { currency, format: createDisplayFormatter(locale, timeZone), snapshot };
  }

  async latestSnapshot(): Promise<Result<ForexSnapshot, ForexException>> {
    const result = await this.findLatestSnapshot();

    if (result.isErr()) {
      return err(result.error);
    }

    const snapshot = result.value;

    if (snapshot == null) {
      return err(new ExchangeRatesUnavailable(this.dependencies.exception));
    }

    return ok(snapshot);
  }

  collectLatest(now: Date): Promise<Result<ForexCollectionResult, ForexError>> {
    return this.collector.collectLatest(now);
  }
}
