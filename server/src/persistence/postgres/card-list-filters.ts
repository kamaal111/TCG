import { compactMap } from '@kamaalio/kamaal/arrays';
import { lower, orderedDistinctArray, upper } from 'drizzle-extensions/postgres';
import { and, eq, ilike, inArray, isNotNull, ne, or, type SQLWrapper } from 'drizzle-orm';
import type { PgColumn } from 'drizzle-orm/pg-core';

import { CARD_GAME_MAP, type CardGame } from '../../card-pricing/types.ts';
import type { CardListChoices } from '../../cards/list-page.ts';
import { rarityChoices } from '../../schemas/rarity-filter.ts';
import { parseCardNumberAlias } from '../../utils/card-search-query.ts';
import { literalSubstringPattern } from '../../utils/search.ts';

type CardListColumns = Readonly<{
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

export function cardListPredicates(columns: CardListColumns, filters: CardListFilters) {
  const pokemon = eq(columns.game, CARD_GAME_MAP.POKEMON);
  const illustrators = [...new Set(filters.illustrators.map(name => name.toLowerCase()))];
  const rarities = filters.rarities ?? [];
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
      rarities.length > 0 ? inArray(columns.rarity, rarities) : undefined,
      filters.setNames.length > 0 ? inArray(columns.setName, [...new Set(filters.setNames)]) : undefined,
      illustrators.length > 0 ? and(pokemon, inArray(lower(columns.illustrator), illustrators)) : undefined,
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
