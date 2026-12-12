# Development

[Back to README](../README.md)

## Tools and first setup

Use the repository root for commands and prefer the [justfile](../justfile)
recipes. Use `pnpm` for Node work. Tool versions live in [mise.toml](../mise.toml):
Node 26, Swift 6.4, and pnpm 12.5.1. Install `just` and Docker with Compose too.
macOS with Xcode is required for app builds and tests.

```sh
just
cp .env.example .env    # first setup only
just prepare
pnpm exec auth secret
```

Put the generated secret in `.env` as `BETTER_AUTH_SECRET`. `just prepare`
installs workspace dependencies and Husky hooks; Xcode resolves Swift packages
when opening/building the app. The pre-commit hook runs lint-staged, which can
format staged files.

The root `.env` is ignored by Git and loaded/exported by `just`. It provides
configuration to recipes that run from `server/`; use recipes rather than assuming
a direct Node invocation loads it.

## Git worktrees

Create a worktree with one command. The recipe uses namu from `PATH`, installing
it through Homebrew automatically when missing. Existing installations are kept;
Homebrew is required only for automatic installation.

```sh
just create-worktree feature/cards
just create-worktree feature/pricing --base feature/cards
just create-worktree feature/release --base origin/release
```

Namu fetches the remote's advertised default branch before branching. It selects
`origin`, or the sole remote; use `--remote upstream` to choose another remote.
An explicit `--base` uses the exact local ref without fetching. The new branch
must not already exist. Checkouts live at the main checkout's
`.agents/worktrees/<branch>`, even when invoked from another linked checkout.
For example, `feature/cards` lands in `.agents/worktrees/feature/cards`.

Inside Herdr or Rex, namu automatically opens and focuses the checkout through
that integration. To keep the current workspace selected, use:

```sh
just create-worktree feature/cards --no-focus
```

Namu reads `.namu.toml` and `.worktreeinclude` from the invoking checkout. It copies
that checkout's ignored `.env` before running `just setup-worktree` in the new
checkout. Setup preserves credentials and allocates separate local ports and a
Compose project name. If no `.env` was copied, setup falls back to the main
checkout's `.env`. The selected base must contain the setup recipe and supporting
scripts. Dependencies are not installed and services are not started automatically.

If setup fails, the branch and checkout remain available. Fix the reported issue
and retry from the original source checkout:

```sh
namu setup feature/cards
```

You can also run `just setup-worktree` directly inside the new checkout. Opening
an existing checkout does not rerun setup. Once namu is available, use it directly
to open or list worktrees:

```sh
namu open feature/cards
namu list
```

From the main checkout or another worktree, remove a finished checkout with:

```sh
just cleanup-worktree feature/cards
```

Cleanup also ensures namu is installed, then delegates to `namu delete`. It retains
the branch and refuses tracked changes, untracked files, locked worktrees, and
removal of the main or invoking checkout. It can remove registered linked
checkouts outside `.agents/worktrees`, including those created by other tools.
Ignored files such as `.env` are deleted with the checkout. Stop checkout-specific
services first; cleanup does not stop containers or delete their volumes. Existing
worktrees require no migration.

## Local server and services

```sh
just dev-server
```

The recipe installs Node dependencies, starts Compose services, initializes the
Garage bucket and access key, runs migrations, and starts the server in watch
mode with debugging enabled. Stop the foreground server with Ctrl-C. Manage
sidecars separately:

```sh
just start-services    # PostgreSQL and Garage; initialize the image bucket
just migrate           # apply committed migrations
just stop-services     # remove service containers; named volumes retain data
```

Default host ports are API `8080`, PostgreSQL `5432`, and Garage S3 `9000`.
`GET /health/ping` returns `{"message":"PONG"}`; it is a liveness endpoint and does
not check database or storage connectivity. Swagger UI is at `/doc`, with contracts
at `/spec.json` and `/spec.yaml`.

