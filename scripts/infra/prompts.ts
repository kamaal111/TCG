import childProcess from 'node:child_process';

import * as clack from '@clack/prompts';
import z from 'zod';

import type { Choice } from './digitalocean.ts';
import { InfraFailure } from './errors.ts';
import { terminalText, type MigrationPreview } from '../release/migration-preview.ts';

interface TextQuestion {
  message: string;
  initialValue?: string;
  validate?: (value: string) => string | undefined;
}

interface SelectionQuestion {
  message: string;
  options: Choice[];
  initialValue?: string;
}

interface ApprovalContext {
  kind: 'migrations' | 'provision' | 'upload';
  appReview?: {
    platform: 'ios' | 'macos';
    sha: string;
    version: string;
    teamID: string;
    apiHost: string;
    fingerprint: string;
  };
  review?: {
    target: string;
    running: string | null;
    sha: string;
    fingerprint: string;
    pendingMigrations?: number;
    preview?: MigrationPreview;
  };
}

export interface Prompts {
  reviewSql?(sql: string): void;
  text(question: TextQuestion): Promise<string>;
  password(message: string): Promise<string>;
  select(question: SelectionQuestion): Promise<string>;
  multiselect(question: Omit<SelectionQuestion, 'initialValue'>): Promise<string[]>;
  confirm(message: string, initialValue: boolean, context?: ApprovalContext): Promise<boolean>;
  note(message: string, title?: string): void;
}

function answer<T>(schema: z.ZodType<T>, value: string | boolean | string[] | symbol): T {
  if (clack.isCancel(value)) {
    throw new InfraFailure('Cancelled. Completed steps remain saved; unfinished changes were discarded.', 130);
  }

  const parsed = schema.safeParse(value);

  if (!parsed.success) {
    throw new InfraFailure('The terminal returned an invalid answer. Retry the wizard.', 1);
  }

  return parsed.data;
}

export const terminalPrompts: Prompts = {
  reviewSql(sql) {
    const safe = terminalText(sql);

    const input =
      process.env.NO_COLOR !== undefined
        ? safe
        : safe.replace(
            /\b(CREATE|ALTER|DROP|TABLE|INDEX|UPDATE|INSERT|DELETE|FROM|WHERE|INTO|SET|ON|AND|OR|VALUES|SELECT|COLUMN|ADD|TRUNCATE)\b/gi,
            '\x1b[36m$1\x1b[0m',
          );

    const pager = childProcess.spawnSync('less', ['-R', '-X'], {
      input,
      stdio: ['pipe', 'inherit', 'inherit'],
      env: { ...process.env, LESSSECURE: '1', LESS: '' },
    });

    if (pager.status !== 0) {
      console.log(safe);
    }
  },
  text: async question => {
    return answer(z.string(), await clack.text({ ...question, validate: value => question.validate?.(value ?? '') }));
  },
  password: async message => answer(z.string(), await clack.password({ message, mask: '*' })),
  select: async question => answer(z.string(), await clack.select(question)),
  multiselect: async question => answer(z.array(z.string()), await clack.multiselect({ ...question, required: false })),
  confirm: async (message, initialValue) => answer(z.boolean(), await clack.confirm({ message, initialValue })),
  note: (message, title) => clack.note(message, title),
};
