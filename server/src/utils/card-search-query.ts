import { CARD_GAME_MAP, type CardGame } from '../card-pricing/types.ts';

const CARD_NUMBER_PAIR = /(?<!\S)(\d+)([\s\p{P}]+)(\d+)$/u;

interface CardNumberAlias {
  readonly prefix: string;
  readonly number: string;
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

  if (pair == null || pair.first.length > 2 || pair.second.length > 3) {
    return undefined;
  }

  const { prefix, first, second } = pair;

  return { prefix, number: `OP${first.padStart(2, '0')}-${second.padStart(3, '0')}` };
}

function parsePokemonCardNumber(query: string): CardNumberAlias | undefined {
  const pair = findCardNumberPair(query);

  if (pair == null || pair.separator === '/') {
    return undefined;
  }

  return { prefix: pair.prefix, number: `${pair.first}/${pair.second}` };
}

const CARD_NUMBER_PARSERS = {
  [CARD_GAME_MAP.ONE_PIECE]: parseOnePieceCardNumber,
  [CARD_GAME_MAP.POKEMON]: parsePokemonCardNumber,
} satisfies Record<CardGame, (query: string) => CardNumberAlias | undefined>;

export function parseCardNumberAlias(game: CardGame, query: string): CardNumberAlias | undefined {
  return CARD_NUMBER_PARSERS[game](query);
}

export function normalizeCardSearchQuery(game: CardGame, query: string): string {
  const alias = parseCardNumberAlias(game, query);

  return alias == null ? query : `${alias.prefix} ${alias.number}`.trimStart();
}
