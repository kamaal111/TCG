import util from 'node:util';

import { InfraFailure } from './infra/errors.ts';
import { commitSummary } from './release/commits.ts';
import { inspectRelease } from './release/inspect.ts';

async function main(): Promise<void> {
  let options;

  try {
    options = util.parseArgs({
      options: { help: { type: 'boolean' }, 'config-dir': { type: 'string' } },
      allowPositionals: true,
    });
  } catch {
    throw new InfraFailure('Invalid arguments. Use just unreleased-server-commits --help.', 64);
  }

  if (options.values.help) {
    console.log(
      'Usage: just unreleased-server-commits [REVISION] [--config-dir DIRECTORY]\n\nShow all commits absent from the deployed server, newest first.\nDefault revision: freshly fetched origin/main. Settings: $HOME/.config/tcg.\nRequires Git, Tailscale and configured SSH access. Does not deploy.',
    );

    return;
  }

  if (options.positionals.length > 1 || options.values['config-dir'] === '') {
    throw new InfraFailure('Supply at most one revision and a nonempty settings directory.', 64);
  }

  const { target, command, host, selected } = await inspectRelease(
    options.values['config-dir'],
    options.positionals[0],
  );

  console.log(target);
  console.log(await commitSummary(command, host.revision, selected));
}

try {
  await main();
} catch (error) {
  console.error(
    error instanceof InfraFailure
      ? error.message
      : 'Commit comparison unavailable. Check Git, Tailscale, SSH and the host status protocol.',
  );
  process.exitCode = error instanceof InfraFailure ? error.exitCode : 1;
}
