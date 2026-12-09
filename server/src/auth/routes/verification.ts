import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { ErrorResponseSchema, ValidationErrorResponseSchema } from '@tcg/http/error-schemas';
import { ServiceUnavailable } from '@tcg/http/exceptions';
import { MIME_TYPES } from '@tcg/http/mime';
import type { openAPIRouterFactory } from '@tcg/http/open-api';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import { bodyLimit } from 'hono/body-limit';
import { html } from 'hono/html';
import { z } from 'zod';

import { BYTES_PER_KB } from '../../constants/size.ts';
import type { HonoContext, HonoEnvironment } from '../../context.ts';
import {
  AUTH_OPENAPI_TAG,
  BETTER_AUTH_BASE_PATH,
  BETTER_AUTH_RETRY_AFTER_HEADER,
  RESEND_VERIFICATION_PATH,
  VERIFY_EMAIL_PATH,
} from '../constants.ts';

const VERIFICATION_FORM_MAX_BYTES = 4 * BYTES_PER_KB;
const VERIFICATION_TOKEN_MAX_LENGTH = 2_048;

const verificationToken = z
  .string()
  .max(VERIFICATION_TOKEN_MAX_LENGTH)
  .regex(/^[\w-]+\.[\w-]+\.[\w-]+$/);

const resendAccepted = { status: 'accepted' } as const;

const resendRoute = createRoute({
  method: 'post',
  path: RESEND_VERIFICATION_PATH,
  tags: [AUTH_OPENAPI_TAG],
  summary: 'Request another verification email',
  request: { body: { required: true, content: { [MIME_TYPES.JSON]: { schema: z.object({ email: z.email() }) } } } },
  responses: {
    [CONTENTFUL_STATUS_CODES.ACCEPTED]: {
      description: 'Request accepted',
      content: { [MIME_TYPES.JSON]: { schema: z.object({ status: z.literal(resendAccepted.status) }) } },
    },
    [CONTENTFUL_STATUS_CODES.BAD_REQUEST]: {
      description: 'Invalid email address',
      content: { [MIME_TYPES.JSON]: { schema: ValidationErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.TOO_MANY_REQUESTS]: {
      description: 'Too many verification requests',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
    [CONTENTFUL_STATUS_CODES.SERVICE_UNAVAILABLE]: {
      description: 'Verification email is temporarily unavailable',
      content: { [MIME_TYPES.JSON]: { schema: ErrorResponseSchema } },
    },
  },
});

export function createResendVerificationRoute() {
  return defineOpenAPIRoute<HonoEnvironment, typeof resendRoute>({
    route: resendRoute,
    handler: async c => {
      const { email } = c.req.valid('json');
      const headers = new Headers(c.req.raw.headers);
      headers.delete('Authorization');
      headers.delete('Cookie');
      headers.delete('Content-Length');

      const request = new Request(c.req.url, {
        method: 'POST',
        headers,
        body: JSON.stringify({ email: email.toLowerCase() }),
      });

      const response = await c.get('auth').handler(request);

      if (response.status === CONTENTFUL_STATUS_CODES.TOO_MANY_REQUESTS) {
        const retryAfter = response.headers.get('Retry-After') ?? response.headers.get(BETTER_AUTH_RETRY_AFTER_HEADER);

        if (retryAfter != null) {
          c.header('Retry-After', retryAfter);
        }

        return c.json(
          { code: 'TOO_MANY_REQUESTS', message: 'Please wait before requesting another link.' },
          CONTENTFUL_STATUS_CODES.TOO_MANY_REQUESTS,
        );
      }

      if (!response.ok) {
        throw new ServiceUnavailable(c, {
          code: 'VERIFICATION_UNAVAILABLE',
          message: 'Verification email is temporarily unavailable.',
        });
      }

      return c.json(resendAccepted, CONTENTFUL_STATUS_CODES.ACCEPTED);
    },
  });
}

export function registerVerificationPage(router: ReturnType<typeof openAPIRouterFactory<HonoEnvironment>>) {
  router.get(VERIFY_EMAIL_PATH, c => {
    const token = verificationToken.safeParse(c.req.query('token'));

    if (!token.success) {
      return invalidLink(c);
    }

    const action = `${BETTER_AUTH_BASE_PATH}${VERIFY_EMAIL_PATH}`;

    return verificationPage(
      c,
      'Confirm your Mintomo email address',
      html`
        <p>Confirm this address to finish creating your account.</p>
        <form method="post" action="${action}">
          <input type="hidden" name="token" value="${token.data}" />
          <button type="submit">Confirm email address</button>
        </form>
      `,
      CONTENTFUL_STATUS_CODES.OK,
    );
  });

  router.post(VERIFY_EMAIL_PATH, bodyLimit({ maxSize: VERIFICATION_FORM_MAX_BYTES }), async c => {
    const body = await c.req.parseBody();
    const token = verificationToken.safeParse(body.token);

    if (!token.success) {
      return invalidLink(c);
    }

    const result = await c.get('auth').confirmEmail(token.data);

    if (!result.ok) {
      return invalidLink(c);
    }

    return verificationPage(
      c,
      'Email verified',
      html`<p>Return to Mintomo and sign in.</p>`,
      CONTENTFUL_STATUS_CODES.OK,
    );
  });
}

function invalidLink(c: HonoContext) {
  return verificationPage(
    c,
    'Verification link unavailable',
    html`<p>Return to Mintomo and request a new verification link.</p>`,
    CONTENTFUL_STATUS_CODES.BAD_REQUEST,
  );
}

function verificationPage(
  c: HonoContext,
  title: string,
  content: ReturnType<typeof html>,
  status: typeof CONTENTFUL_STATUS_CODES.OK | typeof CONTENTFUL_STATUS_CODES.BAD_REQUEST,
) {
  c.header('Cache-Control', 'no-store');
  c.header('Referrer-Policy', 'no-referrer');
  c.header(
    'Content-Security-Policy',
    "default-src 'none'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
  );

  return c.html(
    html`<!doctype html>
      <html lang="en">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>${title}</title>
        </head>
        <body>
          <main>
            <h1>${title}</h1>
            ${content}
          </main>
        </body>
      </html>`,
    status,
  );
}
