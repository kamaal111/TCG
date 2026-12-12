import { migrationStatus } from './contracts.ts';
import { previewMigrations, renderPreview, terminalText } from './migration-preview.ts';
import { migrationFingerprint } from '../../server/src/db/migration-plan.ts';

const step = {
  name: '20261212185403_normalize_search_aliases',
  folderMillis: 1797101643000,
  hash: 'a'.repeat(64),
  sql: [
    `-- comment
UPDATE "card_price" SET "prices" = "raw" #>> '{secret}'; CREATE INDEX idx ON card(id);`,
  ],
};

test('preserves SQL, summarizes individual operations and keeps literals out of the approval', () => {
  const { sql, preview } = previewMigrations([step]);
  expect(sql).toContain(step.sql[0]);
  expect(JSON.stringify(preview)).not.toContain('secret');
  expect(preview.steps[0]?.operations).toEqual([
    { operation: 'UPDATE', table: 'card_price', columns: ['prices'] },
    { operation: 'CREATE INDEX', table: 'card', object: 'idx' },
  ]);
  expect(renderPreview(preview)).toContain('2 warning(s)');
  expect(terminalText('\x1b[2J\n')).toBe('�[2J\n');
});

test('flags destructive and unsupported SQL and separates ledger-only steps', () => {
  const { preview } = previewMigrations([
    { ...step, sql: ['DROP TABLE card; ALTER TABLE users DROP COLUMN email;', 'unknown syntax'] },
    { ...step, sql: [] },
  ]);

  expect(preview.steps[0]?.warnings).toContain('Destructive – drops a column');
  expect(preview.steps[0]?.warnings).toContain('Destructive – drops a table');
  expect(preview.steps[0]?.warnings).toContain('Manual review required');
  expect(preview.steps[1]?.kind).toBe('ledger');
});

test('requires a matching fingerprint and step count', () => {
  const ledger = { ...step, sql: [] };
  const fingerprint = migrationFingerprint([step, ledger]);
  expect(fingerprint).not.toBe(migrationFingerprint([ledger, step]));

  const status = (pending: number, sql: string[]) => {
    return migrationStatus(
      JSON.stringify({
        protocol: 1,
        status: 'pending',
        pending,
        preview: { steps: [{ ...step, sql }, ledger], fingerprint },
      }),
    );
  };

  expect(status(2, step.sql).preview?.fingerprint).toBe(fingerprint);
  expect(() => status(1, step.sql)).toThrow('Cannot determine');
  expect(() => status(2, ['SELECT 1'])).toThrow('Cannot determine');
});
