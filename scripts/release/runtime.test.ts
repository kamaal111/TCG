import childProcess from 'node:child_process';
import fsSync from 'node:fs';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import url from 'node:url';

import type { TestContext } from 'vitest';
import z from 'zod';

import { releaseFromTerminal, type RuntimeOptions } from './runtime.ts';
import type { Prompts } from '../infra/prompts.ts';

const repository = url.fileURLToPath(new URL('../../', import.meta.url));
const runtime = `ghcr.io/example/server@sha256:${'a'.repeat(64)}`;
const migration = `ghcr.io/example/server-migrations@sha256:${'b'.repeat(64)}`;

async function fixture(t: Pick<TestContext, 'onTestFinished'>) {
  const temporary = await fs.mkdtemp(path.join(os.tmpdir(), 'tcg-guided release-'));
  t.onTestFinished(() => fs.rm(temporary, { recursive: true, force: true }));
  t.onTestFinished(() => {
    vi.unstubAllEnvs();
  });
  const root = path.join(temporary, 'repo');
  const configDirectory = path.join(temporary, 'private config');
  const origin = path.join(temporary, 'origin');
  const bin = path.join(temporary, 'bin');
  await fs.mkdir(root);
  await fs.mkdir(configDirectory);
  await fs.mkdir(bin);
  const realJust = childProcess.execFileSync('which', ['just'], { encoding: 'utf8' }).trim();

  const git = (args: string[], cwd: string) => {
    return childProcess.execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
  };

  git(['init', '--bare', origin], root);
  git(['init', '-b', 'main'], root);
  git(['config', 'user.name', 'Release Test'], root);
  git(['config', 'user.email', 'release@example.com'], root);
  await fs.writeFile(path.join(root, '.gitignore'), 'node_modules\ninfra/environments/production/terraform.tfvars\n');
  await fs.writeFile(path.join(root, 'mise.toml'), '[tools]\nnode = "26"\npnpm = "12.11.1"\n');

  for (const file of [
    'scripts/infrastructure.sh',
    'scripts/check-infrastructure-plan.ts',
    'scripts/release-server.sh',
    'scripts/release-metadata.ts',
    'scripts/git.ts',
    'scripts/mise-tools.ts',
    'scripts/deployment-ssh.sh',
    '.github/scripts/release-server.sh',
  ]) {
    await fs.mkdir(path.dirname(path.join(root, file)), { recursive: true });
    await fs.copyFile(path.join(repository, file), path.join(root, file));
  }

  await fs.mkdir(path.join(root, 'infra/environments/production'), { recursive: true });
  await fs.writeFile(path.join(root, 'infra/environments/production/main.tf'), '# fixture configuration');
  git(['add', '.'], root);
  git(['-c', 'core.hooksPath=/dev/null', 'commit', '-m', 'Initial release fixture'], root);
  git(['remote', 'add', 'origin', origin], root);
  git(['push', '-u', 'origin', 'main'], root);
  const sha = git(['rev-parse', 'HEAD'], root);
  await fs.symlink(path.join(repository, 'node_modules'), path.join(root, 'node_modules'));
  await fs.writeFile(path.join(configDirectory, 'deploy-key'), 'fixture key', { mode: 0o600 });
  await fs.writeFile(path.join(configDirectory, 'known-hosts'), 'fixture verified host', { mode: 0o600 });
  const releaseFile = path.join(configDirectory, 'release.env');
  await fs.writeFile(releaseFile, '# fixture settings are supplied through explicit overrides\n');
  const log = path.join(temporary, 'commands.jsonl');
  await fs.writeFile(log, '');
  const stateFile = path.join(temporary, 'remote.json');

  const state = {
    protocol: 1,
    busy: false,
    hostname: 'api.example.com',
    repository: 'ghcr.io/example/server',
    runtime: null,
    revision: null,
    operationsRevision: sha,
    fingerprint: 'c'.repeat(64),
  };

  await fs.writeFile(stateFile, JSON.stringify(state));

  const executable = `#!${process.execPath}
const fs = require('node:fs');
const cp = require('node:child_process');
const path = require('node:path');
const args = process.argv.slice(2);
const tool = path.basename(process.argv[1]);
const state = JSON.parse(fs.readFileSync(process.env.TCG_TEST_STATE, 'utf8'));
let head = null;
if (process.cwd().endsWith('/operations')) head = cp.execFileSync('git',['rev-parse','HEAD'],{encoding:'utf8'}).trim();
fs.appendFileSync(process.env.TCG_TEST_LOG, JSON.stringify({tool, args, cwd:process.cwd(), head})+'\\n');
if (tool === 'just' && args.includes('--justfile')) {
 const result = cp.spawnSync(process.env.TCG_TEST_JUST, args, {stdio:'inherit'}); process.exit(result.status);
}
if (tool === 'mise') {
  if (args.includes('scripts/stage-card-catalog.ts')) {
    fs.mkdirSync(args.at(-1), { recursive: true });
    fs.writeFileSync(path.join(args.at(-1), 'catalog.sqlite'), 'fixture catalog');
    process.exit(0);
  }
 const index = args.indexOf('--');
 const result = cp.spawnSync(args[index+1],args.slice(index+2),{stdio:'inherit'}); process.exit(result.status);
}
if (tool === 'pnpm') fs.symlinkSync(process.env.TCG_TEST_MODULES, 'node_modules');
if (tool === 'docker' && args[1] === 'build') {
 const target = args[args.indexOf('--target')+1];
 const context = args.at(-1);
 if (fs.existsSync(path.join(context, 'infra/environments/production/terraform.tfvars'))) process.exit(91);
 fs.writeFileSync(args[args.indexOf('--metadata-file')+1], JSON.stringify({'containerimage.digest':'sha256:'+(target==='runtime'?'a':'b').repeat(64)}));
}
if (tool === 'docker' && args[0] === 'image') console.log(JSON.stringify([{Config:{Labels:{'org.opencontainers.image.revision':process.env.TCG_TEST_LABEL || process.env.TCG_TEST_SHA}}}]));
if (tool === 'terraform') {
 const action=args[1];
 const dir=args[0].slice('-chdir='.length);
 if (action===process.env.TCG_TEST_FAIL_REVIEW_STEP) process.exit(1);
 if (action==='plan') {fs.mkdirSync(path.join(dir,'.terraform'),{recursive:true});fs.writeFileSync(path.join(dir,'.terraform/review.tfplan'),'reviewed fixture plan');}
 if (action==='show') console.log(JSON.stringify(process.env.TCG_TEST_NO_PLAN_CHANGES ? {} : process.env.TCG_TEST_RESOURCE_ONLY ? {resource_changes:[{address:'module.tcg.firewall',type:'digitalocean_firewall',change:{actions:['update']}}]} : {output_changes:{inventory:{actions:['update']}}}));
 if (action==='apply' && process.env.TCG_TEST_FAIL_APPLY) process.exit(1);
 if (action==='output') console.log('{}');
}
if (tool === 'ansible-playbook') {
 state.operationsRevision=head; state.upgraded=true; fs.writeFileSync(process.env.TCG_TEST_STATE,JSON.stringify(state));
}
if (tool === 'ssh') {
 const request = args.at(-1).split(' ');
 if (process.env.TCG_TEST_PREVIEW) state.migrationPreview=true;
 if (request[0] === 'migration-preview') {console.log('PRIVATE_SQL_FIXTURE'); process.exit(Number(process.env.TCG_TEST_PREVIEW));}
 if (request[0] === 'status') {if(process.env.TCG_TEST_OLD_HOST && !state.upgraded) process.exit(64);console.log(JSON.stringify(state));}
 if (request[0] === 'migration-status') console.log(JSON.stringify({protocol:1,status:'ready',pending:0}));
 if (request[0] === 'release-checked') {
   if (process.env.TCG_TEST_FAIL_DEPLOY) {console.error('Fixture deployment failure');process.exit(1);}
   state.runtime=request[1]; state.revision=process.env.TCG_TEST_SHA; fs.writeFileSync(process.env.TCG_TEST_STATE,JSON.stringify(state));
 }
 if (request[0] === 'check') {
   if (process.env.TCG_TEST_FAIL_CHECK) {console.error('Fixture storage failure: access_denied');process.exit(1);}
   console.log('Release checks passed.');
 }
}
`;

  for (const tool of ['just', 'mise', 'pnpm', 'docker', 'ssh', 'terraform', 'ansible-playbook']) {
    await fs.writeFile(path.join(bin, tool), executable, { mode: 0o755 });
  }

  for (const [key, value] of Object.entries({
    PATH: `${bin}:${process.env.PATH}`,
    TCG_DEPLOY_HOST: 'server.example.ts.net',
    TCG_DEPLOY_KEY: path.join(configDirectory, 'deploy-key'),
    TCG_KNOWN_HOSTS: path.join(configDirectory, 'known-hosts'),
    TCG_IMAGE_REPOSITORY: 'ghcr.io/example/server',
    TF_CLOUD_ORGANIZATION: 'fixture',
    TF_WORKSPACE: 'fixture',
    TCG_DEPLOY_PUBLIC_KEY: 'fixture key',
    TCG_TEST_STATE: stateFile,
    TCG_TEST_LOG: log,
    TCG_TEST_SHA: sha,
    TCG_TEST_JUST: realJust,
    TCG_TEST_MODULES: path.join(repository, 'node_modules'),
  })) {
    vi.stubEnv(key, value);
  }

  const confirm = vi.fn<Prompts['confirm']>().mockResolvedValue(true);

  const note = vi.fn<Prompts['note']>();

  const prompts: Prompts = {
    confirm,
    text: vi.fn<Prompts['text']>(),
    password: vi.fn<Prompts['password']>(),
    select: vi.fn<Prompts['select']>(),
    multiselect: vi.fn<Prompts['multiselect']>(),
    note,
  };

  const readLog = async () => {
    return z
      .array(z.object({ tool: z.string(), args: z.array(z.string()), cwd: z.string(), head: z.string().nullable() }))
      .parse(
        (await fs.readFile(log, 'utf8'))
          .trim()
          .split('\n')
          .map(line => JSON.parse(line)),
      );
  };

  return {
    root,
    configDirectory,
    sha,
    confirm,
    note,
    git,
    releaseFile,
    changeTerraform: async () => {
      const inputs = 'infra/environments/production/main.tf';
      await fs.appendFile(path.join(root, inputs), '\n# Modified Terraform fixture\n');
      git(['add', inputs], root);
      git(['-c', 'core.hooksPath=/dev/null', 'commit', '-m', 'Update Terraform fixture'], root);
      git(['push', 'origin', 'main'], root);
      const revision = git(['rev-parse', 'HEAD'], root);
      vi.stubEnv('TCG_TEST_SHA', revision);

      return revision;
    },
    run: (revision: string, mode: RuntimeOptions['mode'], stage?: RuntimeOptions['stage']) => {
      return releaseFromTerminal({ root, configDirectory, revision, prompts, mode, stage });
    },
    commands: readLog,
    published: async () => {
      return (await readLog()).filter(command => command.tool === 'docker' && command.args.includes('--push'));
    },
    deployed: async () => {
      return (await readLog()).filter(
        command => command.tool === 'ssh' && command.args.at(-1)?.startsWith('release-checked'),
      );
    },
    state: async () => JSON.parse(await fs.readFile(stateFile, 'utf8')),
  };
}

