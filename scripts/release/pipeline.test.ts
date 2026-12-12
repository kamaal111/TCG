import z from 'zod';

import type { Host } from './contracts.ts';
import { runRelease } from './pipeline.ts';
import { InfraFailure } from '../infra/errors.ts';
import type { Prompts } from '../infra/prompts.ts';

const sha = 'd'.repeat(40);

const images = {
  runtime: `ghcr.io/example/server@sha256:${'a'.repeat(64)}`,
  migration: `ghcr.io/example/server-migrations@sha256:${'b'.repeat(64)}`,
};

const installed: Host = {
  protocol: 1,
  busy: false,
  hostname: 'api.example.com',
  repository: 'ghcr.io/example/server',
  runtime: null,
  revision: null,
  operationsRevision: sha,
  fingerprint: 'a'.repeat(64),
};

function fixture() {
  const confirm = vi.fn<Prompts['confirm']>().mockResolvedValue(true);

  const options = {
    sha,
    repository: installed.repository,
    reviewInfrastructure: false,
    prompts: {
      text: vi.fn<Prompts['text']>(),
      password: vi.fn<Prompts['password']>(),
      select: vi.fn<Prompts['select']>(),
      multiselect: vi.fn<Prompts['multiselect']>(),
      confirm,
      note: vi.fn<Prompts['note']>(),
    },
    host: vi.fn<() => Promise<Host | undefined>>().mockResolvedValue(installed),
    commits: vi.fn<Parameters<typeof runRelease>[0]['commits']>().mockResolvedValue('No unreleased commits.'),
    configure: vi.fn<Parameters<typeof runRelease>[0]['configure']>().mockResolvedValue(undefined),
    infrastructure: vi.fn<Parameters<typeof runRelease>[0]['infrastructure']>().mockResolvedValue(undefined),
    setup: vi.fn<Parameters<typeof runRelease>[0]['setup']>().mockResolvedValue(false),
    artifacts: vi.fn<Parameters<typeof runRelease>[0]['artifacts']>().mockResolvedValue(images),
    verify: vi.fn<Parameters<typeof runRelease>[0]['verify']>().mockResolvedValue(undefined),
    migrations: vi
      .fn<Parameters<typeof runRelease>[0]['migrations']>()
      .mockResolvedValue({ status: 'ready', pending: 0 }),
    migrate: vi.fn<Parameters<typeof runRelease>[0]['migrate']>().mockResolvedValue(undefined),
    deploy: vi.fn<Parameters<typeof runRelease>[0]['deploy']>().mockResolvedValue(undefined),
    check: vi.fn<Parameters<typeof runRelease>[0]['check']>().mockResolvedValue(undefined),
    complete: vi.fn<Parameters<typeof runRelease>[0]['complete']>().mockResolvedValue(undefined),
  };

  return options;
}

test('an ordinary release skips cloud credentials, infers public mode from the host and verifies health', async () => {
  const options = fixture();
  await runRelease(options);
  expect(options.infrastructure).not.toHaveBeenCalled();
  expect(options.configure).not.toHaveBeenCalled();
  expect(options.migrate).not.toHaveBeenCalled();
  expect(options.prompts.confirm).not.toHaveBeenCalled();
  expect(options.deploy).toHaveBeenCalledWith(images, installed);
  expect(options.check).toHaveBeenCalledOnce();
  expect(options.complete).toHaveBeenCalledOnce();
});

test('a host that becomes busy before deployment stops the automatic release', async () => {
  const options = fixture();
  options.host.mockResolvedValueOnce(installed).mockResolvedValue({ ...installed, busy: true });

  await expect(runRelease(options)).rejects.toThrow('Another host');

  expect(options.deploy).not.toHaveBeenCalled();
  expect(options.prompts.confirm).not.toHaveBeenCalled();
});

test('a change to the host during build stops automatic deployment', async () => {
  const options = fixture();
  const changed = { ...installed, fingerprint: 'b'.repeat(64) };
  options.host.mockResolvedValueOnce(installed).mockResolvedValue(changed);

  await expect(runRelease(options)).rejects.toThrow('The host changed during the release');

  expect(options.deploy).not.toHaveBeenCalled();
  expect(options.prompts.confirm).not.toHaveBeenCalled();
});

