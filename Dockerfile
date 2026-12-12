ARG NODE_VERSION=26
ARG PNPM_VERSION=12.21.0

FROM ghcr.io/pnpm/pnpm:${PNPM_VERSION} AS dependencies

WORKDIR /app

COPY package.json pnpm-workspace.yaml pnpm-lock.yaml ./
COPY server/package.json ./server/package.json
COPY packages/crypto/package.json ./packages/crypto/package.json
COPY packages/drizzle-extensions/package.json ./packages/drizzle-extensions/package.json
COPY packages/domain/package.json ./packages/domain/package.json
COPY packages/pagination/package.json ./packages/pagination/package.json
COPY packages/card-search/package.json ./packages/card-search/package.json
COPY packages/http/package.json ./packages/http/package.json
COPY packages/scrydex/package.json ./packages/scrydex/package.json
COPY packages/tcggraph/package.json ./packages/tcggraph/package.json
RUN pnpm install --prod --frozen-lockfile --ignore-scripts

FROM node:${NODE_VERSION}-trixie-slim AS node-binary
RUN install -D -m 0644 "$(find /usr/lib -name libatomic.so.1 -print -quit)" /runtime-libs/libatomic.so.1 \
    && dpkg-query --status libatomic1 > /runtime-libs/libatomic1

# Debian 13 provides the same libc ABI as the official Node build.
FROM gcr.io/distroless/cc-debian13:nonroot@sha256:46bae1955087b0be4992274c775bbc94896c664fad4a45c0ab0cbbb6d4cf47ea AS base
COPY --from=node-binary /usr/local/bin/node /usr/local/bin/node
COPY --from=node-binary /runtime-libs/libatomic.so.1 /usr/lib/libatomic.so.1
COPY --from=node-binary /runtime-libs/libatomic1 /var/lib/dpkg/status.d/libatomic1

ENV NODE_ENV=production
WORKDIR /app

COPY --from=dependencies /app/node_modules ./node_modules
COPY --from=dependencies /app/server/node_modules ./server/node_modules
COPY --from=dependencies /app/packages/http/node_modules ./packages/http/node_modules
COPY packages/crypto/package.json ./packages/crypto/package.json
COPY packages/drizzle-extensions/package.json ./packages/drizzle-extensions/package.json
COPY packages/domain/package.json ./packages/domain/package.json
COPY packages/pagination/package.json ./packages/pagination/package.json
COPY packages/card-search/package.json ./packages/card-search/package.json
COPY packages/http/package.json ./packages/http/package.json
COPY packages/crypto/src ./packages/crypto/src
COPY --from=dependencies /app/packages/drizzle-extensions/node_modules ./packages/drizzle-extensions/node_modules
COPY packages/drizzle-extensions/src ./packages/drizzle-extensions/src
COPY packages/domain/src ./packages/domain/src
COPY --from=dependencies /app/packages/pagination/node_modules ./packages/pagination/node_modules
COPY packages/pagination/src ./packages/pagination/src
COPY --from=dependencies /app/packages/card-search/node_modules ./packages/card-search/node_modules
COPY packages/card-search/src ./packages/card-search/src
COPY packages/http/src ./packages/http/src
COPY --from=dependencies /app/packages/scrydex/node_modules ./packages/scrydex/node_modules
COPY --from=dependencies /app/packages/tcggraph/node_modules ./packages/tcggraph/node_modules
COPY packages/scrydex/package.json ./packages/scrydex/package.json
COPY packages/tcggraph/package.json ./packages/tcggraph/package.json
COPY packages/scrydex/src ./packages/scrydex/src
COPY packages/tcggraph/src ./packages/tcggraph/src
COPY package.json ./
COPY config/card-search-rules.json config/card-languages.json ./config/
COPY server/src ./server/src
COPY scripts/check-server-image-health.ts ./server/scripts/check-health.ts

USER nonroot
EXPOSE 8080

FROM base AS migration
COPY server/drizzle ./server/drizzle
COPY server/scripts/migrate.ts server/scripts/check-deployment.ts server/scripts/check-migrations.ts server/scripts/deployment-database.ts ./server/scripts/
WORKDIR /app/server
CMD ["node", "--help"]

FROM base AS runtime
COPY --from=card-catalog --chmod=0444 /catalog.sqlite ./server/catalog.sqlite
COPY scripts/check-server-image-runtime.ts ./server/scripts/check-runtime.ts
CMD ["node", "server/src/index.ts"]
