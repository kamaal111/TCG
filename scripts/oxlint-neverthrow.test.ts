import { createLintFixture, lintFixture } from './oxlint-test-utils.ts';

const RULE_CODE = 'eslint(no-restricted-properties)';

test('Oxlint rejects unsafe result access through methods, brackets, and destructuring', async () => {
  const file = await createLintFixture(`
export const readValue = result => result._unsafeUnwrap();
export const readError = result => result['_unsafeUnwrapErr']();
export const copyMethod = ({ _unsafeUnwrap }) => _unsafeUnwrap;
`);

  const result = lintFixture(file, false);
  expect(result.status).toBe(1);
  expect(result.diagnostics.map(diagnostic => diagnostic.code)).toEqual([RULE_CODE, RULE_CODE, RULE_CODE]);
});

test('Oxlint accepts result access after checking the branch', async () => {
  const file = await createLintFixture(`
export const readResult = result => result.isOk() ? result.value : result.error;
`);

  const result = lintFixture(file, false);
  expect(result.status).toBe(0);
  expect(result.diagnostics).toEqual([]);
});
