import { drizzleAdapter } from '@better-auth/drizzle-adapter/relations-v2';
import { APIError, betterAuth, type BetterAuthOptions } from 'better-auth';
import { bearer, jwt } from 'better-auth/plugins';
import { z } from 'zod';

import type { Auth, VerificationMailer } from '../../auth/client.ts';
import { BETTER_AUTH_BASE_PATH, RESEND_VERIFICATION_PATH, VERIFY_EMAIL_PATH } from '../../auth/constants.ts';
import type { ApplicationConfig } from '../../config.ts';
import { ONE_DAY_IN_SECONDS, ONE_MINUTE_IN_SECONDS } from '../../constants/time.ts';
import type { Database } from '../../db/index.ts';
import * as schema from '../../db/schema/index.ts';
import { TRUSTED_CLIENT_IP_HEADER } from '../../trusted-client-ip.ts';

const TRUSTED_ORIGINS = ['tcg://'];
const MAX_VERIFICATION_RESENDS_PER_WINDOW = 3;
const AccessTokenClaimsSchema = z.object({ sid: z.string().nonempty(), sub: z.string().nonempty(), exp: z.number() });

export function createBetterAuth(
  db: Database,
  config: ApplicationConfig,
  secret?: string,
  verificationMailer?: VerificationMailer,
) {
  const emailVerification: NonNullable<BetterAuthOptions['emailVerification']> = {
    sendOnSignUp: config.REQUIRE_EMAIL_VERIFICATION,
    autoSignInAfterVerification: false,
    expiresIn: ONE_DAY_IN_SECONDS,
  };

  if (verificationMailer != null) {
    emailVerification.sendVerificationEmail = async ({ user, token }) => {
      const url = new URL(`${BETTER_AUTH_BASE_PATH}${VERIFY_EMAIL_PATH}`, config.BETTER_AUTH_URL);
      url.searchParams.set('token', token);
      await verificationMailer({ email: user.email, url });
    };
  }

  return betterAuth({
    secret,
    baseURL: config.BETTER_AUTH_URL,
    database: drizzleAdapter(db, { provider: 'pg', schema }),
    emailAndPassword: {
      enabled: true,
      autoSignIn: !config.REQUIRE_EMAIL_VERIFICATION,
      disableSignUp: config.REQUIRE_EMAIL_VERIFICATION && verificationMailer == null,
    },
    emailVerification,
    user: {
      additionalFields: {
        emailVerificationRequired: {
          type: 'boolean',
          defaultValue: config.REQUIRE_EMAIL_VERIFICATION,
          input: false,
          returned: false,
        },
      },
    },
    // The browser route requires a confirmation POST before calling the internal verification API.
    disabledPaths: [VERIFY_EMAIL_PATH],
    logger: { disabled: true },
    rateLimit: {
      enabled: !config.IS_TEST,
      customRules: {
        [RESEND_VERIFICATION_PATH]: { window: ONE_MINUTE_IN_SECONDS, max: MAX_VERIFICATION_RESENDS_PER_WINDOW },
      },
    },
    databaseHooks: {
      session: {
        create: {
          before: async session => {
            const user = await db.query.user.findFirst({
              columns: { emailVerified: true, emailVerificationRequired: true },
              where: { id: session.userId },
            });

            if (user == null || (user.emailVerificationRequired && !user.emailVerified)) {
              throw APIError.from('FORBIDDEN', {
                code: 'EMAIL_NOT_VERIFIED',
                message: 'Verify your email address before signing in.',
              });
            }
          },
        },
      },
    },
    trustedOrigins: TRUSTED_ORIGINS,
    advanced: { ipAddress: { ipAddressHeaders: config.TRUST_PUBLIC_PROXY ? [TRUSTED_CLIENT_IP_HEADER] : [] } },
    session: {
      expiresIn: ONE_DAY_IN_SECONDS * config.BETTER_AUTH_SESSION_EXPIRY_DAYS,
      updateAge: ONE_DAY_IN_SECONDS * config.BETTER_AUTH_SESSION_UPDATE_AGE_DAYS,
    },
    basePath: BETTER_AUTH_BASE_PATH,
    plugins: [
      bearer(),
      jwt({
        jwt: {
          issuer: config.BETTER_AUTH_URL,
          audience: config.BETTER_AUTH_URL,
          expirationTime: `${config.JWT_EXPIRY_HOURS}h`,
          definePayload: async ({ user, session }) => ({
            sid: session.id,
            email: user.email,
            name: user.name,
            emailVerified: user.emailVerified,
            sessionExpiresAt: Math.floor(session.expiresAt.getTime() / 1000),
            sessionCreatedAt: Math.floor(session.createdAt.getTime() / 1000),
            sessionUpdatedAt: Math.floor(session.updatedAt.getTime() / 1000),
          }),
        },
      }),
    ],
  });
}

export function createAuth(
  db: Database,
  config: ApplicationConfig,
  secret?: string,
  verificationMailer?: VerificationMailer,
): Auth {
  const auth = createBetterAuth(db, config, secret, verificationMailer);

  return {
    handler: request => auth.handler(request),
    api: { getSession: options => auth.api.getSession(options) },
    async hasActiveAccessToken(token, userId) {
      const { payload } = await auth.api.verifyJWT({ body: { token } });
      const claims = AccessTokenClaimsSchema.safeParse(payload);

      if (!claims.success || claims.data.sub !== userId) {
        return false;
      }

      const session = await db.query.session.findFirst({
        columns: { id: true },
        where: { id: claims.data.sid, userId, expiresAt: { gt: new Date() } },
      });

      return session != null;
    },
    confirmEmail: token => auth.api.verifyEmail({ query: { token }, asResponse: true }),
    verificationKeys: () => db.query.jwks.findMany({ columns: { id: true, publicKey: true } }),
  };
}
