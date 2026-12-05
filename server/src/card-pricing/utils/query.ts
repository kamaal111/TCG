import { parseCardSearchQuery } from '../../card-search/query.ts';
import { rarityCursorScope } from '../../schemas/rarity-filter.ts';
import { toISO8601String } from '../../utils/strings.ts';
import { normalizeCardLanguages } from '../languages.ts';
import { CARD_GAME_MAP, PRICING_SEARCH_MODE_MAP, type CardGame, type PricingSearchOptions } from '../types.ts';

export function normalizeCardNumber(raw: string): string {
  return raw.trim().replace(/\s+/g, ' ').toUpperCase();
}

export function normalizeName(raw: string): string {
  return raw.trim().replace(/\s+/g, ' ');
}

export function buildSearchQuery(name: string, cardNumber: string): string {
  return normalizeName(`${normalizeName(name)} ${normalizeCardNumber(cardNumber)}`);
}

export function queryKey(game: CardGame, query: string, options: PricingSearchOptions): string {
  const cardVersion = game === CARD_GAME_MAP.POKEMON ? 'v6' : 'v5';
  const { alias, cardQuery } = parseCardSearchQuery(game, query);

  const includesIllustrator =
    options.searchBy === PRICING_SEARCH_MODE_MAP.ILLUSTRATOR ||
    (options.searchBy === PRICING_SEARCH_MODE_MAP.ALL && game === CARD_GAME_MAP.POKEMON);

  const version = {
    [PRICING_SEARCH_MODE_MAP.CARD]: cardVersion,
    [PRICING_SEARCH_MODE_MAP.ILLUSTRATOR]: 'illustrator-v1',
    [PRICING_SEARCH_MODE_MAP.ALL]: includesIllustrator && cardQuery !== query ? 'all-v2' : 'all-v1',
  }[options.searchBy];

  const selected = normalizeCardLanguages(game, options.languages);

  const normalized = normalizeName(includesIllustrator ? query : cardQuery)
    .toLowerCase()
    .replaceAll('%', '%25')
    .replaceAll('|', '%7C');

  const scope = rarityCursorScope(options.rarities ?? []);
  const languageScope = selected.length ? `languages-v1|${selected.join(',')}|` : '';
  const rarityScope = scope != null ? `rarity-v1|${scope}|` : '';

  const identifierScope =
    alias != null && alias.kind !== 'shorthand' && options.searchBy !== PRICING_SEARCH_MODE_MAP.ILLUSTRATOR
      ? 'marked-number-v1|'
      : '';

  return `${game}|${version}|${languageScope}${rarityScope}${identifierScope}${normalized}`;
}

export function searchScopeKey(game: CardGame | undefined, query: string, options: PricingSearchOptions): string {
  return game == null
    ? JSON.stringify([
        queryKey(CARD_GAME_MAP.POKEMON, query, options),
        queryKey(CARD_GAME_MAP.ONE_PIECE, query, options),
      ])
    : queryKey(game, query, options);
}

export function todayUTC(): string {
  return toISO8601String(new Date()).slice(0, 10);
}
