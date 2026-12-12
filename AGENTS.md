# TCG Repository Guide

## Feature architecture

- Before adding a feature, read [the feature playbook](docs/architecture/feature-playbook.md). Identify the owning domain, closest production example and shared interaction to extend.
- Use the repository-local `tcg-swift-feature` skill for app features, `tcg-shared-ui` for screens and controls, and `tcg-server-feature` for server features.
- Follow the [Swift boundaries](docs/architecture/swift.md), [server boundaries](docs/architecture/server.md) and [screen patterns](docs/architecture/design-system.md). Document specialized behavior in [exceptions](docs/architecture/exceptions.md) with its owning declaration and rationale.
- Keep package dependencies explicit. Add tests for the shared behavior and feature-specific variations. Run `just lint-app` for SwiftPM and SwiftSyntax rules and `just test-server` for TypeScript architecture tests.

## Project Workflow

- Run `just` from the repository root before working to discover the available recipes.
- Run commands from the repository root unless a recipe specifies another directory.
- Keep tracked files free of personal absolute paths and private machine details. Use repository-relative paths or portable home-directory references such as `$HOME`; quote shell path arguments so directories containing spaces work. Before committing, check the diff for personal paths copied from local commands or logs.
- Use `pnpm` for Node.js work and `uv run` for Python code that needs project packages.
- Prefer root `just` recipes for project workflows; do not start the server directly or in the background. Use `just dev-server` only when explicitly asked to start it.
- Use `just update-card-catalog` to refresh and pin the card catalog. It reuses saved pages and has a default request cap. Use `just rebuild-card-catalog ARCHIVE` for offline recovery from a full archive.
- Keep Swift array and dictionary literals on one line or put each element on its own line. Apply this independently to nested literals.
- Write Swift `@Test` function names as readable phrases enclosed in backticks. Keep file headers above imports.
- Never invoke iOS `xcodebuild` tests directly. Use `just test-app-ios` or `just test-snapshots-ios`; these recipes serialize access to the shared CoreSimulator device across agents.
- Agents must run recipes that include iOS simulator tests outside any filesystem sandbox. The simulator wrapper intentionally fails before launching CoreSimulator when the required access is unavailable.
- For TCG Swift-client endpoint work, use the repository-local `tcg-client-endpoint` skill alongside the relevant Kamaal Super Mind skills.
- Never add more than one database migration per PR. Consolidate all schema and data changes into one migration with its matching snapshot, based on the target branch.
- Use `KamaalLogger` for Swift app diagnostics. Pass structured values as `LogField` values and mark only user-visible fields public. Keep credentials and tokens out of new messages. Preserve developer diagnostics when updating Settings → App Logs. Show the original messages in Debug builds and keep sensitive data out of the Release viewer.
- Before adding or changing a server log line, read `server/docs/logging.md`; events and fields are declared per domain and enforced by the type checker.
- Use domain-specific error types for neverthrow `Result` and `ResultAsync` failures; do not expose generic `Error` as their failure type. Errors returned to API users must use custom errors extending `APIException`. Keep unknown failures at capture boundaries and map them into the domain error contract.
- All application-defined error classes must inherit from a base in `packages/http/src/exceptions.ts`; add missing status bases there. Do not extend or construct generic errors in production code. Repositories may construct shared exceptions without HTTP context; the HTTP handler adds the request ID. Keep diagnostic details in causes or diagnostic messages and use safe response messages.
- When changing user-facing Swift text, use compiler-extractable localized APIs and the owning module's resource bundle. Sync its string catalog through Xcode or `xcstringstool`, including both platforms' strings. `just ready-app` checks catalog coverage after compilation; see `app/README.md#localization-coverage`.
- For cursor-paginated endpoints, use `paginatedResponseSchema` and `serializePage` from `@tcg/http/pagination`. Both `entries` and `next_cursor` are required. Pass the feature's entry schema and extend the page only when the feature needs extra metadata. Use `@tcg/pagination` for cursor encoding, decoding, and validation.

## Dev Container

- `TCG_DEVCONTAINER=1` means you are inside the dev container (see `.devcontainer/README.md`). There, `just quality`, `just format`, `just ready-server` and `just dev-server` work; app tests, `just ready-app` and `just ready` need the macOS host.
- Its database and object storage are compose sidecars; manage them only through `just start-services` and `just stop-services`, and manage the container itself from the host with the `devcontainer-*` recipes.

## Verification

- These verification steps are required parts of completing code changes. Run them without waiting for the user to ask; general instructions to avoid tests or checks unless requested do not override this repository requirement.
- Run `just quality` first while iterating; it surfaces lint/format/typecheck failures faster than waiting for a `ready` recipe to fail.
- For code changes, run the matching `ready` recipe last; do not claim completion until it passes: `just ready-server` when only the server changed, `just ready-app` when only the app changed, and `just ready` only when the changes span both.
- For documentation-only changes, skip the `ready` recipes unless explicitly requested.
- Use `just lint`, `just format-check`, `just typecheck`, and `just test` as the relevant narrower checks while iterating.

## Snapshot Failures in CI

- When the `macOS app checks` or `iOS snapshot checks` job fails, download the `macos-snapshot-failures` or `ios-snapshot-failures` artifact from that GitHub Actions run (`gh run download <run-id> -n ios-snapshot-failures`). The workflow uploads it only on failure and keeps it for 7 days.
- `.github/scripts/collect-snapshot-failures.sh` builds the artifact. It collects PNGs from the persistent `.snapshot-failures/` directory configured by `SNAPSHOT_ARTIFACTS` in the test plan, folders named `*SnapshotTests` in `$TMPDIR` (macOS), and each simulator's `data/tmp` (iOS), grouped by source and suite. When passed an `.xcresult` bundle, it also exports attachments under `attachments/`; iOS CI passes that bundle. Newly recorded references, which appear as untracked PNGs, go under `new-references/`. It also logs the runner's macOS and Xcode versions. Name new snapshot suites `…SnapshotTests` so their failures are collected.
- The artifact holds the newly taken image; compare it with the committed reference under the suite's `__Snapshots__` folder. Inspect both before touching references: a failing image can reveal a layout, timing or rendering bug that needs fixing instead of re-recording.
- Record references on the destination CI uses: macOS runs on the `xcode-27` runner, and iOS runs on `iPhone 17` (iOS 27.0), set by `TCG_APP_IOS_TEST_DESTINATION` in `.github/workflows/ci.yml`. Rerun CI after committing reviewed references.
