import { compactMap } from '@kamaalio/kamaal/arrays';
import type { SessionExtras } from '@kamaalio/kamaal-auth-core';
import {
  type AuthCredentials,
  type AuthHookContext,
  type AuthHookResult,
  type AuthUser,
  type EmailPasswordSignUpInput,
  type VerificationRequiredResult,
  ONE_DAY_IN_SECONDS,
  defineAuthHooks,
} from '@kamaalio/kamaal-auth-hono';
import { InternalServerError, TooManyRequests, Unauthorized } from '@tcg/http/exceptions';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { type JWTPayload, decodeJwt } from 'jose';
import z from 'zod';

import { BETTER_AUTH_BASE_PATH, BETTER_AUTH_RETRY_AFTER_HEADER } from './constants.ts';
import { MAX_CARD_IMPORT_COUNT } from '../cards/constants.ts';
import { ONE_HOUR_IN_MS, ONE_MINUTE_IN_SECONDS, ONE_SECOND_IN_MS } from '../constants/time.ts';
import type { HonoContext } from '../context.ts';
import { TRUSTED_CLIENT_IP_HEADER } from '../trusted-client-ip.ts';
import { SessionExtrasSchema } from './schemas/responses.ts';

export type AuthLocals = HonoContext;

const SESSION_COOKIE_NAME = 'better-auth.session_token';
const DEFAULT_AUTH_RETRY_AFTER_SECONDS = ONE_MINUTE_IN_SECONDS;

const BetterAuthErrorSchema = z.object({ code: z.string(), message: z.string() });

const BetterAuthUserSchema = z.object({
  id: z.string(),
  email: z.email(),
  name: z.string(),
  emailVerified: z.boolean(),
  createdAt: z.coerce.date(),
});

const BetterAuthAuthenticatedSchema = z.object({ user: BetterAuthUserSchema });

const TokenResponseSchema = z.object({ token: z.string() });

const PublicJWKSchema = z.object({ kty: z.string() }).catchall(z.unknown());

/** Annotated on every hook so `defineAuthHooks` infers the locals type instead of widening to unknown. */
type Context = AuthHookContext<AuthLocals>;

export const authHooks = defineAuthHooks({
  async signUp(
    c: Context,
    { email, password, name }: EmailPasswordSignUpInput,
  ): Promise<AuthHookResult<{ user: AuthUser; credentials: AuthCredentials } | VerificationRequiredResult>> {
    if (!c.locals.get('config').REQUIRE_EMAIL_VERIFICATION) {
      return authenticate(c);
    }

    const headers = new Headers(c.headers);
    headers.delete('Content-Length');

    const response = await c.locals.get('auth').handler(
      new Request(c.request.url, {
        method: 'POST',
        headers,
        body: JSON.stringify({ email, password, name }),
      }),
    );

    checkUpstreamThrottle(c, response);

    if (response.status >= CONTENTFUL_STATUS_CODES.INTERNAL_SERVER_ERROR) {
      throw new InternalServerError(c.locals, {
        diagnosticMessage: 'Authentication provider could not start signup.',
      });
    }

    if (!response.ok) {
      return authenticationFailure(response);
    }

    return { ok: true, value: { status: 'verification_required' } };
  },

  async signIn(c: Context) {
    return authenticate(c);
  },

  async signOut(c: Context) {
    if (bearerAccessToken(c.headers) != null) {
      throw new Unauthorized(c.locals, { message: 'A session credential is required', code: 'SESSION_NOT_FOUND' });
    }

    const response = await c.locals.get('auth').handler(c.request);
    checkUpstreamThrottle(c, response);

    if (!response.ok) {
      if (response.status < CONTENTFUL_STATUS_CODES.INTERNAL_SERVER_ERROR) {
        throw new Unauthorized(c.locals);
      }

      throw new InternalServerError(c.locals, {
        diagnosticMessage: 'Authentication provider could not end the session.',
      });
    }

    // better-auth ends a cookie session by re-setting the cookie already expired; forward that to the client.
    return { ok: true, value: { headers: response.headers } };
  },

  async getSession(c: Context) {
    const result = await c.locals.get('auth').api.getSession({ headers: c.headers });

    if (result == null) {
      return { ok: true, value: null };
    }

    return {
      ok: true,
      value: {
        user: toAuthUser(result.user),
        session: {
          expiresAt: result.session.expiresAt,
          createdAt: result.session.createdAt,
          updatedAt: result.session.updatedAt,
        },
      },
    };
  },

  async issueToken(c: Context) {
    const response = await c.locals.get('auth').handler(c.request);
    checkUpstreamThrottle(c, response);

    if (!response.ok) {
      return { ok: false, error: { code: 'SESSION_NOT_FOUND', message: 'Session not found' } };
    }

    const { token } = TokenResponseSchema.parse(await response.json());

    return {
      ok: true,
      value: { token, expiresInSeconds: expiresInSeconds(token, c.locals.get('config').JWT_EXPIRY_HOURS) },
    };
  },

  async jwks(c: Context) {
    return c.locals.get('auth').handler(c.request);
  },

  /** Tests have no reachable JWKS endpoint, so verification reads the keys better-auth persisted. */
  async verificationKeys(c: Context) {
    const rows = await c.locals.get('auth').verificationKeys();

    return {
      keys: rows.map(row => ({ ...PublicJWKSchema.parse(JSON.parse(row.publicKey)), kid: row.id })),
    };
  },
});

/**
 * Mints the JWT for a sign-in or a signup that creates a session immediately.
 *
 * The incoming request is forwarded as-is rather than rebuilt from the validated input, so fields better-auth
 * understands but this app does not model (`callbackURL`) keep working.
 */
