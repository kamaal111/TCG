import { compactMap } from '@kamaalio/kamaal/arrays';
import {
  lower,
  normalizeNFKC,
  orderedDistinctArray,
  regexpReplaceAll,
  splitPart,
  upper,
} from 'drizzle-extensions/postgres';
import { and, eq, ilike, inArray, isNotNull, ne, or, type SQL, type SQLWrapper } from 'drizzle-orm';
import type { PgColumn } from 'drizzle-orm/pg-core';

import { CARD_GAME_MAP, type CardGame } from '../../card-pricing/types.ts';
import { CARD_NUMBER_MARKER, parseCardNumberAlias } from '../../card-search/query.ts';
import type { CardListChoices } from '../../cards/list-page.ts';
import type { cardListOptionFilters } from '../../cards/schemas/list-filters.ts';
import { illustratorMatchKey } from '../../schemas/illustrator-filter.ts';
import { applyListFilters, type ListFilter } from '../../schemas/list-options.ts';
import { rarityChoices } from '../../schemas/rarity-filter.ts';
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
  catalogMatch?: SQL;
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

function cardListSearch(columns: CardListColumns, query: string, game?: CardGame) {
  const pattern = literalSubstringPattern(query);

  const literal = or(
    ilike(columns.name, pattern),
    ilike(columns.englishSearchAlias, pattern),
    ilike(columns.setName, pattern),
    ilike(columns.cardNumber, pattern),
    ilike(columns.illustrator, pattern),
  );

  const games = game != null ? [game] : Object.values(CARD_GAME_MAP);
  const searches = games.map(game => ({ game, alias: parseCardNumberAlias(game, query) }));

  if (searches.every(({ alias }) => alias == null)) {
    return literal;
  }

  const matches = ({ alias }: (typeof searches)[number]) => {
    if (alias == null || alias.kind === 'shorthand') {
      return or(literal, alias?.prefix === '' ? eq(upper(columns.cardNumber), alias.number) : undefined);
    }

    const trimmed = regexpReplaceAll(columns.cardNumber, String.raw`^\s+|\s+$`, '');
    const printed = upper(normalizeNFKC(regexpReplaceAll(trimmed, `^${CARD_NUMBER_MARKER}`, '')));

    const number =
      alias.kind === 'collector' ? regexpReplaceAll(splitPart(printed, '/', 1), '^0+(?=[0-9]+$)', '') : printed;

    const qualifier = literalSubstringPattern(alias.prefix);

    const name =
      alias.prefix !== ''
        ? or(ilike(columns.name, qualifier), ilike(columns.englishSearchAlias, qualifier))
        : undefined;

    return and(eq(number, alias.number), name);
  };

  return or(...searches.map(search => and(eq(columns.game, search.game), matches(search))));
}

export function cardListPredicates(columns: CardListColumns, filters: CardListFilters) {
  const registered = applyListFilters(filtersByKey, columns, {
    rarity: filters.rarities,
    set_name: filters.setNames,
    illustrator: filters.illustrators,
  });

  const { query, catalogMatch } = filters;

  return {
    game: filters.game !== undefined ? eq(columns.game, filters.game) : undefined,
    setChoice: ne(columns.setName, ''),
    rarityChoice: and(isNotNull(columns.rarity), ne(columns.rarity, '')),
    illustratorChoice: (game: SQLWrapper) => and(eq(game, CARD_GAME_MAP.POKEMON), isNotNull(columns.illustrator)),
    matches: and(
      ...registered,
      query !== undefined ? or(cardListSearch(columns, query, filters.game), catalogMatch) : undefined,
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
