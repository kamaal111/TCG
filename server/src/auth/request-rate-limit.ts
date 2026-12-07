import net from 'node:net';

import type { MiddlewareHandler } from 'hono';

import type { ApplicationConfig } from '../config.ts';
import { ONE_HOUR_IN_MS, ONE_MINUTE_IN_MS, ONE_SECOND_IN_MS } from '../constants/time.ts';
import type { HonoContext, HonoEnvironment } from '../context.ts';
import { requestRateLimited } from '../request-security.ts';
import { TRUSTED_CLIENT_IP_HEADER } from '../trusted-client-ip.ts';

const MAX_AUTH_BUCKETS = 10_000;
const MAX_AUTH_ATTEMPTS = 5;

function clientKey(ip: string | undefined): string {
  if (ip == null) {
    return 'unknown';
  }

  switch (net.isIP(ip)) {
    case 4:
      return ip;
    case 6: {
      const address = new net.SocketAddress({ address: ip, family: 'ipv6' }).address;

      if (address.startsWith('::ffff:')) {
        return address.slice('::ffff:'.length);
      }

      const [leading = '', trailing = ''] = address.split('::');
      const firstWords = leading.split(':').filter(Boolean);
      const lastWords = trailing.split(':').filter(Boolean);
      const missingWords = 8 - firstWords.length - lastWords.length;

      return [...firstWords, ...Array<string>(missingWords).fill('0'), ...lastWords].slice(0, 4).join(':');
    }

    default:
      return 'unknown';
  }
}

export function createAuthRateLimits(config: ApplicationConfig) {
  const attempts = new Map<string, { used: number; expiresAt: number }>();
  let lastPrune = 0;

  function check(c: HonoContext, windowMs: number) {
    const now = performance.now();

    if (now - lastPrune >= ONE_MINUTE_IN_MS) {
      for (const [key, bucket] of attempts) {
        if (bucket.expiresAt <= now) {
          attempts.delete(key);
        }
      }

      lastPrune = now;
    }

    const ip = config.TRUST_PUBLIC_PROXY ? c.req.header(TRUSTED_CLIENT_IP_HEADER) : undefined;
    const key = `${c.req.path}:${clientKey(ip)}`;
    const current = attempts.get(key);

    if (current != null && current.expiresAt > now) {
      if (current.used >= MAX_AUTH_ATTEMPTS) {
        throw requestRateLimited(c, Math.ceil((current.expiresAt - now) / ONE_SECOND_IN_MS));
      }

      current.used += 1;

      return;
    }

    if (current == null && attempts.size >= MAX_AUTH_BUCKETS) {
      throw requestRateLimited(c, ONE_MINUTE_IN_MS / ONE_SECOND_IN_MS);
    }

    attempts.set(key, { used: 1, expiresAt: now + windowMs });
  }

  function throttle(windowMs: number): MiddlewareHandler<HonoEnvironment> {
    return async (c, next) => {
      if (!config.IS_TEST) {
        check(c, windowMs);
      }

      await next();
    };
  }

  return { signIn: throttle(ONE_MINUTE_IN_MS), signUp: throttle(ONE_HOUR_IN_MS) };
}