test('a release pins main, publishes isolated sources and saves private resumable progress', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  expect(await f.published()).toHaveLength(2);
  expect(await f.state()).toMatchObject({ runtime, revision: f.sha });
  const directory = path.join(f.configDirectory, 'releases');
  const files = await fs.readdir(directory);
  const checkpoint = path.join(directory, z.string().parse(files.find(file => file.endsWith('.json'))));
  expect((await fs.stat(directory)).mode & 0o777).toBe(0o700);
  expect((await fs.stat(checkpoint)).mode & 0o777).toBe(0o600);
  expect(JSON.parse(await fs.readFile(checkpoint, 'utf8'))).toMatchObject({
    sha: f.sha,
    complete: true,
    artifacts: { runtime, migration },
  });
}, 15_000);

test('a retry verifies saved images and live state without rebuilding or restarting an installed release', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  await f.run('origin/main', 'terminal');
  expect(await f.published()).toHaveLength(2);
  expect(await f.deployed()).toHaveLength(1);
}, 15_000);

test('a failed follow-up check reports that deployment already succeeded', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_FAIL_CHECK', '1');

  await expect(f.run('origin/main', 'terminal')).rejects.toThrow('Live release verification failed');

  expect(await f.state()).toMatchObject({ runtime, revision: f.sha });
  expect(f.note).toHaveBeenCalledWith(
    expect.stringContaining(`Deployment of ${f.sha.slice(0, 12)} succeeded. The follow-up verification failed.`),
    'Post-deployment verification',
  );
  expect(f.note).not.toHaveBeenCalledWith('Release checks passed.', 'Released');
  expect(f.note).not.toHaveBeenCalledWith(expect.stringContaining('rotate-keys'));

  const directory = path.join(f.configDirectory, 'releases');
  const sessions = await fs.readdir(directory);
  const session = z.string().parse(sessions.find(name => name.startsWith('.session-')));
  const releaseLog = await fs.readFile(path.join(directory, session, 'release.log'), 'utf8');
  expect(releaseLog).toContain('Fixture storage failure: access_denied');
}, 15_000);

