import { RuleTester } from 'oxlint/plugins-dev';

import plugin from '../src/index.ts';

RuleTester.describe = describe;

RuleTester.it = it;

const tester = new RuleTester({ languageOptions: { parserOptions: { lang: 'ts' } } });

tester.run('no-inline-drizzle-sql', plugin.rules['no-inline-drizzle-sql'], {
  valid: [
    "import { eq, type SQL } from 'drizzle-orm';",
    "import type * as drizzle from 'drizzle-orm';",
    "export { eq, type SQL } from 'drizzle-orm';",
    "export { ftsMatch } from 'drizzle-extensions/sqlite';",
  ],
  invalid: [
    { code: "import { sql as fragment } from 'drizzle-orm';", errors: [{ messageId: 'inlineSql' }] },
    { code: "import * as drizzle from 'drizzle-orm/sql';", errors: [{ messageId: 'inlineSql' }] },
    { code: "export { sql as fragment } from 'drizzle-orm';", errors: [{ messageId: 'inlineSql' }] },
    { code: "export * from 'drizzle-orm/sql';", errors: [{ messageId: 'exportAll' }] },
  ],
});

tester.run('no-native-sqlite', plugin.rules['no-native-sqlite'], {
  valid: ['database.select().from(items).all();', 'database[method]("select 1");'],
  invalid: [
    { code: 'database.prepare("select 1");', errors: [{ messageId: 'nativeSqlite' }] },
    { code: 'database["exec"]("select 1");', errors: [{ messageId: 'nativeSqlite' }] },
  ],
});

tester.run('no-default-parameters', plugin.rules['no-default-parameters'], {
  valid: [
    'export function repeat(count: number | undefined) { return count; }',
    'export function repeat(count?: number) { return count; }',
    'export function repeat(values: number[]) { const [count = 2] = values; return count; }',
  ],
  invalid: [
    { code: 'export function repeat(count = 2) { return count; }', errors: [{ messageId: 'explicitArgument' }] },
    { code: 'export const repeat = (count = 2) => count;', errors: [{ messageId: 'explicitArgument' }] },
    {
      code: 'export const actions = { repeat(count = 2) { return count; } };',
      errors: [{ messageId: 'explicitArgument' }],
    },
    {
      code: 'export class Repeater { constructor(readonly count = 2) {} }',
      errors: [{ messageId: 'explicitArgument' }],
    },
    {
      code: 'export function repeat({ counts: [count = 2] }: { counts: number[] }) { return count; }',
      errors: [{ messageId: 'explicitArgument' }],
    },
  ],
});

tester.run('prefer-compact-map', plugin.rules['prefer-compact-map'], {
  valid: [
    'pages.flatMap(page => page.slots);',
    'entries.flatMap(entry => [entry.id, entry.source]);',
    'values.flatMap(value => valid(value) ? [null] : []);',
    'values.flatMap(value => [...value.items]);',
    'values.filter(value => value.enabled).map((value, index) => [index, value.id]);',
    'values.filter(value => value.visible).map(value => value.enabled ? value.id : null);',
    'groups.values().filter(group => group.enabled).map(group => group.id).toArray();',
    'Iterator.from(groups).filter(group => group.enabled).map(group => group.id);',
  ],
  invalid: [
    { code: 'values.flatMap(value => valid(value) ? [value] : []);', errors: [{ messageId: 'optionalResult' }] },
    {
      code: 'values.flatMap(value => { if (!valid(value)) return []; const id = value.id; return [id]; });',
      errors: [{ messageId: 'optionalResult' }],
    },
    {
      code: 'values.filter(value => value.enabled).map(value => value.id);',
      errors: [{ messageId: 'filterMap' }],
    },
    {
      code: 'Object.values(records).filter(Boolean).map(value => value.id);',
      errors: [{ messageId: 'filterMap' }],
    },
  ],
});

tester.run('no-iife', plugin.rules['no-iife'], {
  valid: [
    'function compute() { return 1; } const value = compute();',
    'const compute = () => 1; const value = compute();',
    'const values = items.map(() => 1);',
    'schedule(function work() {});',
    'const invoke = (() => 1).bind(null);',
  ],
  invalid: [
    { code: 'const value = (() => 1)();', errors: [{ messageId: 'namedFunction' }] },
    { code: 'void async function work() {}();', errors: [{ messageId: 'namedFunction' }] },
    { code: '(function () {}).call(this);', errors: [{ messageId: 'namedFunction' }] },
    { code: '(() => 1)["apply"](null);', errors: [{ messageId: 'namedFunction' }] },
    { code: '(() => 1).bind(null)();', errors: [{ messageId: 'namedFunction' }] },
    { code: '((() => 1) as () => number)();', errors: [{ messageId: 'namedFunction' }] },
    { code: '(0, () => 1)();', errors: [{ messageId: 'namedFunction' }] },
    { code: 'new (function () {})();', errors: [{ messageId: 'namedFunction' }] },
    { code: '(() => 1)`value`;', errors: [{ messageId: 'namedFunction' }] },
  ],
});