The [dev container](../.devcontainer/README.md) provides a Linux environment for
server work and Swift formatting. Its database and storage are sidecars with
container-specific connection settings. Start/stop services with the root
recipes, and manage the dev container from the host with `devcontainer-*` recipes.
Run app checks on macOS.

## Configuration

[.env.example](../.env.example) is the local starting point.
[server/src/env.ts](../server/src/env.ts) defines validated server settings and
defaults; Better Auth also reads `BETTER_AUTH_SECRET`.

| Setting                                                            | Purpose / default                                                                                                            |
| ------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| `PORT`                                                             | HTTP port; `8080`, accepted range `1000`–`9999`                                                                              |
| `DATABASE_URL`                                                     | PostgreSQL connection; local value supplied by `.env.example` or `just`                                                      |
| `BETTER_AUTH_URL`                                                  | Auth base URL and generated OpenAPI server URL; root recipes default to `http://localhost:$PORT`                             |
| `BETTER_AUTH_SECRET`                                               | Auth secret; replace the example value with generated secret material                                                        |
| `PUBLIC_BASE_URL`                                                  | Base URL for image proxy links; defaults to `BETTER_AUTH_URL`                                                                |
| `MODE`                                                             | `SERVER` normally; `TEST` is used by tests                                                                                   |
| `DEBUG`, `LOG_LEVEL`                                               | Debug output and logging verbosity; environment-schema defaults are `false` and `info`, while `dev-server` enables debugging |
| `BETTER_AUTH_SESSION_EXPIRY_DAYS`                                  | Session lifetime; `30`                                                                                                       |
| `BETTER_AUTH_SESSION_UPDATE_AGE_DAYS`                              | Session update interval; `1`                                                                                                 |
| `JWT_EXPIRY_DAYS`                                                  | API JWT lifetime; `7`                                                                                                        |
| `CARD_IMPORT_BATCH_SIZE`                                           | Cards per database batch during import; `100`, positive integer; independent of API pagination                               |
| `CARD_IMPORT_PURCHASE_BATCH_SIZE`                                  | Purchase rows per database insert during import; `1000`, positive integer                                                    |
| `SCRYDEX_CLIENT`                                                   | `static` by default; use `real` for live pricing                                                                             |
| `SCRYDEX_API_KEY`, `SCRYDEX_TEAM_ID`                               | Both required when `SCRYDEX_CLIENT=real`                                                                                     |
| `SCRYDEX_BASE_URL`                                                 | Provider base URL; `https://api.scrydex.com`                                                                                 |
| `SCRYDEX_REQUEST_TIMEOUT_MS`                                       | Provider request timeout; `8000`                                                                                             |
| `PRICING_LOCK_TIMEOUT_MS`                                          | Maximum wait for a pricing advisory lock; `12000`                                                                            |
| `OBJECT_STORAGE_ENDPOINT`                                          | Local Garage URL; omit for AWS S3 endpoint discovery                                                                         |
| `OBJECT_STORAGE_REGION`, `OBJECT_STORAGE_BUCKET`                   | `us-east-1` and `tcg-card-images`                                                                                            |
| `OBJECT_STORAGE_ACCESS_KEY_ID`, `OBJECT_STORAGE_SECRET_ACCESS_KEY` | Required to serve the API; local examples match Garage initialization                                                        |
| `OBJECT_STORAGE_FORCE_PATH_STYLE`                                  | `true`; configure for the selected S3 provider                                                                               |
| `OBJECT_STORAGE_REQUEST_TIMEOUT_MS`, `OBJECT_STORAGE_MAX_ATTEMPTS` | Storage request timeout `5000` and SDK attempts `2`                                                                          |

Image worker limits, lease durations, and retry settings are listed in
`server/src/env.ts` and explained in [card images](../server/docs/card-images.md).
The sample storage credentials and single-node Garage configuration are for local
development. Configure your own database, auth secret, storage credentials,
bucket, and public URLs for a deployed environment.