test('a failed deployment resumes the pinned release even when main has advanced', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_FAIL_DEPLOY', '1');
  await expect(f.run('origin/main', 'terminal')).rejects.toThrow('This step failed');
  await fs.writeFile(path.join(f.root, 'new-change'), 'later application change');
  f.git(['add', 'new-change'], f.root);
  f.git(['-c', 'core.hooksPath=/dev/null', 'commit', '-m', 'Later fixture commit'], f.root);
  f.git(['push', 'origin', 'main'], f.root);
  vi.stubEnv('TCG_TEST_FAIL_DEPLOY', '');
  await f.run('origin/main', 'terminal');
  expect(f.confirm).not.toHaveBeenCalled();
  expect(f.note).toHaveBeenCalledWith(`Resuming unfinished release ${f.sha.slice(0, 12)}.`);
  expect(f.note).not.toHaveBeenCalledWith(expect.stringContaining('Later fixture commit'));
  expect(f.note).toHaveBeenCalledWith(expect.stringContaining('Initial release fixture'));
  expect(await f.published()).toHaveLength(2);
  expect(await f.state()).toMatchObject({ revision: f.sha });
}, 15_000);

test('changed local settings require fresh review rather than using a previous checkpoint', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  await fs.appendFile(f.releaseFile, 'UNRELATED_SETTING=changed\n');
  await f.run('origin/main', 'terminal');
  expect(await f.published()).toHaveLength(4);
}, 15_000);

