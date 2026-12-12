import kamaalOxlintConfig from '@kamaal111/kamaal-quality-config/oxlint';
import { defineConfig } from 'oxlint';

const [importSeverity, sharedImportRestrictions] = kamaalOxlintConfig.rules['no-restricted-imports'];

const vitestGlobalImports = {
  name: 'vitest',
  importNames: [
    'suite',
    'test',
    'chai',
    'describe',
    'it',
    'expectTypeOf',
    'assertType',
    'expect',
    'assert',
    'vitest',
    'vi',
    'beforeAll',
    'afterAll',
    'beforeEach',
    'afterEach',
    'aroundEach',
    'aroundAll',
    'onTestFailed',
    'onTestFinished',
  ],
  message: 'Vitest globals are enabled. Use them directly instead of importing them from vitest.',
};

export default defineConfig({
  extends: [kamaalOxlintConfig],
  ignorePatterns: ['**/dist/**', '**/node_modules/**', '**/*.swift'],
  jsPlugins: ['@tcg/oxlint-plugin'],
  rules: {
    'tcg/no-default-parameters': 'error',
    'no-restricted-properties': [
      'error',
      { property: '_unsafeUnwrap', message: 'Check isOk() before reading the result value.' },
      { property: '_unsafeUnwrapErr', message: 'Check isErr() before reading the result error.' },
    ],
    'no-restricted-imports': [importSeverity, { ...sharedImportRestrictions, paths: [vitestGlobalImports] }],
    'vitest/no-standalone-expect': ['error', { additionalTestBlockFunctions: ['integrationTest'] }],
  },
  overrides: [
    { files: ['**/*.ts', '**/*.tsx', '**/*.mts', '**/*.cts'], rules: { 'tcg/one-exported-class': 'error' } },
    {
      files: ['server/src/persistence/**/*.ts'],
      excludeFiles: ['server/src/persistence/**/tests/**', 'server/src/persistence/**/*.test.ts'],
      rules: { 'tcg/no-inline-drizzle-sql': 'error' },
    },
    {
      files: ['server/src/persistence/sqlite/**/*.ts'],
      excludeFiles: ['server/src/persistence/sqlite/**/tests/**', 'server/src/persistence/sqlite/**/*.test.ts'],
      rules: { 'tcg/no-native-sqlite': 'error' },
    },
    {
      files: ['server/src/**'],
      rules: {
        'no-console': 'error',
      },
    },
    {
      files: ['server/src/**'],
      excludeFiles: ['server/src/tests/**', 'server/src/**/tests/**', 'server/src/**/*.test.ts'],
      rules: {
        'tcg/prefer-compact-map': 'error',
        'no-restricted-imports': [
          importSeverity,
          {
            ...sharedImportRestrictions,
            paths: [vitestGlobalImports],
            patterns: [
              ...sharedImportRestrictions.patterns,
              {
                group: ['**/tests/**'],
                message: 'Production code must not import test-only modules such as InMemoryObjectStorageClient.',
              },
            ],
          },
        ],
      },
    },
  ],
});