test('applies pending migrations only after approval, then checks readiness again', async () => {
  const options = fixture();
  options.migrations
    .mockResolvedValueOnce({ status: 'pending', pending: 2 })
    .mockResolvedValueOnce({ status: 'pending', pending: 2 });
  await runRelease(options);
  expect(options.migrate).toHaveBeenCalledWith(images.migration, installed.fingerprint);
  expect(options.migrations).toHaveBeenCalledTimes(3);
  expect(options.prompts.confirm).toHaveBeenCalledWith(
    'Apply these database migrations?',
    false,
    expect.objectContaining({ kind: 'migrations' }),
  );
  expect(options.commits).toHaveBeenCalledTimes(2);
  expect(options.deploy).toHaveBeenCalledOnce();
});

test('declining migrations never deploys or changes the database', async () => {
  const options = fixture();
  options.migrations.mockResolvedValue({ status: 'pending', pending: 1 });
  options.prompts.confirm.mockResolvedValue(false);
  await expect(runRelease(options)).rejects.toThrow('Stopped before');
  expect(options.migrate).not.toHaveBeenCalled();
  expect(options.deploy).not.toHaveBeenCalled();
});

test('a database inspection error is never interpreted as pending migrations', async () => {
  const options = fixture();
  options.migrations.mockRejectedValue(new InfraFailure('Database unavailable', 1));
  await expect(runRelease(options)).rejects.toThrow('Database unavailable');
  expect(options.migrate).not.toHaveBeenCalled();
  expect(options.deploy).not.toHaveBeenCalled();
});

test('a failed migration prevents deployment and leaves the release resumable', async () => {
  const options = fixture();
  options.migrations.mockResolvedValue({ status: 'pending', pending: 1 });
  options.migrate.mockRejectedValue(new InfraFailure('Migration failed', 1));
  await expect(runRelease(options)).rejects.toThrow('Migration failed');
  expect(options.deploy).not.toHaveBeenCalled();
  expect(options.complete).not.toHaveBeenCalled();
});

test('resuming an already installed image checks live health instead of deploying again', async () => {
  const options = fixture();
  options.host.mockResolvedValue({ ...installed, runtime: images.runtime, revision: sha });
  await runRelease(options);
  expect(options.verify).toHaveBeenCalledWith(images);
  expect(options.migrations).toHaveBeenCalledOnce();
  expect(options.deploy).not.toHaveBeenCalled();
  expect(options.check).toHaveBeenCalledOnce();
});

test('applying server settings redeploys the installed image to load new environment values', async () => {
  const options = fixture();
  options.host.mockResolvedValue({ ...installed, runtime: images.runtime, revision: sha });
  options.setup.mockResolvedValue(true);
  await runRelease(options);
  expect(options.deploy).toHaveBeenCalledWith(images, expect.objectContaining({ revision: sha }));
  expect(options.check).toHaveBeenCalledOnce();
  expect(options.infrastructure).not.toHaveBeenCalled();
});

test('requires fresh migration approval when the remote target changes during the prompt', async () => {
  const options = fixture();
  const changed = { ...installed, revision: 'e'.repeat(40), fingerprint: 'b'.repeat(64) };
  options.commits.mockImplementation(async current => `Commits since ${current.revision ?? 'first release'}`);
  options.host.mockResolvedValueOnce(installed).mockResolvedValueOnce(installed).mockResolvedValue(changed);
  options.migrations
    .mockResolvedValueOnce({ status: 'pending', pending: 1 })
    .mockResolvedValueOnce({ status: 'pending', pending: 1 });
  await runRelease(options);
  expect(options.prompts.confirm).toHaveBeenCalledTimes(2);
  expect(options.migrate).toHaveBeenCalledWith(images.migration, changed.fingerprint);
  expect(options.deploy).toHaveBeenCalledWith(images, changed);
  expect(options.commits).toHaveBeenLastCalledWith(changed);
  expect(options.prompts.note).toHaveBeenCalledWith(`Commits since ${changed.revision}`);
});