test('rotated runtime credentials offer server setup even when infrastructure review is skipped and redeploy the same image', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  await fs.writeFile(
    path.join(f.configDirectory, 'infrastructure.env'),
    'SCRYDEX_CLIENT=real\nSCRYDEX_API_KEY=fixture-rotated-key\nSCRYDEX_TEAM_ID=fixture-team\n',
    { mode: 0o600 },
  );
  await f.run('origin/main', 'terminal');
  expect(f.confirm).toHaveBeenCalledWith('Apply saved settings and update deployment scripts on the server?', false);
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(1);
  expect(
    (await f.commands()).filter(command => command.tool === 'terraform' && command.args.includes('plan')),
  ).toHaveLength(0);
  expect(await f.deployed()).toHaveLength(2);
}, 15_000);

test('a failed settings deployment resumes by recreating the installed image without losing the pending configuration', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  await fs.writeFile(path.join(f.configDirectory, 'infrastructure.env'), 'SCRYDEX_CLIENT=static\n', { mode: 0o600 });
  vi.stubEnv('TCG_TEST_FAIL_DEPLOY', '1');
  await expect(f.run('origin/main', 'terminal')).rejects.toThrow('This step failed');
  vi.stubEnv('TCG_TEST_FAIL_DEPLOY', '');
  await f.run('origin/main', 'terminal');
  expect(await f.deployed()).toHaveLength(3);
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(1);
}, 15_000);

test('a source-label mismatch on resume prevents another deployment', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  vi.stubEnv('TCG_TEST_LABEL', 'e'.repeat(40));
  await expect(f.run('origin/main', 'terminal')).rejects.toThrow('source label differs');
  expect(await f.deployed()).toHaveLength(1);
}, 15_000);

test('older application releases still configure the host from the newly fetched main revision', async t => {
  const f = await fixture(t);
  const operations = await f.changeTerraform();
  vi.stubEnv('TCG_TEST_SHA', f.sha);
  await f.run(f.sha, 'terminal');
  expect(await f.state()).toMatchObject({ revision: f.sha, operationsRevision: operations });
  expect(await f.published()).toHaveLength(2);
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toEqual([
    expect.objectContaining({ head: operations }),
  ]);
}, 15_000);

