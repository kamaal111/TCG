import { SCRYDEX_VARIANT_SEPARATOR } from '../constants.ts';
import { CARD_GAME_MAP, type CardGame } from '../types.ts';
import { normalizeCardNumber } from './query.ts';

export const VARIANT_GROUP_FIELD = {
  [CARD_GAME_MAP.ONE_PIECE]: 'printedNumber',
  [CARD_GAME_MAP.POKEMON]: 'providerId',
} as const satisfies Record<CardGame, 'printedNumber' | 'providerId'>;

export function scrydexPricingId(providerId: string, variantKey: string | undefined): string {
  return variantKey == null ? providerId : `${providerId}${SCRYDEX_VARIANT_SEPARATOR}${variantKey}`;
}

export function splitScrydexPricingId(id: string): { providerId: string; variantName?: string } {
  const separator = id.indexOf(SCRYDEX_VARIANT_SEPARATOR);

  return separator < 0
    ? { providerId: id }
    : { providerId: id.slice(0, separator), variantName: id.slice(separator + SCRYDEX_VARIANT_SEPARATOR.length) };
}

export function variantGroupKey(game: CardGame, pricingId: string, cardNumber: string): string {
  const identity =
    VARIANT_GROUP_FIELD[game] === 'printedNumber'
      ? normalizeCardNumber(cardNumber)
      : splitScrydexPricingId(pricingId).providerId;

  return `${game}:${identity}`;
}
