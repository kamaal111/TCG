type ListOptions = Readonly<Record<string, readonly string[] | undefined>>;

export interface ListFilter<Context, Match> {
  readonly apply: (context: Context, values: readonly string[]) => Match;
}

export function applyListFilters<Context, Match>(
  filters: Readonly<Record<string, ListFilter<Context, Match>>>,
  context: Context,
  options: ListOptions,
) {
  const matches: Match[] = [];

  for (const [key, filter] of Object.entries(filters)) {
    const values = options[key];

    if (values != null && values.length > 0) {
      matches.push(filter.apply(context, values));
    }
  }

  return matches;
}

export function listSortRegistry<Rule>(fields: Readonly<Record<string, Rule>>) {
  const orders = new Map<string, { rule: Rule; descending: boolean }>(
    Object.entries(fields).flatMap(([field, rule]) => {
      return [
        [`${field}_asc`, { rule, descending: false }] as const,
        [`${field}_desc`, { rule, descending: true }] as const,
      ];
    }),
  );

  return {
    keys: [...orders.keys()],
    get: (sort: string | undefined) => (sort != null ? orders.get(sort) : undefined),
  };
}
