import { sql, type SQL, type SQLWrapper } from 'drizzle-orm';

type Value = SQLWrapper | string | number | bigint | boolean | null;

type CaseBranch<T> = Readonly<{ when: Value; result: Value & (SQLWrapper | T) }>;

export function caseWhen<T>(branches: readonly CaseBranch<T>[], otherwise: Value & (SQLWrapper | T)): SQL<T> {
  const fallback = sql<T>`${otherwise}`;

  if (branches.length === 0) {
    return fallback;
  }

  return sql<T>`case ${caseBranches(branches)} else ${fallback} end`;
}

export function caseOn<T>(
  operand: SQLWrapper,
  branches: readonly CaseBranch<T>[],
  otherwise: Value & (SQLWrapper | T),
): SQL<T> {
  const fallback = sql<T>`${otherwise}`;

  if (branches.length === 0) {
    return fallback;
  }

  return sql<T>`case ${operand} ${caseBranches(branches)} else ${fallback} end`;
}

function caseBranches(branches: readonly CaseBranch<unknown>[]): SQL {
  return sql.join(
    branches.map(({ when, result }) => sql`when ${when} then ${result}`),
    sql` `,
  );
}

export function scalarSubquery<T>(query: SQLWrapper): SQL<T> {
  return sql<T>`(${query.getSQL()})`;
}

export function expression<T>(value: SQLWrapper): SQL<T> {
  return sql<T>`${value}`;
}
