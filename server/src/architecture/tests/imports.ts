import { Lang, parse } from '@ast-grep/napi';

export function imports(source: string): string[] {
  const root = parse(Lang.TypeScript, source).root();

  const statements = root.findAll({
    rule: {
      any: [
        { kind: 'import_statement' },
        { kind: 'export_statement' },
        { kind: 'call_expression', has: { field: 'function', kind: 'import' } },
      ],
    },
  });

  const result: string[] = [];

  for (const statement of statements) {
    const specifier =
      statement.field('source') ??
      statement
        .field('arguments')
        ?.children()
        .find(child => child.isNamed() && child.kind() !== 'comment');

    if (specifier == null) {
      continue;
    }

    const template =
      specifier.kind() === 'template_string' &&
      !specifier.children().some(child => child.kind() === 'template_substitution');

    if (specifier.kind() === 'string' || template) {
      result.push(specifier.text().slice(1, -1));
    }
  }

  return result;
}