test('a busy host stops before building or deploying', async () => {
  const options = fixture();
  options.host.mockResolvedValue({ ...installed, busy: true });
  await expect(runRelease(options)).rejects.toThrow('Another host');
  expect(options.artifacts).not.toHaveBeenCalled();
  expect(options.deploy).not.toHaveBeenCalled();
});

test('older host tools require explicit configuration before inspecting and deploying', async () => {
  const options = fixture();
  options.host.mockResolvedValueOnce(undefined);
  await runRelease(options);
  expect(options.configure).toHaveBeenCalledOnce();
  expect(options.deploy).toHaveBeenCalledOnce();
});

test('failed image verification stops before migrations or deployment', async () => {
  const options = fixture();
  options.verify.mockRejectedValue(new InfraFailure('Wrong source label', 1));
  await expect(runRelease(options)).rejects.toThrow('Wrong source label');
  expect(options.migrations).not.toHaveBeenCalled();
  expect(options.deploy).not.toHaveBeenCalled();
});

test('resuming an unhealthy installed image redeploys before verifying again', async () => {
  const options = fixture();
  options.host.mockResolvedValue({ ...installed, runtime: images.runtime, revision: sha });
  options.check.mockRejectedValueOnce(new InfraFailure('HTTPS unavailable', 1));
  await runRelease(options);
  expect(options.deploy).toHaveBeenCalledOnce();
  expect(options.check).toHaveBeenCalledTimes(2);
  expect(options.prompts.confirm).not.toHaveBeenCalled();
});

test('the commit preview precedes infrastructure review and automatic deployment', async () => {
  const options = fixture();
  options.reviewInfrastructure = true;
  await runRelease(options);
  expect(options.commits).toHaveBeenCalledOnce();
  expect(options.commits.mock.invocationCallOrder[0]).toBeLessThan(
    z.number().parse(options.infrastructure.mock.invocationCallOrder[0]),
  );
  expect(options.infrastructure.mock.invocationCallOrder[0]).toBeLessThan(
    z.number().parse(options.deploy.mock.invocationCallOrder[0]),
  );
});

test('an unavailable comparison stops before building or changing the host', async () => {
  const options = fixture();
  options.commits.mockRejectedValue(new InfraFailure('Commit comparison unavailable', 1));
  await expect(runRelease(options)).rejects.toThrow('Commit comparison unavailable');
  expect(options.artifacts).not.toHaveBeenCalled();
  expect(options.deploy).not.toHaveBeenCalled();
});

test('reviewing SQL returns to the menu and cancellation prevents deployment', async () => {
  const options = fixture();
  const reviewSql = vi.fn<(sql: string) => void>();

  const pending = {
    status: 'pending' as const,
    pending: 1,
    preview: { fingerprint: installed.fingerprint, steps: [] },
    sql: 'SELECT 1',
  };

  options.migrations.mockResolvedValue(pending);
  options.prompts.select.mockResolvedValueOnce('review').mockResolvedValueOnce('cancel');
  await expect(runRelease({ ...options, prompts: { ...options.prompts, reviewSql } })).rejects.toThrow(
    'Stopped before',
  );
  expect(reviewSql).toHaveBeenCalledWith('SELECT 1');
  expect(options.migrate).not.toHaveBeenCalled();
  expect(options.deploy).not.toHaveBeenCalled();
});

test('same-count changes require fresh approval and only forward the final fingerprint', async () => {
  const options = fixture();

  const pending = {
    status: 'pending' as const,
    pending: 1,
    preview: { fingerprint: installed.fingerprint, steps: [] },
    sql: 'SELECT 1',
  };

  const changed = { ...pending, preview: { fingerprint: 'b'.repeat(64), steps: [] }, sql: 'SELECT 2' };
  options.migrations.mockResolvedValueOnce(pending).mockResolvedValueOnce(changed).mockResolvedValueOnce(changed);
  await runRelease({ ...options, mode: 'application' });
  expect(options.prompts.confirm).toHaveBeenCalledTimes(2);
  expect(JSON.stringify(options.prompts.confirm.mock.calls)).not.toContain('SELECT');
  expect(options.migrate).toHaveBeenCalledWith(images.migration, installed.fingerprint, changed.preview.fingerprint);
});
