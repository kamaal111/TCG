import { cardSearchRules } from './rules.ts';
import { CARD_GAME_MAP, type CardGame } from '../card-pricing/types.ts';
import {
  normalizeCollectorNumber,
  ONE_PIECE_PRINTED_NUMBER,
  POKEMON_COLLECTOR_NUMBER,
  pokemonPrintedNumber,
} from '../card-pricing/utils/identifiers.ts';

const CARD_NUMBER_PAIR = new RegExp(`(?<!\\S)${cardSearchRules.numberPair}$`, 'u');
export const CARD_NUMBER_MARKER = cardSearchRules.marker;
const MARKED_QUERY = new RegExp(`^(?:(.*\\S)\\s+)?${CARD_NUMBER_MARKER}(.+)$`, 's');
const LEADING_MARKER = new RegExp(`^${CARD_NUMBER_MARKER}`);

export interface CardNumberAlias {
  readonly prefix: string;
  readonly number: string;
  readonly kind: 'collector' | 'printed' | 'shorthand';
}

function findCardNumberPair(query: string) {
  const search = query.trim();
  const match = CARD_NUMBER_PAIR.exec(search);
  const [, first, separator, second] = match ?? [];

  if (match == null || first == null || separator == null || second == null) {
    return undefined;
  }

  return { prefix: search.slice(0, match.index).trimEnd(), first, separator, second };
}

function parseOnePieceCardNumber(query: string): CardNumberAlias | undefined {
  const pair = findCardNumberPair(query);
  const { prefix: code, setWidth, cardWidth, separator } = cardSearchRules.onePiece.pair;

  if (pair == null || pair.first.length > setWidth || pair.second.length > cardWidth) {
    return undefined;
  }

  const { prefix, first, second } = pair;

  const number = `${code}${first.padStart(setWidth, '0')}${separator}${second.padStart(cardWidth, '0')}`;

  return { prefix, number, kind: 'shorthand' };
}

function parsePokemonCardNumber(query: string): CardNumberAlias | undefined {
  const pair = findCardNumberPair(query);
  const { separator } = cardSearchRules.pokemon.pair;

  if (pair == null || pair.separator === separator) {
    return undefined;
  }

  return { prefix: pair.prefix, number: `${pair.first}${separator}${pair.second}`, kind: 'shorthand' };
}

const CARD_NUMBER_PARSERS = {
  [CARD_GAME_MAP.ONE_PIECE]: parseOnePieceCardNumber,
  [CARD_GAME_MAP.POKEMON]: parsePokemonCardNumber,
} satisfies Record<CardGame, (query: string) => CardNumberAlias | undefined>;

function parseMarkedCardNumber(game: CardGame, query: string): CardNumberAlias | undefined {
  const [, qualifier, identifier] = MARKED_QUERY.exec(query.trim()) ?? [];

  if (identifier == null) {
    return undefined;
  }

  const prefix = qualifier ?? '';
  const number = identifier.trim().normalize('NFKC').toUpperCase();
  const onePiece = game === CARD_GAME_MAP.ONE_PIECE;
  const { markedRules } = onePiece ? cardSearchRules.onePiece : cardSearchRules.pokemon;

  for (const rule of markedRules) {
    if (rule === 'pair') {
      const shorthand = CARD_NUMBER_PARSERS[game](number);

      if (shorthand?.prefix === '') {
        return { prefix, number: shorthand.number, kind: 'printed' };
      }
    } else if (rule === 'printed') {
      const printed = onePiece ? ONE_PIECE_PRINTED_NUMBER.test(number) : pokemonPrintedNumber(number) != null;

      if (printed) {
        return { prefix, number, kind: 'printed' };
      }
    } else if (POKEMON_COLLECTOR_NUMBER.test(number)) {
      return { prefix, number: normalizeCollectorNumber(number), kind: 'collector' };
    }
  }

  return undefined;
}

export function parseCardNumberAlias(game: CardGame, query: string): CardNumberAlias | undefined {
  return parseMarkedCardNumber(game, query) ?? CARD_NUMBER_PARSERS[game](query);
}

function normalizePrintedCardNumber(number: string): string {
  return number.trim().replace(LEADING_MARKER, '').normalize('NFKC').toUpperCase();
}

export function matchesCardNumber(alias: CardNumberAlias, printedNumber: string): boolean {
  const printed = normalizePrintedCardNumber(printedNumber);
  const number = alias.kind === 'collector' ? normalizeCollectorNumber(printed.split('/')[0] ?? printed) : printed;

  return number === alias.number;
}

export function parseCardSearchQuery(game: CardGame, query: string) {
  const alias = parseCardNumberAlias(game, query);
  const cardQuery = alias != null ? `${alias.prefix} ${alias.number}`.trimStart() : query;

  return { alias, cardQuery };
}
