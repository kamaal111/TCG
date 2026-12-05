import type { CreateRule, ESTree } from '@oxlint/plugins';

function isOptionalResult(expression: ESTree.Expression): boolean {
  switch (expression.type) {
    case 'ArrayExpression':
      return (
        expression.elements.length === 0 ||
        (expression.elements.length === 1 &&
          expression.elements[0] != null &&
          !['SpreadElement', 'NullLiteral'].includes(expression.elements[0].type) &&
          !(expression.elements[0].type === 'Literal' && expression.elements[0].value == null))
      );
    case 'ConditionalExpression':
      return isOptionalResult(expression.consequent) && isOptionalResult(expression.alternate);
    default:
      return false;
  }
}

function hasCompatibleReturns(statement: ESTree.Statement): boolean {
  switch (statement.type) {
    case 'ReturnStatement':
      return statement.argument != null && isOptionalResult(statement.argument);
    case 'IfStatement':
      return (
        hasCompatibleReturns(statement.consequent) &&
        (statement.alternate == null || hasCompatibleReturns(statement.alternate))
      );
    case 'BlockStatement':
      return statement.body.every(hasCompatibleReturns);
    case 'VariableDeclaration':
    case 'ExpressionStatement':
      return true;
    default:
      return false;
  }
}

function calledMember(node: ESTree.Node) {
  if (node.type !== 'CallExpression' || node.callee.type !== 'MemberExpression' || node.callee.computed) {
    return undefined;
  }

  return node.callee;
}

function isIteratorSource(expression: ESTree.Expression): boolean {
  const member = calledMember(expression);

  if (member == null || member.property.type !== 'Identifier') {
    return false;
  }

  if (member.object.type === 'Identifier' && member.object.name === 'Iterator') {
    return member.property.name === 'from';
  }

  if (['keys', 'values', 'entries'].includes(member.property.name)) {
    return member.object.type !== 'Identifier' || member.object.name !== 'Object';
  }

  return isIteratorSource(member.object);
}

function isUnaryArrow(
  callback: ESTree.CallExpression['arguments'][number] | undefined,
): callback is ESTree.ArrowFunctionExpression {
  return callback?.type === 'ArrowFunctionExpression' && !callback.async && callback.params.length === 1;
}

function returnsExplicitlyNullish(expression: ESTree.ArrowFunctionExpression['body']): boolean {
  switch (expression.type) {
    case 'Literal':
      return expression.value === null;
    case 'Identifier':
      return expression.name === 'undefined';
    case 'UnaryExpression':
      return expression.operator === 'void';
    case 'ConditionalExpression':
      return returnsExplicitlyNullish(expression.consequent) || returnsExplicitlyNullish(expression.alternate);
    case 'BlockStatement':
      return expression.body.some(statement => {
        return (
          statement.type === 'ReturnStatement' &&
          (statement.argument == null || returnsExplicitlyNullish(statement.argument))
        );
      });
    default:
      return false;
  }
}

function isFilterMap(call: ESTree.CallExpression, receiver: ESTree.Expression): boolean {
  const filter = calledMember(receiver);
  const mapper = call.arguments[0];

  return (
    receiver.type === 'CallExpression' &&
    filter?.property.type === 'Identifier' &&
    filter.property.name === 'filter' &&
    receiver.arguments.length === 1 &&
    call.arguments.length === 1 &&
    (isUnaryArrow(receiver.arguments[0]) ||
      (receiver.arguments[0]?.type === 'Identifier' && receiver.arguments[0].name === 'Boolean')) &&
    isUnaryArrow(mapper) &&
    !returnsExplicitlyNullish(mapper.body) &&
    !isIteratorSource(filter.object)
  );
}

export const preferCompactMap = {
  meta: {
    type: 'suggestion',
    messages: {
      optionalResult: 'Use compactMap to transform each input into at most one result.',
      filterMap: 'Use compactMap to filter and transform this array in one pass.',
    },
  },
  create(context) {
    return {
      CallExpression(node) {
        const callee = calledMember(node);

        if (callee?.property.type !== 'Identifier') {
          return;
        }

        if (callee.property.name === 'map' && isFilterMap(node, callee.object)) {
          context.report({ node: callee.property, messageId: 'filterMap' });

          return;
        }

        if (callee.property.name !== 'flatMap') {
          return;
        }

        const callback = node.arguments[0];

        if (
          callback == null ||
          (callback.type !== 'ArrowFunctionExpression' && callback.type !== 'FunctionExpression')
        ) {
          return;
        }

        const { body } = callback;

        if (body == null) {
          return;
        }

        const optionalResult =
          body.type === 'BlockStatement'
            ? body.body.at(-1)?.type === 'ReturnStatement' && hasCompatibleReturns(body)
            : isOptionalResult(body);

        if (optionalResult) {
          context.report({ node: callee.property, messageId: 'optionalResult' });
        }
      },
    };
  },
} satisfies CreateRule;
