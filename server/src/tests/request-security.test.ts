import { Hono } from 'hono';

import { BETTER_AUTH_BASE_PATH, SIGN_IN_ROUTE_PATH, SIGN_UP_ROUTE_PATH } from '../auth/constants.ts';
import { createApplicationAuthModule } from '../auth/module.ts';
import { CARD_DATA_PROVIDER_MAP, createApplicationConfig, DEFAULT_APPLICATION_CONFIG, EnvSchema } from '../config.ts';
import { ONE_MINUTE_IN_MS } from '../constants/time.ts';
import type { HonoEnvironment } from '../context.ts';
import { createRequestSecurity } from '../request-security.ts';
import { TRUSTED_CLIENT_IP_HEADER } from '../trusted-client-ip.ts';

function testApp(trustProxy: boolean, timeout: number) {
  const config = createApplicationConfig({
    ...DEFAULT_APPLICATION_CONFIG,
    NODE_ENV: 'production',
    BETTER_AUTH_URL: trustProxy ? 'https://api.example.com' : 'http://127.0.0.1:8080',
    COLLECTION_BODY_TIMEOUT_MS: timeout,
  });

  const app = new Hono<HonoEnvironment>();
  app.use('*', createRequestSecurity(config));
  app.route(BETTER_AUTH_BASE_PATH, createApplicationAuthModule(config).router);

  return app;
}

const authAttempt = async (app: Hono<HonoEnvironment>, path: string, ip: string) => {
  return app.request(path, {
    method: 'POST',
    headers: { [TRUSTED_CLIENT_IP_HEADER]: ip, 'Content-Type': 'application/json' },
    body: '{}',
  });
};

it('bounds auth requests per trusted client and restores capacity after the window', async () => {
  vi.useFakeTimers({ toFake: ['performance'] });

  try {
    const app = testApp(true, DEFAULT_APPLICATION_CONFIG.COLLECTION_BODY_TIMEOUT_MS);

    const requests = await Promise.all(
      Array.from({ length: 5 }, () => authAttempt(app, SIGN_IN_ROUTE_PATH, '2001:db8:0:1::1')),
    );

    expect(requests.map(response => response.status)).toEqual([400, 400, 400, 400, 400]);
    const limited = await authAttempt(app, SIGN_IN_ROUTE_PATH, '2001:db8:0:1::2');
    expect(limited.status).toBe(429);
    expect(limited.headers.get('Retry-After')).toBe('60');
    expect((await authAttempt(app, SIGN_IN_ROUTE_PATH, '2001:db8:0:2::1')).status).toBe(400);
    vi.advanceTimersByTime(ONE_MINUTE_IN_MS);
    expect((await authAttempt(app, SIGN_IN_ROUTE_PATH, '2001:db8:0:1::1')).status).toBe(400);
  } finally {
    vi.useRealTimers();
  }
});

it('ignores client-supplied IP headers when there is no trusted proxy', async () => {
  const app = testApp(false, DEFAULT_APPLICATION_CONFIG.COLLECTION_BODY_TIMEOUT_MS);

  const requests = await Promise.all(
    Array.from({ length: 6 }, (_, index) => authAttempt(app, SIGN_IN_ROUTE_PATH, `192.0.2.${index + 1}`)),
  );

  expect(requests.map(response => response.status)).toEqual([400, 400, 400, 400, 400, 429]);
});

it('keeps sign-up and sign-in on separate request budgets', async () => {
  const app = testApp(true, DEFAULT_APPLICATION_CONFIG.COLLECTION_BODY_TIMEOUT_MS);
  const ip = '192.0.2.1';
  await Promise.all(Array.from({ length: 5 }, () => authAttempt(app, SIGN_UP_ROUTE_PATH, ip)));

  const limited = await authAttempt(app, SIGN_UP_ROUTE_PATH, ip);
  expect(limited.status).toBe(429);
  expect(limited.headers.get('Retry-After')).toBe('3600');
  expect((await authAttempt(app, SIGN_IN_ROUTE_PATH, ip)).status).toBe(400);
});

it('rejects a request exceeding the ordinary JSON byte limit before routing', async () => {
  const response = await testApp(false, DEFAULT_APPLICATION_CONFIG.COLLECTION_BODY_TIMEOUT_MS).request(
    SIGN_IN_ROUTE_PATH,
    {
      method: 'POST',
      body: 'x'.repeat(256 * 1024 + 1),
    },
  );

  expect(response.status).toBe(413);
});

it('cancels a request stream when it does not finish before the body deadline', async () => {
  const cancel = vi.fn<() => void>();
  const body = new ReadableStream<Uint8Array>({ cancel });

  const init = {
    method: 'POST',
    body,
    duplex: 'half',
  };

  const request = new Request(`https://api.example.com${SIGN_IN_ROUTE_PATH}`, init);

  const response = await testApp(false, 10).request(request);
  expect(response.status).toBe(408);
  expect(cancel).toHaveBeenCalledOnce();
});

it('treats DEBUG=false as disabled and refuses debug mode in production', () => {
  const production = {
    NODE_ENV: 'production',
    DATABASE_URL: 'postgresql://localhost/test',
    BETTER_AUTH_URL: 'https://api.example.com',
    SCRYDEX_CLIENT: 'real',
    SCRYDEX_API_KEY: 'test-only',
    SCRYDEX_TEAM_ID: 'test-only',
  };

  expect(EnvSchema.parse({ ...production, DEBUG: 'false' }).DEBUG).toBe(false);
  expect(EnvSchema.safeParse({ ...production, DEBUG: 'true' }).success).toBe(false);
});

it('uses the existing Scrydex environment by default and validates opt-in TCGGraph settings', () => {
  const production = {
    NODE_ENV: 'production',
    DATABASE_URL: 'postgresql://localhost/test',
    BETTER_AUTH_URL: 'https://api.example.com',
    SCRYDEX_CLIENT: 'real',
    DEBUG: 'false',
  };

  expect(
    EnvSchema.parse({
      ...production,
      SCRYDEX_API_KEY: 'test-only',
      SCRYDEX_TEAM_ID: 'test-only',
    }).CARD_DATA_PROVIDER,
  ).toBe(CARD_DATA_PROVIDER_MAP.SCRYDEX);

  const optIn = { ...production, CARD_DATA_PROVIDER: CARD_DATA_PROVIDER_MAP.TCGGRAPH };
  expect(EnvSchema.safeParse(optIn).success).toBe(false);
  expect(
    EnvSchema.parse({
      ...optIn,
      TCGGRAPH_API_KEY: 'test-only',
      TCGGRAPH_CATALOG_PATH: 'fixture.sqlite',
    }).CARD_DATA_PROVIDER,
  ).toBe(CARD_DATA_PROVIDER_MAP.TCGGRAPH);
});
