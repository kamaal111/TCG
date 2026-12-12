import { imports } from './imports.ts';

test.each([
  ["import type { Card } from './card.ts'", ['./card.ts']],
  ["import 'hono'", ['hono']],
  ['export * from "pg"', ['pg']],
  ["export { x } from './x.ts'", ['./x.ts']],
  ["const load = () => import(/* lazy */ 'node:sqlite')", ['node:sqlite']],
  ['import(`./fixed.ts`)', ['./fixed.ts']],
  ['import(`./${name}.ts`)', []],
  ["import('a' + name)", []],
  ["// import 'pg'\nconst example = \"import('hono')\"", []],
  ["obj.import('pg')", []],
] as const)('extracts literal dependencies from %s', (source, expected) => {
  expect(imports(source)).toEqual(expected);
});
