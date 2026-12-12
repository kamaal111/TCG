import childProcess from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import url from 'node:url';
import util from 'node:util';

import { gitFetch, gitRevision } from '../git.ts';
import { selectRelease } from './commits.ts';
import { releaseConnection } from './connection.ts';
import { HostSchema, ShaSchema } from './contracts.ts';
import { homePath } from '../infra/config.ts';
import { InfraFailure } from '../infra/errors.ts';

const execute = util.promisify(childProcess.execFile);

export async function inspectRelease(directory: string | undefined, revision: string | undefined) {
  const root = url.fileURLToPath(new URL('../../', import.meta.url));
  const configDirectory = homePath(directory ?? path.join(os.homedir(), '.config/tcg'));
  const { environment, settings } = await releaseConnection(root, configDirectory, process.env);

  const command = async (program: string, args: string[]): Promise<string> => {
    const result = await execute(program, args, { cwd: root, env: environment, maxBuffer: 64 * 1024 * 1024 });

    return result.stdout.trim();
  };

  await gitFetch(command, {});
  const main = ShaSchema.parse(await gitRevision(command, 'origin/main'));
  const selected = await selectRelease(command, revision ?? 'origin/main', main);

  const host = HostSchema.parse(
    JSON.parse(await command('bash', [path.join(root, 'scripts/deployment-ssh.sh'), 'status'])),
  );

  if (host.repository !== settings.TCG_IMAGE_REPOSITORY) {
    throw new InfraFailure('The host registry differs from release.env. Check setup before continuing.', 1);
  }

  const target = `Target: ${host.hostname || 'private server'}\nRunning: ${host.revision ?? 'no release'}\nRelease: ${selected}`;

  return { target, command, host, selected, root };
}
