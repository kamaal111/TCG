import type { CreateRule, ESTree } from '@oxlint/plugins';

function isFunctionExpression(callee: ESTree.CallExpression['callee']): boolean {
  switch (callee.type) {
    case 'ArrowFunctionExpression':
    case 'FunctionExpression':
      return true;
    case 'ChainExpression':
    case 'TSAsExpression':
    case 'TSInstantiationExpression':
    case 'TSNonNullExpression':
    case 'TSSatisfiesExpression':
    case 'TSTypeAssertion':
      return isFunctionExpression(callee.expression);
    case 'SequenceExpression': {
      const last = callee.expressions.at(-1);

      return last != null && isFunctionExpression(last);
    }

    default:
      return false;
  }
}

function isFunctionMethod(callee: ESTree.CallExpression['callee'], methods: readonly string[]): boolean {
  if (callee.type !== 'MemberExpression' || !isFunctionExpression(callee.object)) {
    return false;
  }

  const { property, computed } = callee;

  if (computed) {
    return property.type === 'Literal' && methods.some(method => method === property.value);
  }

  return property.type === 'Identifier' && methods.includes(property.name);
}

export const noIife = {
  meta: {
    type: 'problem',
    messages: { namedFunction: 'Declare a named function and call it separately.' },
  },
  create(context) {
    return {
      CallExpression(node) {
        const { callee } = node;

        if (
          isFunctionExpression(callee) ||
          isFunctionMethod(callee, ['call', 'apply']) ||
          (callee.type === 'CallExpression' && isFunctionMethod(callee.callee, ['bind']))
        ) {
          context.report({ node, messageId: 'namedFunction' });
        }
      },
      NewExpression(node) {
        if (isFunctionExpression(node.callee)) {
          context.report({ node, messageId: 'namedFunction' });
        }
      },
      TaggedTemplateExpression(node) {
        if (isFunctionExpression(node.tag)) {
          context.report({ node, messageId: 'namedFunction' });
        }
      },
    };
  },
} satisfies CreateRule;
