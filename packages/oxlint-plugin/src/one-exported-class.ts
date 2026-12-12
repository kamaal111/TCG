import type { CreateRule, ESTree } from '@oxlint/plugins';

export const oneExportedClass = {
  meta: {
    type: 'problem',
    messages: { extraClass: 'Export each class from its own TypeScript file.' },
  },
  create(context) {
    return {
      'Program:exit'(program: ESTree.Program) {
        const classes = new Map<string, ESTree.Node>();
        const exported = new Set<ESTree.Node>();
        const exportedNames = new Set<string>();

        for (const statement of program.body) {
          const declaration =
            statement.type === 'ExportNamedDeclaration' || statement.type === 'ExportDefaultDeclaration'
              ? statement.declaration
              : statement;

          if (declaration?.type === 'ClassDeclaration') {
            if (declaration.id != null) {
              classes.set(declaration.id.name, declaration);
            }

            if (declaration !== statement) {
              exported.add(declaration);
            }
          }

          if (declaration?.type === 'VariableDeclaration') {
            for (const { id, init } of declaration.declarations) {
              if (id.type === 'Identifier' && init?.type === 'ClassExpression') {
                classes.set(id.name, init);

                if (declaration !== statement) {
                  exported.add(init);
                }
              }
            }
          }

          if (statement.type === 'ExportNamedDeclaration' && statement.source == null) {
            for (const specifier of statement.specifiers) {
              if (specifier.exportKind !== 'type' && specifier.local.type === 'Identifier') {
                exportedNames.add(specifier.local.name);
              }
            }
          }

          if (statement.type === 'ExportDefaultDeclaration') {
            if (declaration?.type === 'Identifier') {
              exportedNames.add(declaration.name);
            }

            if (declaration?.type === 'ClassExpression') {
              exported.add(declaration);
            }
          }
        }

        for (const name of exportedNames) {
          const declaration = classes.get(name);

          if (declaration != null) {
            exported.add(declaration);
          }
        }

        const [, ...extra] = [...exported].sort((a, b) => a.range[0] - b.range[0]);

        for (const node of extra) {
          context.report({ node, messageId: 'extraClass' });
        }
      },
    };
  },
} satisfies CreateRule;
