# Release from the Mac mini

[All release guides](README.md) · [One-time setup](setup.md)

After setup, merge your changes into `main`. Keep Docker running and Tailscale
connected on the Mac mini, then run this from the repository root:

```sh
just release-server
```

The CLI guides you through the release:

1. Fetch `main` and show the exact commit, target server and commits to release.
2. Plan infrastructure when Terraform configuration or saved variable files
   change. Approval is required only when the plan has changes to apply. If
   planning fails, you can choose to continue with the application release.
   Reapplying server settings requires approval when saved settings, server
   setup files or the applied server inventory change.
3. Run server checks, build the Linux images, and upload them to GHCR.
4. Review pending migrations and choose whether to apply them.
5. Deploy the app, then verify the live release, database and storage.

Wait for **Release checks passed.** A configured API hostname automatically selects
public HTTPS; otherwise the server stays private.

## First guided release

An existing server may need newer deployment commands once. The CLI explains what
Yes and No do before asking: Yes reruns server setup with values you already saved.
It updates deployment scripts, reapplies the saved domain, database/storage
settings, deployment SSH access and registry login, and checks Docker and Tailscale.
You do not need to enter new credentials. No stops that release attempt and leaves
your deployed app running. Pending database migrations require separate approval.

Ordinary app releases skip Terraform. To check for infrastructure drift
independently of a release, run `just infra-plan`.
Server setup uses `$HOME/.config/tcg/infrastructure.env`; ordinary releases only
need `$HOME/.config/tcg/release.env` and your Docker registry login.

If Docker is not signed into GHCR, create a GitHub personal access token (classic)
with `write:packages` and package access, then use that **token as the password**:

```sh
docker login ghcr.io --username "$(gh api user --jq .login)"
```

`just rotate-keys` guides you through renewing expired credentials. Changed host
credentials need host configuration again; the release CLI offers that step
independently of Terraform planning. Approving server setup recreates the
container even when its image is unchanged.

For live card prices and images, run `just rotate-keys` and select **Scrydex API key
and team ID**. This saves `SCRYDEX_CLIENT=real`, `SCRYDEX_API_KEY`, and
`SCRYDEX_TEAM_ID` privately in `$HOME/.config/tcg/infrastructure.env`. Then run
`just release-server`, accept the server setup step, and approve deployment.
No manual SSH edits are needed. Initial setup also collects Scrydex credentials.
Production host setup requires the live provider and both credentials. Server
startup rejects static mode when `NODE_ENV=production`, including when
`SCRYDEX_CLIENT` is omitted. Static mode is limited to development and tests.

## Card search catalog

After migrations, `just release-server` imports any missing Pokémon and One
Piece catalog before replacing the running application. A failed import leaves
the running release in place. Devportal server releases use the same deployment
step after host setup.

## If a release fails

Fix the reported problem and run `just release-server` again. The CLI resumes
an unfinished release, verifies saved images and checks the actual server
and database again. It never treats a database connection error as permission to
run migrations. Failed infrastructure applies always require a fresh plan.

Detailed output stays in a private log under `$HOME/.config/tcg/releases`.
A stopped release keeps its published images available for retry.

## Preview database changes

Run `just preview-migrations` to compare freshly fetched `origin/main` with
the server's live migration history. Supply a merged revision to inspect a
particular release. The command accepts the same `--config-dir` option as
`just release-server`. It builds and publishes no images and makes no database
changes. Use `just preview-migrations --sql` for full SQL on standard output.
Treat redirected SQL as private.

The standalone preview uses the selected commit's Drizzle files. During a
release, review the plan again because the database may have changed. The CLI
and Devportal show ordered steps from the candidate image. **Review SQL**
opens the CLI pager. Press **q** to return, then explicitly apply or cancel.
If the pager is unavailable the CLI prints the SQL. Devportal receives only
the summary. A change to the reviewed plan requires fresh approval.

Warnings identify possible locks, data changes and destructive operations.
They do not estimate affected rows or runtime. Inspect SQL marked for manual
review. A migration history update records a squashed migration without
replaying the SQL it replaces.

For rollout, accept the deployment script update during server setup.
Older hosts and images retain count-only approval with a warning. Standalone
preview becomes available once a migration image supporting history inspection
has been deployed. No production database credentials are needed on the client.

Before approving migrations, back up the production database and confirm the
running app supports the new schema. Migrations are never automatically reversed.
The guided flow does not automatically roll back application images.

## Inspect unreleased commits

```sh
just unreleased-server-commits
just unreleased-server-commits origin/main --config-dir "$HOME/.config/another-tcg"
```

This fetches `origin/main` and compares it with the live server revision through
verified SSH. An optional revision must already be merged into main. Output lists
all commits, including app-only and merge commits, with short hashes and subjects,
newest first. No terminal or Docker is required; Git, Tailscale and configured
release SSH settings are required. No images are built or deployed.

The guided release shows the same list before building and before migration
approval, refreshing it if the host changes during approval. Resuming uses the
pinned release revision, even if main has advanced.

Identical revisions show **No unreleased commits.** A first release lists the
selected revision's complete history. Older or divergent targets show an explicit
notice; their list contains commits in the selected history absent from the live
history. Unavailable history or host status fails instead of reporting an empty
list. Fetch missing deployed history before retrying.

## Optional commands

Release a specific commit already merged into `main`:

```sh
just release-server YOUR_FULL_COMMIT_SHA
```

Use another settings directory:

```sh
just release-server --config-dir "$HOME/.config/another-tcg"
```

For automation, the existing non-interactive release is still available. It checks
migration readiness but never applies migrations:

```sh
just release-server --non-interactive origin/main private false
# For a configured public hostname, replace private with public.
```

## Release from Mintomo Devportal

The private Mintomo Devportal web app can review pending commits and start
server releases from Tailscale-connected iPhone, iPad and Mac devices. A
private Hono service runs the existing release pipeline on the Mac mini. It uses
an explicit Tailscale user allowlist and keeps credentials on that host.

Run `just install-devportal-agent` on the release Mac for guided installation; see
[Devportal setup](../devportal/README.md). Infrastructure review and server
configuration still use `just release-server`; the portal blocks when setup is
required. Installing the service never starts a release.
