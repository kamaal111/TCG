import { cardSearchRules } from '../../card-search/rules.ts';

export const ONE_PIECE_CARD_NUMBER = new RegExp(cardSearchRules.onePiece.provider, 'i');
export const ONE_PIECE_PRINTED_NUMBER = new RegExp(cardSearchRules.onePiece.printed, 'i');
export const POKEMON_COLLECTOR_NUMBER = new RegExp(cardSearchRules.pokemon.collector, 'i');

const POKEMON_EXPANSION_ID = new RegExp(cardSearchRules.pokemon.setCode, 'i');

const NUMERIC_CARD_NUMBER = /^\d+$/;

const POKEMON_SET_AND_NUMBER_TERM_COUNT = 2;

const PRINTED_CARD_NUMBER = new RegExp(cardSearchRules.pokemon.printed, 'i');

const SET_SUFFIX_CARD_NUMBER = new RegExp(cardSearchRules.pokemon.promo);

const PROMO_EXPANSION_BY_SUFFIX = new Map(Object.entries(cardSearchRules.pokemon.promoExpansions));

const PROMO_EXPANSION_IDS = new Set(PROMO_EXPANSION_BY_SUFFIX.values());

export function normalizeCollectorNumber(number: string): string {
  return NUMERIC_CARD_NUMBER.test(number) ? number.replace(/^0+(?=\d)/, '') : number;
}

export function pokemonPrintedNumber(value: string) {
  const number = value.toUpperCase();

  if (PRINTED_CARD_NUMBER.test(number)) {
    return { number };
  }

  const [, collectorNumber, suffix] = SET_SUFFIX_CARD_NUMBER.exec(number) ?? [];

  if (collectorNumber != null && suffix != null) {
    return { number, promo: { collectorNumber, expansionId: PROMO_EXPANSION_BY_SUFFIX.get(suffix) } };
  }

  return undefined;
}

export function pokemonSetAndNumber(terms: readonly string[]) {
  if (terms.length !== POKEMON_SET_AND_NUMBER_TERM_COUNT) {
    return undefined;
  }

  const [first, number] = terms;

  if (first == null || number == null) {
    return undefined;
  }

  const expansion = first.toLowerCase();
  const printed = pokemonPrintedNumber(number);

  const expansionKnown =
    POKEMON_EXPANSION_ID.test(expansion) || (printed?.promo != null && PROMO_EXPANSION_IDS.has(expansion));

  if (!expansionKnown || (printed == null && !NUMERIC_CARD_NUMBER.test(number))) {
    return undefined;
  }

  const expansionIds = /_[a-z]{2}$/.test(expansion) ? [expansion] : [expansion, expansion + '_ja'];

  return { expansionIds, number };
}