test('documentation-only changes skip Terraform without asking on an established host', async t => {
  const f = await fixture(t);
  const guide = 'infra/release.md';

  await f.run('origin/main', 'terminal');
  await fs.writeFile(path.join(f.root, guide), '# Updated release guide');
  f.git(['add', guide], f.root);
  f.git(['-c', 'core.hooksPath=/dev/null', 'commit', '-m', 'Update release documentation'], f.root);
  f.git(['push', 'origin', 'main'], f.root);
  vi.stubEnv('TCG_TEST_SHA', f.git(['rev-parse', 'HEAD'], f.root));

  f.confirm.mockClear();
  await f.run('origin/main', 'terminal');

  expect(f.confirm).not.toHaveBeenCalled();
  expect((await f.commands()).some(command => command.tool === 'terraform')).toBe(false);
  expect(await f.deployed()).toHaveLength(2);
}, 15_000);

test('output-only infrastructure changes require an explicit apply approval', async t => {
  const f = await fixture(t);
  await f.changeTerraform();
  f.confirm.mockImplementation(async message => {
    return (
      !message.startsWith('Apply this infrastructure') &&
      message !== 'Apply saved settings and update deployment scripts on the server?'
    );
  });
  await f.run('origin/main', 'terminal');
  expect(f.confirm).toHaveBeenCalledWith('Apply this infrastructure plan?', false);
  expect(
    (await f.commands()).filter(command => command.tool === 'terraform' && command.args.includes('apply')),
  ).toHaveLength(0);
  expect(await f.deployed()).toHaveLength(1);
}, 15_000);

test('retrying a failed infrastructure apply always creates a new plan', async t => {
  const f = await fixture(t);
  await f.changeTerraform();
  vi.stubEnv('TCG_TEST_FAIL_APPLY', '1');
  await expect(f.run('origin/main', 'terminal')).rejects.toThrow('This step failed');
  vi.stubEnv('TCG_TEST_FAIL_APPLY', '');
  await f.run('origin/main', 'terminal');
  expect(
    (await f.commands()).filter(command => command.tool === 'terraform' && command.args.includes('plan')),
  ).toHaveLength(2);
  expect(await f.deployed()).toHaveLength(1);
}, 15_000);

for (const step of ['init', 'plan']) {
  test(`a failed Terraform ${step} can be skipped before normal release approval`, async t => {
    const f = await fixture(t);
    await f.changeTerraform();
    vi.stubEnv('TCG_TEST_FAIL_REVIEW_STEP', step);

    await f.run('origin/main', 'terminal');

    expect(f.confirm).toHaveBeenCalledExactlyOnceWith('Continue releasing without an infrastructure plan?', false);
    expect((await f.commands()).some(command => command.tool === 'terraform' && command.args.includes('apply'))).toBe(
      false,
    );
    expect(await f.deployed()).toHaveLength(1);
  }, 15_000);
}

test('declining to skip a failed Terraform review stops before publishing or deploying', async t => {
  const f = await fixture(t);
  await f.changeTerraform();
  f.confirm.mockImplementation(async message => message !== 'Continue releasing without an infrastructure plan?');
  vi.stubEnv('TCG_TEST_FAIL_REVIEW_STEP', 'init');

  await expect(f.run('origin/main', 'terminal')).rejects.toThrow('This step failed');

  expect(await f.published()).toHaveLength(0);
  expect(await f.deployed()).toHaveLength(0);
}, 15_000);

test('the first guided release upgrades older host tools only after approval', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_OLD_HOST', '1');
  f.confirm.mockImplementation(async message => message !== 'Apply this infrastructure plan?');
  await f.run('origin/main', 'terminal');
  expect(f.confirm).toHaveBeenCalledWith('Apply saved settings and update deployment scripts on the server?', false);
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(1);
  expect(await f.deployed()).toHaveLength(1);
}, 15_000);

test('changed saved Terraform variables trigger a plan for the same application revision', async t => {
  const f = await fixture(t);
  await f.run('origin/main', 'terminal');
  const variables = path.join(f.root, 'infra/environments/production/terraform.tfvars');
  await fs.writeFile(variables, '# Updated saved variables', { mode: 0o600 });
  f.confirm.mockClear().mockImplementation(async message => message !== 'Apply this infrastructure plan?');

  await f.run('origin/main', 'terminal');

  expect(f.confirm).toHaveBeenCalledWith('Apply this infrastructure plan?', false);
  expect(
    (await f.commands()).filter(command => command.tool === 'terraform' && command.args.includes('plan')),
  ).toHaveLength(1);
  expect(await f.deployed()).toHaveLength(1);
}, 15_000);

