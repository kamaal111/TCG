import type { CreateRule, ESTree } from '@oxlint/plugins';

const DRIZZLE_CONSTRUCTORS = new Set(['sql', 'SQL', 'StringChunk', 'Param', 'Name', 'Placeholder']);
const NATIVE_SQLITE_METHODS: ReadonlySet<unknown> = new Set(['prepare', 'exec']);

function isDrizzleSqlModule(source: string | undefined) {
  return source === 'drizzle-orm' || source === 'drizzle-orm/sql' || source?.startsWith('drizzle-orm/sql/');
}

function isSqlConstructor(name: ESTree.ImportSpecifier['imported']) {
  return DRIZZLE_CONSTRUCTORS.has(name.type === 'Identifier' ? name.name : name.value);
}

const noInlineDrizzleSql = {
  meta: {
    type: 'problem',
    messages: {
      inlineSql: 'Use Drizzle query operators or a named drizzle-extensions function.',
      exportAll: 'Export named query helpers from drizzle-extensions.',
    },
  },
  create(context) {
    return {
      ImportDeclaration(node) {
        if (node.importKind === 'type' || !isDrizzleSqlModule(node.source.value)) {
          return;
        }

        for (const specifier of node.specifiers) {
          if (
            specifier.type !== 'ImportSpecifier' ||
            (specifier.importKind !== 'type' && isSqlConstructor(specifier.imported))
          ) {
            context.report({ node: specifier, messageId: 'inlineSql' });
          }
        }
      },
      ExportNamedDeclaration(node) {
        if (node.exportKind === 'type' || !isDrizzleSqlModule(node.source?.value)) {
          return;
        }

        for (const specifier of node.specifiers) {
          if (specifier.exportKind !== 'type' && isSqlConstructor(specifier.local)) {
            context.report({ node: specifier, messageId: 'inlineSql' });
          }
        }
      },
      ExportAllDeclaration(node) {
        if (node.exportKind !== 'type' && isDrizzleSqlModule(node.source.value)) {
          context.report({ node, messageId: 'exportAll' });
        }
      },
    };
  },
} satisfies CreateRule;

function isNativeSqliteAccess(node: ESTree.MemberExpression): boolean {
  if (node.computed) {
    return node.property.type === 'Literal' && NATIVE_SQLITE_METHODS.has(node.property.value);
  }

  return NATIVE_SQLITE_METHODS.has(node.property.name);
}

const noNativeSqlite = {
  meta: {
    type: 'problem',
    messages: {
      nativeSqlite: 'Use a Drizzle query or a named drizzle-extensions function.',
    },
  },
  create(context) {
    return {
      MemberExpression(node) {
        if (isNativeSqliteAccess(node)) {
          context.report({ node: node.property, messageId: 'nativeSqlite' });
        }
      },
    };
  },
} satisfies CreateRule;

export const persistenceRules = {
  'no-inline-drizzle-sql': noInlineDrizzleSql,
  'no-native-sqlite': noNativeSqlite,
};