async function authenticate(c: Context): Promise<AuthHookResult<{ user: AuthUser; credentials: AuthCredentials }>> {
  const response = await c.locals.get('auth').handler(c.request);
  checkUpstreamThrottle(c, response);

  if (response.status >= CONTENTFUL_STATUS_CODES.INTERNAL_SERVER_ERROR) {
    throw new InternalServerError(c.locals, {
      diagnosticMessage: 'Authentication provider could not start a session.',
    });
  }

  if (!response.ok) {
    return authenticationFailure(response);
  }

  const body: unknown = await response.json();
  const cookieNames = [SESSION_COOKIE_NAME, `__Secure-${SESSION_COOKIE_NAME}`];

  const sessionToken = compactMap(response.headers.getSetCookie(), cookie => {
    const pair = cookie.split(';', 1)[0] ?? '';
    const separator = pair.indexOf('=');

    return cookieNames.includes(pair.slice(0, separator)) ? pair.slice(separator + 1) : undefined;
  })[0];

  if (sessionToken == null || sessionToken === '') {
    return { ok: false, error: { code: 'MISSING_SESSION_TOKEN', message: 'Authentication response had no session' } };
  }

  const token = await mintToken(c, sessionToken);

  if (token == null) {
    return { ok: false, error: { code: 'MISSING_SESSION_TOKEN', message: 'Could not issue an authentication token' } };
  }

  return {
    ok: true,
    value: {
      user: toAuthUser(BetterAuthAuthenticatedSchema.parse(body).user),
      credentials: {
        sessionToken,
        authToken: token,
        authTokenExpiresInSeconds: expiresInSeconds(token, c.locals.get('config').JWT_EXPIRY_HOURS),
        sessionUpdateAgeSeconds: ONE_DAY_IN_SECONDS * c.locals.get('config').BETTER_AUTH_SESSION_UPDATE_AGE_DAYS,
      },
    },
  };
}

async function authenticationFailure<T>(response: Response): Promise<AuthHookResult<T>> {
  const failure = BetterAuthErrorSchema.safeParse(await response.json().catch(() => undefined));

  return {
    ok: false,
    error: failure.success
      ? failure.data
      : { code: 'AUTHENTICATION_UNAVAILABLE', message: 'Authentication is temporarily unavailable.' },
  };
}

async function mintToken(c: Context, sessionToken: string): Promise<string | null> {
  const headers = new Headers({ Authorization: `Bearer ${sessionToken}` });
  const clientIp = c.headers.get(TRUSTED_CLIENT_IP_HEADER);

  if (clientIp != null && c.locals.get('config').TRUST_PUBLIC_PROXY) {
    headers.set(TRUSTED_CLIENT_IP_HEADER, clientIp);
  }

  const request = new Request(new URL(`${BETTER_AUTH_BASE_PATH}/token`, c.locals.get('config').BETTER_AUTH_URL), {
    method: 'GET',
    headers,
  });

  const response = await c.locals.get('auth').handler(request);
  checkUpstreamThrottle(c, response);

  if (!response.ok) {
    return null;
  }

  return TokenResponseSchema.parse(await response.json()).token;
}

function checkUpstreamThrottle(c: Context, response: Response): void {
  if (response.status === CONTENTFUL_STATUS_CODES.TOO_MANY_REQUESTS) {
    throw new TooManyRequests(c.locals, {
      message: 'Too many authentication requests. Try again later.',
      code: 'AUTH_RATE_LIMITED',
      headers: new Headers({
        'Retry-After':
          response.headers.get('Retry-After') ??
          response.headers.get(BETTER_AUTH_RETRY_AFTER_HEADER) ??
          String(DEFAULT_AUTH_RETRY_AFTER_SECONDS),
      }),
    });
  }
}

function toAuthUser(user: z.infer<typeof BetterAuthUserSchema>): AuthUser {
  return {
    id: user.id,
    email: user.email,
    name: user.name,
    emailVerified: user.emailVerified,
    createdAt: user.createdAt,
  };
}

/** Seconds until the JWT expires, falling back to the configured lifetime when it carries no `exp`. */
function expiresInSeconds(token: string, expiryHours: number): number {
  const payload = decodeJwtSafely(token);

  if (payload?.exp == null) {
    return (ONE_HOUR_IN_MS / ONE_SECOND_IN_MS) * expiryHours;
  }

  return payload.exp - Math.floor(Date.now() / 1000);
}

function bearerAccessToken(headers: Headers): string | undefined {
  const bearer = headers.get('Authorization')?.match(/^Bearer (\S+)$/i)?.[1];

  return bearer?.split('.').length === 3 ? bearer : undefined;
}

function decodeJwtSafely(token: string): JWTPayload | undefined {
  try {
    return decodeJwt(token);
  } catch {
    return undefined;
  }
}

export const sessionExtras: SessionExtras<typeof SessionExtrasSchema, AuthLocals> = {
  schema: SessionExtrasSchema,
  resolve: async (c, { userId }) => {
    const bearer = bearerAccessToken(c.headers);

    if (bearer != null && !(await c.locals.get('auth').hasActiveAccessToken(bearer, userId))) {
      throw new Unauthorized(c.locals, { message: 'Session not found', code: 'SESSION_NOT_FOUND' });
    }

    const preferredCurrency = await c.locals
      .get('persistence')
      .forRequest(
        { requireUserId: () => userId },
        {
          cardsLogger: c.locals.get('logger'),
          setImportProgress: progress => c.locals.set('cardImportProgress', progress),
        },
      )
      .userPreferencesRepository.findPreferredCurrency();

    const currency = preferredCurrency ?? c.locals.get('config').DEFAULT_PREFERRED_CURRENCY;
    c.locals.set('preferredCurrency', currency);

    return { preferred_currency: currency, maximum_import_card_count: MAX_CARD_IMPORT_COUNT };
  },
};
