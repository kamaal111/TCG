import { PayloadTooLarge, RequestTimeout, TooManyRequests } from '@tcg/http/exceptions';
import type { MiddlewareHandler, Next } from 'hono';

import { IMAGES_PATH_PREFIX } from './card-images/constants.ts';
import type { ApplicationConfig } from './config.ts';
import { BYTES_PER_KB, BYTES_PER_MB } from './constants/size.ts';
import { RETRY_AFTER_SECONDS } from './constants/time.ts';
import type { HonoContext, HonoEnvironment } from './context.ts';
import { readBoundedBody } from './request-body.ts';

const MAX_JSON_BYTES = 256 * BYTES_PER_KB;
const MAX_CARD_IMPORT_BYTES = 8 * BYTES_PER_MB;
const MAX_ACTIVE_REQUESTS = 8;
const MAX_ACTIVE_PER_ACCOUNT = 2;

export function requestRateLimited(c: HonoContext, seconds: number): TooManyRequests {
  return new TooManyRequests(c, {
    code: 'RATE_LIMITED',
    message: 'Too many requests. Try again later.',
    headers: new Headers({ 'Retry-After': String(seconds) }),
  });
}

function createRequestLimits(config: ApplicationConfig) {
  const accounts = new Map<string, number>();
  let activeOperations = 0;
  let activeReaders = 0;

  async function boundBody(c: HonoContext, maxBytes: number) {
    const request = c.req.raw;

    if (request.body == null) {
      return;
    }

    const tooLarge = () => new PayloadTooLarge(c, { code: 'REQUEST_TOO_LARGE', message: 'Request is too large.' });
    const declaredBytes = Number(request.headers.get('Content-Length'));

    if (declaredBytes > maxBytes) {
      void request.body.cancel().catch(() => undefined);
      throw tooLarge();
    }

    if (activeReaders >= MAX_ACTIVE_REQUESTS) {
      throw requestRateLimited(c, RETRY_AFTER_SECONDS);
    }

    activeReaders += 1;

    try {
      const body = await readBoundedBody(request.body, {
        maxBytes,
        timeoutMs: config.COLLECTION_BODY_TIMEOUT_MS,
        tooLarge,
        timedOut: () => new RequestTimeout(c, { code: 'REQUEST_TIMEOUT', message: 'Request body took too long.' }),
      });

      c.req.raw = new Request(request, { method: request.method, body });
    } finally {
      activeReaders -= 1;
    }
  }

  async function runWithCapacity(c: HonoContext, next: Next, userId?: string) {
    const activeForUser = userId == null ? 0 : (accounts.get(userId) ?? 0);

    if (activeOperations >= MAX_ACTIVE_REQUESTS || activeForUser >= MAX_ACTIVE_PER_ACCOUNT) {
      throw requestRateLimited(c, RETRY_AFTER_SECONDS);
    }

    activeOperations += 1;

    if (userId != null) {
      accounts.set(userId, activeForUser + 1);
    }

    try {
      await next();
    } finally {
      activeOperations -= 1;

      if (userId != null) {
        const remaining = (accounts.get(userId) ?? 1) - 1;

        if (remaining === 0) {
          accounts.delete(userId);
        } else {
          accounts.set(userId, remaining);
        }
      }
    }
  }

  return { boundBody, runWithCapacity };
}

export type RequestLimits = ReturnType<typeof createRequestLimits>;

export function createRequestSecurity(config: ApplicationConfig): MiddlewareHandler<HonoEnvironment> {
  const limits = createRequestLimits(config);

  return async (c, next) => {
    c.set('requestLimits', limits);

    if (!c.req.path.startsWith(IMAGES_PATH_PREFIX + '/')) {
      c.header('Cache-Control', 'private, no-store');
    }

    await next();
  };
}

function limitBody(maxBytes: number): MiddlewareHandler<HonoEnvironment> {
  return async (c, next) => {
    await c.get('requestLimits').boundBody(c, maxBytes);
    await next();
  };
}

export const limitJsonBody = limitBody(MAX_JSON_BYTES);
export const limitCardImportBody = limitBody(MAX_CARD_IMPORT_BYTES);

export const limitAccountWork: MiddlewareHandler<HonoEnvironment> = (c, next) => {
  return c.get('requestLimits').runWithCapacity(c, next, c.get('authModule').getSession(c).user.id);
};

export const limitImageWork: MiddlewareHandler<HonoEnvironment> = (c, next) => {
  return c.get('requestLimits').runWithCapacity(c, next);
};