Static pricing uses canned cards and synthetic search matches, with separate
cache identities from the live provider. It does not require Scrydex credentials
or make pricing-provider requests. Some sample image URLs use `images.example.com`,
so static pricing does not guarantee downloadable card art. See the
[API guide](../server/docs/api.md#pricing-behavior) for pricing semantics.

### Ports and worktrees

When changing host ports, keep connection URLs aligned: `TCG_DB_PORT` with
`DATABASE_URL`, `TCG_STORAGE_PORT` with `OBJECT_STORAGE_ENDPOINT`, and `PORT` with
`BETTER_AUTH_URL`. Update `PUBLIC_BASE_URL` too when explicitly set. The app's
compiled URL is configured separately; changing `.env` alone does not redirect it.

`just create-worktree` runs setup automatically through `.namu.toml`. For a
checkout created with plain Git or another tool, run `just setup-worktree` from
that checkout's root.

`just setup-worktree` uses Bash for checkout preparation, locking, and atomic
`.env` replacement. `configure-worktree-env.ts` parses the environment, reserves
peer ports, and allocates a free port set.

`.worktreeinclude` selects `.env` for tools that support copying ignored files.
Plain Git does not copy it. If the new checkout has no `.env`, setup uses the
main checkout's `.env`; if neither exists, create or copy one and retry.
Setup preserves credentials and assigns matching API, database, and storage ports
plus a unique Compose project name. It requires local connection URLs and does
not install dependencies or start services. Run it from the host before starting
a dev container, whose internal connection URLs use service names.

Repeated setup preserves an already complete, unique configuration, including
while its services are running. Copied configurations sharing ports or a Compose
project with another registered checkout receive new values. Setup uses a shared
Git-directory lock; concurrent setup fails with retry instructions. After an
interrupted process, remove the reported lock only when no setup is running.

See [the setup entry point](../scripts/setup-worktree.sh) and
[its environment helper](../scripts/configure-worktree-env.ts).

## Changing the database or API

For a database change, edit schemas under `server/src/db/schema/`, then:

```sh
just make-migrations
just migrate
```

Review and commit the generated migration SQL and Drizzle metadata under
`server/drizzle/` with the schema change. `just make-auth-tables` regenerates
Better Auth's schema from its configuration; review that output before generating
a migration.

### Squashing migrations without resetting data

Run `just squash-migrations` in an interactive terminal. Select the first and
last migration numbers in the inclusive range, review the replacement name,
and confirm. Migrations outside that range remain unchanged. The recipe only
changes migration files; it does not connect to or reset a database.

The replacement preserves the selected SQL in order, including custom data
migrations, and keeps the final schema snapshot. Original SQL and migration
identities are retained in `server/drizzle/compatibility/manifest.json`.
Review and commit that archive together with the replacement and removed
migration folders. Keep the archive in future releases: databases deployed
before a squash need it to catch up, including across repeated squashes.
Squashing reduces the active migration count, not the archived SQL size.

Use `just migrate` on every database after deploying these changes. It validates
recorded migration identities, applies only missing steps to databases partway
through a squash, and adopts completed squashes without replaying their SQL.
Fresh databases apply the combined SQL normally. Catch-up and migration
bookkeeping run in one transaction; concurrent runs serialize using a PostgreSQL
advisory lock. Unknown, edited, or inconsistent applied history fails without
guessing which migrations ran. Restore matching files to resolve that failure.
Do not use `drizzle-kit migrate` or the raw ORM migrator against an existing
database after squashing; they do not reconcile the archived history.

Apply this tooling release before using it to squash deployed migrations.
Deploy the archive and replacement together, and use this release's migration
runner for the deployment. The runner preserves the intended behavior of
pending migrations; it cannot make destructive SQL inside an existing migration
non-destructive. Do not edit migration files while a squash is running.

Squashes stage changes under `server/.drizzle-squash/` and retain originals
until publication succeeds. If interrupted, commands stop and print recovery
instructions. Ensure no squash process is running, inspect `drizzle/`, `staged/`
and `original/`, restore `original/` to `server/drizzle/` if that directory is
missing, and remove the workspace only after recovering a complete history.

For an API contract change, update routes/schemas and regenerate the Swift client's
committed contract:

```sh
just download-spec
just check-spec
```

These recipes instantiate the app and generate the spec in process; they do not
start an HTTP server. They set the spec base URL to `http://localhost:8080` for
reproducible output. Xcode's OpenAPI generator builds Swift types from the YAML.
See [app development](../app/README.md#api-contract-and-server-url) for the client
workflow. Read [logging](../server/docs/logging.md) before adding server events.

## Production server image

```sh
just build-server-image    # builds tcg-server:local using versions from mise.toml
just test-server-image     # builds the image, checks liveness and runtime contents
```

The root [Dockerfile](../Dockerfile) installs production Node dependencies in a
separate stage and runs the TypeScript server directly as the non-root `node`
user. It exposes port 8080; supply configuration at runtime and publish the port
in your deployment. The image does not bundle `.env` or run migrations.

Configure `DATABASE_URL`, `BETTER_AUTH_URL`, `BETTER_AUTH_SECRET`, storage
credentials, region/bucket, and an endpoint when required by your S3 provider.
Enable live Scrydex explicitly if desired. Apply `just migrate` separately against
the target database before deploying changes that require migrations. The image
smoke test disables the worker and checks `/health/ping`; it does not verify
database, storage, or live-provider connectivity.

## Verification and CI

Run `just quality` first while iterating. For code changes, run the matching
aggregate last: `just ready-server` for server-only changes, `just ready-app` for
app-only changes, or `just ready` for both. Documentation-only changes may skip
these aggregates.

| Recipe                                                 | Coverage                                                                            |
| ------------------------------------------------------ | ----------------------------------------------------------------------------------- |
| `just quality`                                         | OpenAPI freshness, version synchronization, formatting, lint, and TypeScript checks |
| `just quality-server`                                  | Server OpenAPI, JS formatting/lint, and server typecheck                            |
| `just quality-app`                                     | Strict Swift formatting                                                             |
| `just lint`, `just format-check`, `just typecheck`     | Narrower checks during iteration                                                    |
| `just test-server`                                     | Vitest; real PostgreSQL and Garage started by Testcontainers                        |
| `just test-server-image`                               | Production Docker build and isolated liveness/runtime smoke test                    |
| `just test-app-macos`, `just test-app-ios`             | Xcode scheme tests on each platform                                                 |
| `just test-snapshots-macos`, `just test-snapshots-ios` | Screen and image-view snapshot suites                                               |
| `just test`                                            | Server and image smoke test, both app platforms, and repository script tests        |
| `just format`                                          | Apply JS and Swift formatting                                                       |

Repository script tests use Vitest without Docker or Xcode after installing
workspace dependencies:

```sh
just test-scripts   # all repository script tests
pnpm test:watch      # watch script tests
```

Root Vitest commands discover only `scripts/**/*.test.ts`; server tests keep
their separate configuration and setup.

Server tests create isolated databases and buckets via shared test fixtures and
unset live Scrydex credentials. They need a working Docker daemon, but do not need
the development server or Compose services running. Swift client tests use
controlled transports; screen snapshots use preview dependencies.

Always use `just test-app-ios` or `just test-snapshots-ios` for iOS tests. Their
wrapper serializes the shared CoreSimulator device locally. Automation agents must
run simulator recipes outside a filesystem sandbox. Use `just app-destinations`
to inspect destinations, and set `TCG_APP_IOS_TEST_DESTINATION` if needed. The local
default is `platform=iOS Simulator,OS=27.0,name=TCG Test iPhone`. Set
`TCG_APP_CODE_SIGNING_ALLOWED=YES` if signed test builds are needed; the recipes
default to unsigned builds (`NO`).

[CI](../.github/workflows/ci.yml) detects affected areas for PRs. Server,
infrastructure, and general repository tooling checks run on Linux. macOS app
tests, iOS snapshots, and the separate macOS release tooling check run on
`xcode-27`. Pushes to `main` run both areas. The
[affected-area configuration](../.github/config/affected-areas.conf)
determines which paths trigger each job. On PRs, files ending in `.md` do not
trigger server or app checks, including bundled app help resources. Markdown-only
PRs run only change detection; mixed PRs run checks for their non-Markdown changes.

### Snapshot failures

Download the failure artifact from the affected GitHub Actions run:

```sh
gh run download <run-id> -n macos-snapshot-failures
gh run download <run-id> -n ios-snapshot-failures
```

The collector reads persistent `.snapshot-failures/` output, macOS/simulator
temporary files, and new references. iOS CI also passes an `.xcresult` bundle so
its reference, failure, and diff attachments are exported under `attachments/`.

Artifacts are uploaded on failure and retained for seven days. Compare the taken
PNG with the committed reference under the suite's `__Snapshots__` directory
before recording a new baseline. Artifacts also include new untracked references
and runner/Xcode versions. Name suites `…SnapshotTests` so the collector finds
them. Record on CI's destination: `xcode-27` for macOS and `iPhone 17` on iOS 27.0
for iOS, then rerun CI after committing reviewed references.

## Troubleshooting

- **Server refuses to start:** check the two object-storage credential settings,
  copy the matching local settings from `.env.example`, and run
  `just start-services`. Check endpoint and bucket configuration too.
- **Database connection fails:** verify Docker is running, services are healthy,
  `DATABASE_URL` matches the published PostgreSQL port, and migrations are applied.
- **App cannot reach the API:** check the compiled OpenAPI server URL. Physical
  devices cannot use the Mac's `localhost`; see the [app guide](../app/README.md).
- **Pricing looks artificial or images are absent:** the default provider is
  static. Use `SCRYDEX_CLIENT=real` with both credentials for live data.
- **OpenAPI check fails:** run `just download-spec`, inspect the contract diff,
  and commit it alongside the endpoint/client change.
- **iOS destination is unavailable:** run `just app-destinations` and configure
  `TCG_APP_IOS_TEST_DESTINATION` to match an installed simulator.

### Opt in to TCGGraph

The existing server environment continues to select Scrydex. To try the
TCGGraph catalog and pricing for Pokémon and One Piece in staging. Its HTTP
transport and response schemas live in the `@tcg/tcggraph` workspace package.

1. Set `TCGGRAPH_API_KEY` in your shell and run
   `just build-tcggraph-catalog /tmp/tcggraph.sqlite`. The output path must be
   new. The build uses the existing game language list and spends API credits.
2. Mount that artifact read-only in the server container. Set
   `CARD_DATA_PROVIDER=tcggraph` and set `TCGGRAPH_CATALOG_PATH` to its path
   inside the container. Supply `TCGGRAPH_API_KEY` through the server's secret
   environment. TCGGraph mode can start without Scrydex credentials.
3. For existing collections, pass a reviewed JSON file as the second build
   argument. Each entry contains `game` (`pokemon` or `one_piece`),
   `scrydexId`, and `tcgGraphId`. Include only one-to-one matches for the
   same physical printing and language. Unmapped saved Scrydex entries retain
   their identity and have no fresh TCGGraph quote.
4. Verify search, set browsing, saved-card pricing, and a bucket-backed image
   for both games in staging. Confirm publisher artwork permissions before
   enabling production image serving. Pokémon population counts are absent
   in TCGGraph mode.

To roll back, restore the previous Scrydex environment and catalog. The switch
does not rewrite saved Scrydex printing IDs.

To integrate another live provider, implement `PricingClient` and
`CatalogPriceLookup` in its adapter and use `CatalogPricingSearch` for
search. Register its client factory and catalog location in
`server/src/runtime/node/card-data-providers.ts`. Declare the persisted
pricing source and validate its environment settings. The adapter maps
provider responses to normalized quotes. Build
its SQLite artifact with the shared catalog writer and provider metadata.
Verified aliases in the artifact can point from any saved source to the new
provider's exact printing. Image origins require an explicit HTTPS allowlist
entry.
