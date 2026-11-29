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

  const version = {
    [PRICING_SEARCH_MODE_MAP.CARD]: cardVersion,
    [PRICING_SEARCH_MODE_MAP.ILLUSTRATOR]: 'illustrator-v1',
    [PRICING_SEARCH_MODE_MAP.ALL]: 'all-v1',
  }[options.searchBy];

  const selected = normalizeCardLanguages(game, options.languages);
  const normalized = normalizeName(query).toLowerCase().replaceAll('%', '%25').replaceAll('|', '%7C');

  const scope = rarityCursorScope(options.rarities ?? []);
  const languageScope = selected.length ? `languages-v1|${selected.join(',')}|` : '';
  const rarityScope = scope != null ? `rarity-v1|${scope}|` : '';

  return `${game}|${version}|${languageScope}${rarityScope}${normalized}`;
}

export function todayUTC(): string {
  return toISO8601String(new Date()).slice(0, 10);
}