test('editing local settings before automatic deployment stops the mutation', async t => {
  const f = await fixture(t);

  const stage: RuntimeOptions['stage'] = current => {
    if (current === 'deploy') {
      fsSync.appendFileSync(f.releaseFile, 'CHANGED_BEFORE_DEPLOY=yes\n');
    }
  };

  await expect(f.run('origin/main', 'terminal', stage)).rejects.toThrow('Local settings changed');
  expect(await f.deployed()).toHaveLength(0);
}, 15_000);

test('a first-run server update is not offered again after an unchanged infrastructure plan', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_OLD_HOST', '1');
  vi.stubEnv('TCG_TEST_NO_PLAN_CHANGES', '1');
  f.confirm.mockResolvedValue(true);
  await f.run('origin/main', 'terminal');
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(1);
  expect(
    f.confirm.mock.calls.filter(
      ([message]) => message === 'Apply saved settings and update deployment scripts on the server?',
    ),
  ).toHaveLength(1);
}, 15_000);

test('a no-op Terraform plan asks only to deploy and is remembered for the next release', async t => {
  const f = await fixture(t);
  await f.changeTerraform();
  vi.stubEnv('TCG_TEST_NO_PLAN_CHANGES', '1');
  await f.run('origin/main', 'terminal');

  expect(f.confirm).not.toHaveBeenCalled();

  await f.run('origin/main', 'terminal');

  expect(
    (await f.commands()).filter(command => command.tool === 'terraform' && command.args.includes('plan')),
  ).toHaveLength(1);
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(0);
}, 15_000);

test('new infrastructure applied after the first-run setup still offers to apply the updated server settings', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_OLD_HOST', '1');
  f.confirm.mockResolvedValue(true);
  await f.run('origin/main', 'terminal');
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(2);
  expect(
    f.confirm.mock.calls.filter(
      ([message]) => message === 'Apply saved settings and update deployment scripts on the server?',
    ),
  ).toHaveLength(2);
}, 15_000);

test('applying a resource-only plan does not reapply unchanged server settings after the first-run update', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_OLD_HOST', '1');
  vi.stubEnv('TCG_TEST_RESOURCE_ONLY', '1');
  f.confirm.mockResolvedValue(true);
  await f.run('origin/main', 'terminal');
  expect((await f.commands()).filter(command => command.tool === 'ansible-playbook')).toHaveLength(1);
}, 15_000);

test('application-only release skips infrastructure prompts and uses the shared deployment pipeline', async t => {
  const f = await fixture(t);
  const revision = await f.changeTerraform();
  await f.run(revision, 'application');
  expect(await f.deployed()).toHaveLength(1);
  expect((await f.commands()).some(command => ['terraform', 'ansible-playbook'].includes(command.tool))).toBe(false);
  expect(f.confirm).not.toHaveBeenCalled();
}, 15_000);

test('application-only release blocks older host tools before building or configuring', async t => {
  const f = await fixture(t);
  vi.stubEnv('TCG_TEST_OLD_HOST', '1');
  await expect(f.run(f.sha, 'application')).rejects.toThrow('Run just release-server');
  expect(await f.published()).toHaveLength(0);
  expect(await f.deployed()).toHaveLength(0);
  expect((await f.commands()).some(command => command.tool === 'ansible-playbook')).toBe(false);
});

test.each(['0', '1'])(
  'keeps preview payloads out of release logs on exit %s',
  async code => {
    const f = await fixture({ onTestFinished });
    vi.stubEnv('TCG_TEST_PREVIEW', code);
    await expect(f.run('origin/main', 'terminal')).rejects.toThrow(
      code === '0' ? 'Cannot determine migration readiness' : 'This step failed',
    );
    const directory = path.join(f.configDirectory, 'releases');
    const session = z.string().parse((await fs.readdir(directory)).find(name => name.startsWith('.session-')));
    const log = await fs.readFile(path.join(directory, session, 'release.log'), 'utf8');
    expect(log).toContain('migration-preview');
    expect(log).not.toContain('PRIVATE_SQL_FIXTURE');
  },
  15000,
);
