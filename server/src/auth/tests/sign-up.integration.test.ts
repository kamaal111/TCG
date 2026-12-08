import assert from 'node:assert/strict';
import crypto from 'node:crypto';

import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { eq } from 'drizzle-orm';
import type { Hono } from 'hono';

import { ApplicationConfigSchema } from '../../config.ts';
import { ONE_DAY_IN_SECONDS, ONE_HOUR_IN_MS, ONE_SECOND_IN_MS } from '../../constants/time.ts';
import type { HonoEnvironment } from '../../context.ts';
import { user as userTable } from '../../db/schema/better-auth.ts';
import { applicationConfig } from '../../env.ts';
import {
  expectAuthSuccessResponse,
  expectErrorResponse,
  expectValidationIssueForField,
  expectValidationIssueForFields,
} from '../../tests/auth.ts';
import { integrationTest as baseIntegrationTest } from '../../tests/fixtures.ts';
import { createTestRequestId } from '../../tests/logs.ts';
import type { VerificationMailer } from '../client.ts';
import {
  BETTER_AUTH_BASE_PATH,
  RESEND_VERIFICATION_PATH,
  SIGN_IN_ROUTE_PATH,
  SIGN_UP_ROUTE_PATH,
  VERIFY_EMAIL_PATH,
} from '../constants.ts';

const integrationTest = baseIntegrationTest
  .extend('createVerificationApp', ({ createApp }) => {
    return ({ config, verificationMailer, ...overrides }: Parameters<typeof createApp>[0]) => {
      return createApp({
        ...overrides,
        config: { ...(config ?? applicationConfig), REQUIRE_EMAIL_VERIFICATION: true },
        verificationMailer: verificationMailer === undefined ? async () => {} : verificationMailer,
      });
    };
  })
  .extend('app', ({ createVerificationApp }) => createVerificationApp({}));

