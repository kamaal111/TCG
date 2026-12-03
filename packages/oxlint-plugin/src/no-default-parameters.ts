import type { CreateRule, ESTree } from '@oxlint/plugins';

type Parameter = ESTree.ArrowFunctionExpression['params'][number];

export const noDefaultParameters = {
  meta: {
    type: 'problem',
    messages: { explicitArgument: 'Pass this argument explicitly.' },
  },
  create(context) {
    function checkPattern(pattern: Parameter): void {
      switch (pattern.type) {
        case 'AssignmentPattern':
          context.report({ node: pattern.right, messageId: 'explicitArgument' });
          checkPattern(pattern.left);
          break;
        case 'ObjectPattern':
          for (const property of pattern.properties) {
            if (property.type === 'Property') {
              checkPattern(property.value);
            }
          }

          break;
        case 'ArrayPattern':
          for (const element of pattern.elements) {
            if (element != null) {
              checkPattern(element);
            }
          }

          break;
        case 'RestElement':
          checkPattern(pattern.argument);
          break;
        case 'TSParameterProperty':
          checkPattern(pattern.parameter);
          break;
        case 'Identifier':
          break;
      }
    }

    return {
      ArrowFunctionExpression(node) {
        node.params.forEach(checkPattern);
      },
      FunctionDeclaration(node) {
        node.params.forEach(checkPattern);
      },
      FunctionExpression(node) {
        node.params.forEach(checkPattern);
      },
    };
  },
} satisfies CreateRule;
