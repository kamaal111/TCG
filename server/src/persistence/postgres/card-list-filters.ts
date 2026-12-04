import { compactMap } from '@kamaalio/kamaal/arrays';
import { lower, orderedDistinctArray, upper } from 'drizzle-extensions/postgres';
import { and, eq, ilike, inArray, isNotNull, ne, or, type SQL, type SQLWrapper } from 'drizzle-orm';
import type { PgColumn } from 'drizzle-orm/pg-core';

import { CARD_GAME_MAP, type CardGame } from '../../card-pricing/types.ts';
import type { CardListChoices } from '../../cards/list-page.ts';
import type { cardListOptionFilters } from '../../cards/schemas/list-filters.ts';
import { illustratorMatchKey } from '../../schemas/illustrator-filter.ts';
import { applyListFilters, type ListFilter } from '../../schemas/list-options.ts';
import { rarityChoices } from '../../schemas/rarity-filter.ts';
import { parseCardNumberAlias } from '../../utils/card-search-query.ts';
import { literalSubstringPattern } from '../../utils/search.ts';

export type CardListColumns = Readonly<{
  game: SQLWrapper;
  setName: SQLWrapper;
  illustrator: SQLWrapper;
  rarity: SQLWrapper;
  name: SQLWrapper;
  englishSearchAlias: SQLWrapper;
  cardNumber: SQLWrapper;
}>;

type CardListFilters = Readonly<{
  game?: CardGame;
  setNames: readonly string[];
  illustrators: readonly string[];
  rarities?: readonly string[];
  query?: string;
}>;

const filtersByKey = {
  rarity: {
    apply: (columns, values) => inArray(columns.rarity, [...values]),
  },
  set_name: {
    apply: (columns, values) => inArray(columns.setName, [...new Set(values)]),
  },
  illustrator: {
    apply: (columns, values) => {
      return and(
        eq(columns.game, CARD_GAME_MAP.POKEMON),
        inArray(lower(columns.illustrator), [...new Set(values.map(illustratorMatchKey))]),
      );
    },
  },
} satisfies Record<keyof typeof cardListOptionFilters, ListFilter<CardListColumns, SQL | undefined>>;

export function cardListPredicates(columns: CardListColumns, filters: CardListFilters) {
  const registered = applyListFilters(filtersByKey, columns, {
    rarity: filters.rarities,
    set_name: filters.setNames,
    illustrator: filters.illustrators,
  });

  const { query } = filters;
  const pattern = query !== undefined ? literalSubstringPattern(query) : undefined;

  const inferredNumbers =
    query === undefined
      ? []
      : compactMap(filters.game === undefined ? Object.values(CARD_GAME_MAP) : [filters.game], game => {
          const alias = parseCardNumberAlias(game, query);

          return alias?.prefix === ''
            ? and(eq(columns.game, game), eq(upper(columns.cardNumber), alias.number))
            : undefined;
        });

  return {
    game: filters.game !== undefined ? eq(columns.game, filters.game) : undefined,
    setChoice: ne(columns.setName, ''),
    rarityChoice: and(isNotNull(columns.rarity), ne(columns.rarity, '')),
    illustratorChoice: (game: SQLWrapper) => and(eq(game, CARD_GAME_MAP.POKEMON), isNotNull(columns.illustrator)),
    matches: and(
      ...registered,
      pattern !== undefined
        ? or(
            ilike(columns.name, pattern),
            ilike(columns.englishSearchAlias, pattern),
            ilike(columns.setName, pattern),
            ilike(columns.cardNumber, pattern),
            ilike(columns.illustrator, pattern),
            ...inferredNumbers,
          )
        : undefined,
    ),
  };
}

type CardListChoiceRow = Readonly<{ name: string | null }>;

export function cardListChoices(
  sets: CardListChoiceRow[],
  illustrators: CardListChoiceRow[],
  rarities: CardListChoiceRow[],
): CardListChoices {
  return {
    availableSetNames: choiceNames(sets),
    availableIllustrators: choiceNames(illustrators),
    availableRarities: rarityChoices(choiceNames(rarities)),
  };
}

export function aggregateCardListChoices(column: PgColumn, include: SQLWrapper | undefined) {
  return orderedDistinctArray<string>(column, include);
}

function choiceNames(rows: CardListChoiceRow[]): string[] {
  return compactMap(rows, ({ name }) => name);
}
