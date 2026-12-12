import { err, ok } from 'neverthrow';
import { z } from 'zod';

import { CardPageSchema, TCGGraphCardSchema } from './schemas.ts';
import { TCGGRAPH_ERROR_REASONS, type TCGGraphGame, type TCGGraphResult } from './types.ts';

const DEFAULT_TIMEOUT_MS = 8000;
const CATALOG_PAGE_SIZE = 100;
const CARD_RESPONSE = z.object({ data: TCGGraphCardSchema });

interface TCGGraphClientOptions {
  readonly apiKey?: string;
  readonly requestTimeoutMs?: number;
  readonly transport?: typeof fetch;
}

function invalidResponse() {
  return err({
    reason: TCGGRAPH_ERROR_REASONS.INVALID_RESPONSE,
    message: 'Invalid TCGGraph response',
    isRetryable: false,
  });
}

export class TCGGraphClient {
  private readonly apiKey: string | undefined;
  private readonly transport: typeof fetch;
  private readonly requestTimeoutMs: number;

  constructor(options: TCGGraphClientOptions) {
    this.apiKey = options.apiKey;
    this.transport = options.transport ?? fetch;
    this.requestTimeoutMs = options.requestTimeoutMs ?? DEFAULT_TIMEOUT_MS;
  }

  async getCardById(game: TCGGraphGame, id: string) {
    const result = await this.request(`cards/${encodeURIComponent(id)}`, CARD_RESPONSE);

    if (result.isErr() || result.value == null) {
      return result.isErr() ? err(result.error) : ok(null);
    }

    const card = result.value.data;

    return card.id === id && card.game === game ? ok(card) : invalidResponse();
  }

  async listCards(game: TCGGraphGame, language: string, page: number) {
    const query = new URLSearchParams({ game, language, page: String(page), limit: String(CATALOG_PAGE_SIZE) });

    return this.request(`cards?${query}`, CardPageSchema);
  }

  private async request<T>(path: string, schema: z.ZodType<T>): Promise<TCGGraphResult<T | null>> {
    if (!this.apiKey) {
      return err({
        reason: TCGGRAPH_ERROR_REASONS.MISSING_CREDENTIALS,
        message: 'TCGGraph credentials missing',
        isRetryable: false,
      });
    }

    let response: Response;

    try {
      response = await this.transport(`https://api.tcggraph.com/v1/${path}`, {
        headers: { Authorization: `Bearer ${this.apiKey}` },
        signal: AbortSignal.timeout(this.requestTimeoutMs),
        redirect: 'error',
      });
    } catch (cause) {
      const timedOut = cause instanceof DOMException && cause.name === 'TimeoutError';

      return err({
        reason: timedOut ? TCGGRAPH_ERROR_REASONS.REQUEST_TIMEOUT : TCGGRAPH_ERROR_REASONS.NETWORK_ERROR,
        message: 'TCGGraph request failed',
        isRetryable: true,
      });
    }

    if (response.status === 404) {
      return ok(null);
    }

    if (!response.ok) {
      return err({
        reason: TCGGRAPH_ERROR_REASONS.HTTP_ERROR,
        message: 'TCGGraph returned an error',
        statusCode: response.status,
        isRetryable: response.status === 429 || response.status >= 500,
      });
    }

    const result = schema.safeParse(await response.json().catch(() => undefined));

    return result.success ? ok(result.data) : invalidResponse();
  }
}
