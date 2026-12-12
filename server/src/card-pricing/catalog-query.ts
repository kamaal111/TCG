import { parseCardSearchQuery } from '@tcg/card-search';
import {
  normalizeCollectorNumber,
  ONE_PIECE_PRINTED_NUMBER,
  POKEMON_COLLECTOR_NUMBER,
  pokemonPrintedNumber,
  pokemonSetAndNumber,
} from '@tcg/card-search/identifiers';

import { CARD_GAME_MAP, type CardGame } from './types.ts';
import type { GetRecordValues } from '../utils/type-utils.ts';
import { normalizeCardNumber } from './utils/query.ts';

export function catalogTerms(value: string): string[] {
  const normalized = value
    .normalize('NFKC')
    .toLowerCase()
    .replace(/\p{Script=Latin}/gu, letter => letter.normalize('NFD').replace(/\p{M}/gu, ''))
    .replace(/['’]/g, '');

  return normalized.match(/[\p{L}\p{N}\p{M}]+/gu) ?? [];
}

export function catalogNames(name: string, englishSearchAlias?: string) {
  const names = englishSearchAlias != null && englishSearchAlias !== name ? [name, englishSearchAlias] : [name];
  const terms = names.map(catalogTerms);

  return { names: terms.map(tokens => tokens.join(' ')), nameTokens: [...new Set(terms.flat())] };
}

export const CATALOG_IDENTIFIER_FIELD_MAP = {
  PROVIDER: 'provider',
  PRINTED: 'printed',
  COLLECTOR: 'collector',
} as const;

export interface CatalogIdentifier {
  readonly field: GetRecordValues<typeof CATALOG_IDENTIFIER_FIELD_MAP>;
  readonly value: string;
  readonly sets: readonly string[];
}

export function collectionCatalogQuery(query: string) {
  const { cardQuery } = parseCardSearchQuery(CARD_GAME_MAP.POKEMON, query);
  const terms = cardQuery.trim().split(/\s+/);
  const scoped = pokemonSetAndNumber(terms);
  const promo = pokemonPrintedNumber(terms.at(-1) ?? '')?.promo;

  if (scoped == null && promo?.expansionId == null) {
    return undefined;
  }

  const { identifiers } = buildCatalogQuery(CARD_GAME_MAP.POKEMON, query);
  const qualifier = scoped == null ? terms.slice(0, -1).join(' ') : '';

  return { identifiers, qualifier };
}

export function buildCatalogQuery(game: CardGame, query: string) {
  const { alias, cardQuery } = parseCardSearchQuery(game, query);
  const marked = alias != null && alias.kind !== 'shorthand';
  const words = cardQuery.trim().split(/\s+/);
  const last = normalizeCardNumber(words.at(-1) ?? '');
  const terms = catalogTerms(cardQuery);
  const illustratorTerms = cardQuery === query ? terms : catalogTerms(query);
  const identifiers: CatalogIdentifier[] = [];
  let requireIdentifier = false;
  let identifierTerms = catalogTerms(words.slice(0, -1).join(' '));

  if (game === CARD_GAME_MAP.ONE_PIECE && ONE_PIECE_PRINTED_NUMBER.test(last)) {
    identifiers.push(
      { field: CATALOG_IDENTIFIER_FIELD_MAP.PRINTED, value: last, sets: [] },
      { field: CATALOG_IDENTIFIER_FIELD_MAP.PROVIDER, value: last, sets: [] },
    );
    requireIdentifier = true;
  }

  if (game === CARD_GAME_MAP.POKEMON) {
    const printed = pokemonPrintedNumber(last);
    const setTerms = marked ? [alias.prefix, alias.number] : words;
    const sets = pokemonSetAndNumber(setTerms)?.expansionIds ?? [];

    if (sets.length > 0) {
      identifierTerms = [];
    }

    if (printed != null) {
      identifiers.push({ field: CATALOG_IDENTIFIER_FIELD_MAP.PRINTED, value: printed.number, sets });

      const promoSet = printed.promo?.expansionId;

      if (printed.promo != null && promoSet != null && (sets.length === 0 || sets.includes(promoSet))) {
        identifiers.push({
          field: CATALOG_IDENTIFIER_FIELD_MAP.COLLECTOR,
          value: normalizeCollectorNumber(printed.promo.collectorNumber),
          sets: [promoSet],
        });
      }
    } else if (POKEMON_COLLECTOR_NUMBER.test(last)) {
      identifiers.push({ field: CATALOG_IDENTIFIER_FIELD_MAP.COLLECTOR, value: normalizeCollectorNumber(last), sets });
    }

    requireIdentifier = marked || printed != null || sets.length > 0;
  }

  return { terms, illustratorTerms, identifiers, identifierTerms, requireIdentifier, identifierNameOnly: marked };
}
