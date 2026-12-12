import { parse, type Statement, type QName } from 'pgsql-ast-parser';
import z from 'zod';

import { migrationFingerprint, PlannedStepSchema } from '../../server/src/db/migration-plan.ts';

const OperationSchema = z.object({
  operation: z.string(),
  table: z.string().optional(),
  object: z.string().optional(),
  columns: z.array(z.string()).optional(),
});

export const MigrationPreviewSchema = z.object({
  fingerprint: z.string().regex(/^[a-f0-9]{64}$/),
  steps: z.array(
    PlannedStepSchema.omit({ sql: true, folderMillis: true }).extend({
      timestamp: z.number().int(),
      kind: z.enum(['sql', 'ledger']),
      operations: z.array(OperationSchema),
      warnings: z.array(z.string()),
    }),
  ),
});

export type MigrationPreview = z.infer<typeof MigrationPreviewSchema>;

type Operation = z.infer<typeof OperationSchema>;

type Step = z.infer<typeof PlannedStepSchema>;

function qualified(value: QName) {
  return value.schema ? `${value.schema}.${value.name}` : value.name;
}

function describe(statement: Statement, warnings: Set<string>): Operation[] {
  const operation = statement.type.toUpperCase();

  switch (statement.type) {
    case 'create index':
      warnings.add(
        statement.concurrently
          ? 'Concurrent indexes cannot run inside a transaction'
          : 'May block writes while building the index',
      );

      return [{ operation, table: qualified(statement.table), object: statement.indexName?.name }];
    case 'create table':
      return [{ operation, table: qualified(statement.name) }];
    case 'alter table':
      warnings.add('May lock the table');

      return statement.changes.map(change => {
        if (change.type === 'drop column') {
          warnings.add('Destructive – drops a column');
        }

        if (change.type === 'alter column' && change.alter.type === 'set type') {
          warnings.add('May rewrite existing data');
        }

        let columns: string[] | undefined;

        if (change.type === 'add column') {
          columns = [change.column.name.name];
        } else if (change.type === 'drop column' || change.type === 'alter column') {
          columns = [change.column.name];
        }

        return { operation: operation + ' ' + change.type.toUpperCase(), table: qualified(statement.table), columns };
      });
    case 'drop table':
      warnings.add('Destructive – drops a table');

      return statement.names.map(name => ({ operation, table: qualified(name) }));
    case 'truncate table':
      warnings.add('Destructive – removes all rows');

      return statement.tables.map(name => ({ operation, table: qualified(name) }));
    case 'update':
      warnings.add('Modifies existing data');

      return [{ operation, table: qualified(statement.table), columns: statement.sets.map(set => set.column.name) }];
    case 'insert':
      warnings.add('Adds data');

      return [{ operation, table: qualified(statement.into) }];
    case 'delete':
      warnings.add('Deletes existing data');

      return [{ operation, table: qualified(statement.from) }];
    default:
      warnings.add('Manual review required');

      return [{ operation }];
  }
}

function analyze(sql: string, warnings: Set<string>): Operation[] {
  try {
    // The parser lacks PostgreSQL's JSON path operators. Normalize only the analysis copy.
    const statements = parse(sql.replaceAll('#>>', '->>').replaceAll('#>', '->'));

    if (statements.length) {
      return statements.flatMap(statement => describe(statement, warnings));
    }
  } catch {
    // Unsupported PostgreSQL syntax must remain visible for manual review.
  }

  warnings.add('Manual review required');

  return [{ operation: 'SQL statement' }];
}

export function previewMigrations(steps: Step[]) {
  const preview: MigrationPreview = {
    fingerprint: migrationFingerprint(steps),
    steps: steps.map(step => {
      const warnings = new Set<string>();
      const operations = step.sql.flatMap(sql => analyze(sql, warnings));

      return {
        name: step.name,
        timestamp: step.folderMillis,
        hash: step.hash,
        kind: step.sql.length ? 'sql' : 'ledger',
        operations,
        warnings: [...warnings],
      };
    }),
  };

  const sql = steps
    .map(step => {
      return `-- ${step.name}\n${step.sql.length ? step.sql.join('--> statement-breakpoint') : '-- Migration history update'}`;
    })
    .join('\n\n');

  return { preview, sql };
}

export function terminalText(text: string) {
  return text.replace(/[^\P{Cc}\n\t]/gu, '�');
}

export function renderPreview(preview: MigrationPreview) {
  const lines = preview.steps.map((step, index) => {
    const date = new Date(step.timestamp).toISOString().replace('T', ' ').replace('.000Z', ' UTC');

    return [
      `${String(index + 1).padStart(2, '0')}  ${step.name.slice(15)}  (${date})`,
      ...(step.kind === 'ledger' ? ['    Migration history update'] : []),
      ...step.operations.map(
        op => '    ' + [op.operation, op.object, op.table, op.columns?.join(', ')].filter(Boolean).join('  '),
      ),
      ...step.warnings.map(warning => '    ⚠ ' + warning),
    ].join('\n');
  });

  const count = preview.steps.reduce((total, step) => total + step.warnings.length, 0);

  return terminalText([...lines, `${lines.length} pending step(s) · ${count} warning(s)`].join('\n\n'));
}
