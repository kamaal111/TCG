import assert from 'node:assert/strict';

import { SignOutResponseSchema } from '@kamaalio/kamaal-auth-hono';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import type { Hono } from 'hono';

import type { HonoEnvironment } from '../../context.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { createTestRequestId } from '../../tests/logs.ts';
import { SESSION_ROUTE_PATH, SIGN_IN_ROUTE_PATH, SIGN_OUT_ROUTE_PATH, TOKEN_ROUTE_PATH } from '../constants.ts';

describe('Sign-out integration', () => {
  integrationTest('revokes an access token while leaving a second session active', async ({ app, user }) => {
    const firstSessionHeaders = new Headers({ Authorization: `Bearer ${user.sessionToken}` });
    const firstToken = await app.request(TOKEN_ROUTE_PATH, { headers: firstSessionHeaders });

    const secondSession = await app.request(SIGN_IN_ROUTE_PATH, {
      method: 'POST',
      headers: { 'Content-Type': MIME_TYPES.JSON },
      body: JSON.stringify({ email: user.email, password: user.password }),
    });

    const firstAccessToken = firstToken.headers.get('set-auth-token');
    const secondAccessToken = secondSession.headers.get('set-auth-token');
    assert(firstAccessToken != null);
    assert(secondAccessToken != null);
    const firstAccessHeaders = { Authorization: `Bearer ${firstAccessToken}` };
    const secondAccessHeaders = { Authorization: `Bearer ${secondAccessToken}` };

    expect((await app.request(SESSION_ROUTE_PATH, { headers: firstAccessHeaders })).status).toBe(200);
    expect((await sendSignOutRequest(app, new Headers(firstAccessHeaders))).status).toBe(401);
    expect((await sendSignOutRequest(app, firstSessionHeaders)).status).toBe(200);
    expect((await app.request(SESSION_ROUTE_PATH, { headers: firstAccessHeaders })).status).toBe(401);
    expect((await app.request(SESSION_ROUTE_PATH, { headers: secondAccessHeaders })).status).toBe(200);
  });

  integrationTest(
    'invalidates the current session, clears the session cookie, and logs the request',
    async ({ app, db, getLogsForRequestId, withRequestId, user: createdUser }) => {
      const sessionsBeforeSignOut = await db.query.session.findMany({
        where: { userId: createdUser.userId },
      });

      const { headers, requestId } = withRequestId(
        {
          Cookie: `better-auth.session_token=${createdUser.sessionToken}`,
          'Content-Type': MIME_TYPES.JSON,
        },
        createTestRequestId(),
      );

      const response = await sendSignOutRequest(app, headers);

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(SignOutResponseSchema.parse(await response.json())).toEqual({});
      expect(response.headers.get('set-cookie')).toContain('better-auth.session_token=');

      const sessionsAfterSignOut = await db.query.session.findMany({
        where: { userId: createdUser.userId },
      });

      const logs = getLogsForRequestId(requestId);
      const serializedLogs = JSON.stringify(logs);

      expect(sessionsBeforeSignOut).toHaveLength(1);
      expect(sessionsAfterSignOut).toHaveLength(0);
      expect(logs).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            event: 'auth.sign_out.succeeded',
            request_id: requestId,
            route: SIGN_OUT_ROUTE_PATH,
            outcome: 'success',
          }),
        ]),
      );
      expect(serializedLogs).not.toContain(createdUser.sessionToken);
    },
  );

  integrationTest(
    'returns success and an expired session cookie when no active session is present',
    async ({ app, getLogsForRequestId, withRequestId }) => {
      const { headers, requestId } = withRequestId({ 'Content-Type': MIME_TYPES.JSON }, createTestRequestId());
      const response = await sendSignOutRequest(app, headers);

      expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
      expect(SignOutResponseSchema.parse(await response.json())).toEqual({});
      expect(response.headers.get('set-cookie')).toContain('better-auth.session_token=');

      const logs = getLogsForRequestId(requestId);
      expect(logs).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            event: 'auth.sign_out.succeeded',
            request_id: requestId,
            route: SIGN_OUT_ROUTE_PATH,
            outcome: 'success',
          }),
        ]),
      );
    },
  );
});

async function sendSignOutRequest(app: Hono<HonoEnvironment>, headers?: Headers) {
  return app.request(SIGN_OUT_ROUTE_PATH, {
    method: 'POST',
    headers:
      headers ??
      new Headers({
        'Content-Type': MIME_TYPES.JSON,
      }),
  });
}