describe('Sign-up integration', () => {
  integrationTest('signs up without a mail provider when verification is disabled', async ({ createApp, db }) => {
    const app = createApp({ verificationMailer: null });
    const payload = createValidSignUpPayload();

    const { body, headers } = await expectAuthSuccessResponse(
      await sendSignUpRequest(app, payload),
      CONTENTFUL_STATUS_CODES.CREATED,
    );

    expect(body.user.email_verified).toBe(false);
    expect(headers['set-session-token']).toBeTruthy();
    expect(await db.query.user.findFirst({ where: { email: payload.email } })).toMatchObject({
      emailVerificationRequired: false,
    });
  });

  integrationTest(
    'preserves each account’s signup policy when the server setting changes',
    async ({ createApp, createVerificationApp }) => {
      const verificationApp = createVerificationApp({});
      const verificationMailer = vi.fn<VerificationMailer>(async () => {});
      const defaultApp = createApp({ verificationMailer });
      const immediate = createValidSignUpPayload();
      const pending = createValidSignUpPayload();

      await expectAuthSuccessResponse(await sendSignUpRequest(defaultApp, immediate), CONTENTFUL_STATUS_CODES.CREATED);
      expect(verificationMailer).not.toHaveBeenCalled();
      await expectPendingSignUp(await sendSignUpRequest(verificationApp, pending));
      await expectAuthSuccessResponse(await signIn(verificationApp, immediate), CONTENTFUL_STATUS_CODES.OK);
      expect(
        (await expectErrorResponse(await signIn(defaultApp, pending), CONTENTFUL_STATUS_CODES.FORBIDDEN)).code,
      ).toBe('EMAIL_NOT_VERIFIED');
    },
  );

  integrationTest(
    'creates a pending account with a Unicode name and requires browser confirmation before sign-in',
    async ({ createVerificationApp, db, getLogsForRequestId, withRequestId }) => {
      const links: URL[] = [];

      const app = createVerificationApp({
        verificationMailer: async ({ url }) => {
          links.push(url);
        },
      });

      const payload = { ...createValidSignUpPayload(), name: '李 小龙' };
      const { headers, requestId } = withRequestId({ 'Content-Type': MIME_TYPES.JSON }, createTestRequestId());
      const response = await sendSignUpRequest(app, payload, headers);
      await expectPendingSignUp(response);

      const user = await db.query.user.findFirst({ where: { email: payload.email } });
      assert(user);
      expect(user).toMatchObject({ name: payload.name, emailVerified: false, emailVerificationRequired: true });
      const accounts = await db.query.account.findMany({ where: { userId: user.id } });
      expect(accounts).toHaveLength(1);
      expect(accounts[0]).toMatchObject({ providerId: 'credential', issuer: null });
      expect(accounts[0]?.password).toBeTruthy();
      expect(accounts[0]?.password).not.toBe(payload.password);

      const blocked = await signIn(app, payload);
      expect((await expectErrorResponse(blocked, CONTENTFUL_STATUS_CODES.FORBIDDEN)).code).toBe('EMAIL_NOT_VERIFIED');
      expect(blocked.headers.get('set-session-token')).toBeNull();
      expect(await db.query.session.findMany({ where: { userId: user.id } })).toHaveLength(0);

      expect(links).toHaveLength(1);
      const [link] = links;
      assert(link);
      const landing = await app.request(link);
      expect(landing.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(landing.headers.get('Referrer-Policy')).toBe('no-referrer');
      expect(await landing.text()).toContain('Confirm email address');
      expect(await db.query.user.findFirst({ where: { id: user.id } })).toMatchObject({ emailVerified: false });

      const confirmed = await confirmLink(app, link);
      expect(confirmed.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(confirmed.headers.getSetCookie()).toEqual([]);
      expect(await confirmed.text()).toContain('Email verified');
      expect((await confirmLink(app, link)).status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(await db.query.session.findMany({ where: { userId: user.id } })).toHaveLength(0);

      const { body } = await expectAuthSuccessResponse(await signIn(app, payload), CONTENTFUL_STATUS_CODES.OK);
      expect(body.user.email_verified).toBe(true);
      expect(await db.query.session.findMany({ where: { userId: user.id } })).toHaveLength(1);

      const logs = getLogsForRequestId(requestId);
      expect(logs).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            event: 'auth.sign_up.succeeded',
            request_id: requestId,
            route: SIGN_UP_ROUTE_PATH,
          }),
        ]),
      );
      const serializedLogs = JSON.stringify(logs);
      expect(serializedLogs).not.toContain(payload.email);
      expect(serializedLogs).not.toContain(payload.password);
      expect(serializedLogs).not.toContain(link.href);
    },
  );

  integrationTest(
    'accepts duplicate signup without issuing credentials or duplicating auth rows',
    async ({ app, db }) => {
      const payload = createValidSignUpPayload();
      await expectPendingSignUp(await sendSignUpRequest(app, payload));
      await expectPendingSignUp(await sendSignUpRequest(app, { ...payload, password: 'different-password' }));

      const users = await db.query.user.findMany({ where: { email: payload.email } });
      expect(users).toHaveLength(1);
      const [user] = users;
      assert(user);
      expect(await db.query.account.findMany({ where: { userId: user.id } })).toHaveLength(1);
      expect((await signIn(app, { ...payload, password: 'different-password' })).status).toBe(
        CONTENTFUL_STATUS_CODES.UNAUTHORIZED,
      );
    },
  );

  integrationTest('grandfathered users can sign in without their email status changing', async ({ app, db }) => {
    const payload = createValidSignUpPayload();
    await expectPendingSignUp(await sendSignUpRequest(app, payload));
    await db.update(userTable).set({ emailVerificationRequired: false }).where(eq(userTable.email, payload.email));

    const { body } = await expectAuthSuccessResponse(await signIn(app, payload), CONTENTFUL_STATUS_CODES.OK);
    expect(body.user.email_verified).toBe(false);
  });

  integrationTest(
    'accepts a legacy app callback but uses only the configured verification origin',
    async ({ createVerificationApp }) => {
      const links: URL[] = [];

      const app = createVerificationApp({
        verificationMailer: async ({ url }) => {
          links.push(url);
        },
      });

      await expectPendingSignUp(
        await sendSignUpRequest(app, {
          ...createValidSignUpPayload(),
          callbackURL: 'tcg://signup-complete',
        }),
      );
      expect(links[0]?.pathname).toBe(`${BETTER_AUTH_BASE_PATH}${VERIFY_EMAIL_PATH}`);
      expect(links[0]?.searchParams.has('callbackURL')).toBe(false);
    },
  );

  integrationTest(
    'rejects invalid and expired links and recovers through resend',
    async ({ createVerificationApp, db }) => {
      const links: URL[] = [];

      const app = createVerificationApp({
        verificationMailer: async ({ url }) => {
          links.push(url);
        },
      });

      const payload = createValidSignUpPayload();
      await expectPendingSignUp(await sendSignUpRequest(app, payload));
      const [link] = links;
      assert(link);
      const invalid = new URL(link);
      invalid.searchParams.set('token', 'aaa.bbb.ccc');
      expect((await confirmLink(app, invalid)).status).toBe(CONTENTFUL_STATUS_CODES.BAD_REQUEST);

      vi.useFakeTimers({ toFake: ['Date'] });

      try {
        vi.setSystemTime(new Date(Date.now() + ONE_DAY_IN_SECONDS * ONE_SECOND_IN_MS + ONE_HOUR_IN_MS));
        expect((await confirmLink(app, link)).status).toBe(CONTENTFUL_STATUS_CODES.BAD_REQUEST);
      } finally {
        vi.useRealTimers();
      }

      expect(await db.query.user.findFirst({ where: { email: payload.email } })).toMatchObject({
        emailVerified: false,
      });

      const unknown = await resend(app, 'unknown@example.com');
      const pending = await resend(app, payload.email.toUpperCase());
      expect(unknown.status).toBe(CONTENTFUL_STATUS_CODES.ACCEPTED);
      expect(pending.status).toBe(unknown.status);
      expect(await pending.json()).toEqual(await unknown.json());
      const [, replacement] = links;
      assert(replacement);
      expect((await confirmLink(app, replacement)).status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect((await resend(app, payload.email)).status).toBe(CONTENTFUL_STATUS_CODES.ACCEPTED);
      expect(links).toHaveLength(2);
    },
  );

  integrationTest('rate limits repeated resend requests from the same IP', async ({ createVerificationApp }) => {
    const app = createVerificationApp({
      config: ApplicationConfigSchema.parse({ BETTER_AUTH_URL: 'https://localhost:8080', NODE_ENV: 'production' }),
      verificationMailer: async () => {},
    });

    const headers = { 'X-Forwarded-For': '203.0.113.42' };

    for (const email of ['one@example.com', 'two@example.com', 'three@example.com']) {
      expect((await resend(app, email, headers)).status).toBe(CONTENTFUL_STATUS_CODES.ACCEPTED);
    }

    const limited = await resend(app, 'four@example.com', headers);
    expect(limited.status).toBe(CONTENTFUL_STATUS_CODES.TOO_MANY_REQUESTS);
    expect(limited.headers.get('Retry-After')).toBeTruthy();
    expect(await limited.json()).toMatchObject({ code: 'TOO_MANY_REQUESTS' });
  });

  integrationTest(
    'disables signup when the verification sender is unavailable',
    async ({ createVerificationApp, db }) => {
      const app = createVerificationApp({ verificationMailer: null });
      const payload = createValidSignUpPayload();

      const response = await sendSignUpRequest(app, payload);

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE);
      expect(await db.query.user.findFirst({ where: { email: payload.email } })).toBeUndefined();
    },
  );

  describe('payload validation', () => {
    integrationTest('rejects a missing body', async ({ app }) => {
      const response = await app.request(SIGN_UP_ROUTE_PATH, {
        method: 'POST',
        headers: new Headers({ 'Content-Type': MIME_TYPES.JSON }),
      });

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.BAD_REQUEST);
      expect(await response.text()).toContain('Malformed JSON in request body');
    });

    integrationTest('rejects an empty object', async ({ app }) => {
      const response = await sendSignUpRequest(app, {});

      await expectValidationIssueForFields(response, ['email', 'password', 'name']);
    });

    integrationTest('rejects an invalid email', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        email: 'invalid-email',
      });

      await expectValidationIssueForField(response, 'email');
    });

    integrationTest('rejects a short password', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        password: 'short',
      });

      await expectValidationIssueForField(response, 'password');
    });

    integrationTest('rejects a password longer than 128 characters', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        password: 'a'.repeat(129),
      });

      await expectValidationIssueForField(response, 'password');
    });

    integrationTest('rejects a name that is too short', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        name: 'Al',
      });

      await expectValidationIssueForField(response, 'name');
    });

    integrationTest('rejects a single-word name', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        name: 'Prince',
      });

      await expectValidationIssueForField(response, 'name');
    });

    integrationTest('rejects leading or trailing name whitespace', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        name: ' Test User ',
      });

      await expectValidationIssueForField(response, 'name');
    });

    integrationTest('rejects multiple spaces between name words', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        name: 'Test  User',
      });

      await expectValidationIssueForField(response, 'name');
    });

    integrationTest('rejects an invalid callback URL', async ({ app }) => {
      const response = await sendSignUpRequest(app, {
        ...createValidSignUpPayload(),
        callbackURL: 'not-a-url',
      });

      await expectValidationIssueForField(response, 'callbackURL');
    });
  });
});

