import { drizzleAdapter } from '@better-auth/drizzle-adapter/relations-v2';
import { betterAuth } from 'better-auth';
import { bearer, jwt } from 'better-auth/plugins';
import { z } from 'zod';

import type { Auth } from '../../auth/client.ts';
import { BETTER_AUTH_BASE_PATH } from '../../auth/constants.ts';
import type { ApplicationConfig } from '../../config.ts';
import { ONE_DAY_IN_SECONDS } from '../../constants/time.ts';
import type { Database } from '../../db/index.ts';
import * as schema from '../../db/schema/index.ts';
import { TRUSTED_CLIENT_IP_HEADER } from '../../trusted-client-ip.ts';

const TRUSTED_ORIGINS = ['tcg://'];
const AccessTokenClaimsSchema = z.object({ sid: z.string().nonempty(), sub: z.string().nonempty(), exp: z.number() });

export function createBetterAuth(db: Database, config: ApplicationConfig, secret?: string) {
  return betterAuth({
    secret,
    baseURL: config.BETTER_AUTH_URL,
    database: drizzleAdapter(db, { provider: 'pg', schema }),
    // The provider can embed emails and database errors in its raw messages.
    logger: { disabled: !config.DEBUG },
    emailAndPassword: { enabled: true, requireEmailVerification: false },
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

export function createAuth(db: Database, config: ApplicationConfig, secret?: string): Auth {
  const auth = createBetterAuth(db, config, secret);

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
    verificationKeys: () => db.query.jwks.findMany({ columns: { id: true, publicKey: true } }),
  };
}
