import { PayloadTooLarge, RequestTimeout } from '@tcg/http/exceptions';
import { err, ok, type Result } from 'neverthrow';

import { DEFAULT_IMAGE_POLICY } from '../config.ts';
import { readBoundedBody } from '../request-body.ts';
import { isAllowedCardImageOrigin } from './domain/origin-url.ts';

const ALLOWED_CONTENT_TYPES = new Set(['image/png', 'image/jpeg', 'image/webp', 'image/avif', 'image/gif']);

export const CARD_IMAGE_ORIGIN_ERROR_REASONS = {
  HTTP_ERROR: 'http_error',
  INVALID_CONTENT_LENGTH: 'invalid_content_length',
  INVALID_CONTENT_TYPE: 'invalid_content_type',
  INVALID_ORIGIN: 'invalid_origin',
  NETWORK_ERROR: 'network_error',
  REQUEST_TIMEOUT: 'request_timeout',
} as const;

type CardImageOriginErrorReason =
  (typeof CARD_IMAGE_ORIGIN_ERROR_REASONS)[keyof typeof CARD_IMAGE_ORIGIN_ERROR_REASONS];

interface CardImageOriginError {
  reason: CardImageOriginErrorReason;
  message: string;
  statusCode?: number;
  isRetryable: boolean;
}

interface OriginImage {
  body: Uint8Array;
  contentType: string;
}

export type CardImageOriginResult = Result<OriginImage, CardImageOriginError>;

export interface CardImageOriginClient {
  fetchImage(url: string): Promise<CardImageOriginResult>;
}

type Fetch = (input: string | URL | Request, init?: RequestInit) => Promise<Response>;

export class HttpCardImageOriginClient implements CardImageOriginClient {
  private readonly fetchImplementation: Fetch;
  private readonly maxBytes: number;
  private readonly requestTimeoutMs: number;

  constructor(options: { fetch?: Fetch; maxBytes?: number; requestTimeoutMs?: number }) {
    this.fetchImplementation = options.fetch ?? fetch;
    this.maxBytes = options.maxBytes ?? DEFAULT_IMAGE_POLICY.CARD_IMAGE_MAX_BYTES;
    this.requestTimeoutMs = options.requestTimeoutMs ?? DEFAULT_IMAGE_POLICY.CARD_IMAGE_REQUEST_TIMEOUT_MS;
  }

  async fetchImage(url: string): Promise<CardImageOriginResult> {
    if (!isAllowedCardImageOrigin(url)) {
      return err({
        reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.INVALID_ORIGIN,
        message: 'Card image origin is not allowed',
        isRetryable: false,
      });
    }

    const deadline = performance.now() + this.requestTimeoutMs;
    const fetchResult = await this.fetchFromOrigin(url);

    if (fetchResult.isErr()) {
      return err(fetchResult.error);
    }

    const response = fetchResult.value;

    if (!response.ok) {
      void response.body?.cancel().catch(() => undefined);

      return err({
        reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.HTTP_ERROR,
        message: `Card image origin returned status ${response.status}`,
        statusCode: response.status,
        isRetryable: response.status === 429 || response.status >= 500,
      });
    }

    const contentType = response.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase();

    if (contentType == null || !ALLOWED_CONTENT_TYPES.has(contentType)) {
      void response.body?.cancel().catch(() => undefined);

      return err({
        reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.INVALID_CONTENT_TYPE,
        message: 'Card image has an unsupported content type',
        isRetryable: false,
      });
    }

    const declaredLength = Number(response.headers.get('Content-Length'));

    if (Number.isFinite(declaredLength) && declaredLength > this.maxBytes) {
      void response.body?.cancel().catch(() => undefined);

      return oversizedImage();
    }

    try {
      const body =
        response.body == null
          ? new Uint8Array()
          : await readBoundedBody(response.body, {
              maxBytes: this.maxBytes,
              timeoutMs: Math.max(0, deadline - performance.now()),
              tooLarge: () => {
                return new PayloadTooLarge(undefined, { message: 'Card image is too large', code: 'IMAGE_TOO_LARGE' });
              },
              timedOut: () => new RequestTimeout(undefined, { message: 'Card image timed out', code: 'IMAGE_TIMEOUT' }),
            });

      return ok({ body: new Uint8Array(body.buffer, body.byteOffset, body.byteLength), contentType });
    } catch (error) {
      return error instanceof PayloadTooLarge
        ? oversizedImage()
        : err(originNetworkError(error instanceof Error ? error : undefined));
    }
  }

  private async fetchFromOrigin(url: string): Promise<Result<Response, CardImageOriginError>> {
    try {
      return ok(
        await this.fetchImplementation(url, {
          redirect: 'manual',
          signal: AbortSignal.timeout(this.requestTimeoutMs),
        }),
      );
    } catch (error) {
      return err(originNetworkError(error instanceof Error ? error : undefined));
    }
  }
}

function oversizedImage(): CardImageOriginResult {
  return err({
    reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.INVALID_CONTENT_LENGTH,
    message: 'Card image exceeds the maximum size',
    isRetryable: false,
  });
}

function originNetworkError(error: Error | undefined): CardImageOriginError {
  const timedOut = error instanceof RequestTimeout || error?.name === 'TimeoutError' || error?.name === 'AbortError';

  return {
    reason: timedOut ? CARD_IMAGE_ORIGIN_ERROR_REASONS.REQUEST_TIMEOUT : CARD_IMAGE_ORIGIN_ERROR_REASONS.NETWORK_ERROR,
    message: timedOut ? 'Card image request timed out' : 'Card image request failed',
    isRetryable: true,
  };
}