interface SignUpPayload {
  callbackURL?: string;
  email?: string;
  name?: string;
  password?: string;
}

function createValidSignUpPayload(): Required<Pick<SignUpPayload, 'email' | 'name' | 'password'>> {
  return {
    email: `test_${crypto.randomUUID()}@example.com`,
    password: 'password123',
    name: 'Test User',
  };
}

async function sendSignUpRequest(app: Hono<HonoEnvironment>, payload: SignUpPayload, headers?: Headers) {
  return app.request(SIGN_UP_ROUTE_PATH, {
    method: 'POST',
    headers:
      headers ??
      new Headers({
        'Content-Type': 'application/json',
      }),
    body: JSON.stringify(payload),
  });
}

async function expectPendingSignUp(response: Response) {
  expect(response.status).toBe(CONTENTFUL_STATUS_CODES.ACCEPTED);
  expect(await response.json()).toEqual({ status: 'verification_required' });
  expect(response.headers.getSetCookie()).toEqual([]);
  expect(response.headers.get('set-session-token')).toBeNull();
  expect(response.headers.get('set-auth-token')).toBeNull();
}

function signIn(app: Hono<HonoEnvironment>, { email, password }: ReturnType<typeof createValidSignUpPayload>) {
  return app.request(SIGN_IN_ROUTE_PATH, {
    method: 'POST',
    headers: { 'Content-Type': MIME_TYPES.JSON },
    body: JSON.stringify({ email, password }),
  });
}

function resend(app: Hono<HonoEnvironment>, email: string, headers?: HeadersInit) {
  const requestHeaders = new Headers(headers);
  requestHeaders.set('Content-Type', MIME_TYPES.JSON);

  return app.request(`${BETTER_AUTH_BASE_PATH}${RESEND_VERIFICATION_PATH}`, {
    method: 'POST',
    headers: requestHeaders,
    body: JSON.stringify({ email }),
  });
}

function confirmLink(app: Hono<HonoEnvironment>, link: URL) {
  const token = link.searchParams.get('token');
  assert(token);

  return app.request(link.pathname, { method: 'POST', body: new URLSearchParams({ token }) });
}
