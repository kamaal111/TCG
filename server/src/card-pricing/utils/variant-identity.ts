import { CARD_GAME_MAP, type CardGame } from '../types.ts';
import { normalizeCardNumber } from './query.ts';

export const VARIANT_GROUP_FIELD = {
  [CARD_GAME_MAP.ONE_PIECE]: 'printedNumber',
  [CARD_GAME_MAP.POKEMON]: 'providerId',
} as const satisfies Record<CardGame, 'printedNumber' | 'providerId'>;

export function variantGroupKey(game: CardGame, basePricingId: string, cardNumber: string): string {
  const identity = VARIANT_GROUP_FIELD[game] === 'printedNumber' ? normalizeCardNumber(cardNumber) : basePricingId;

  return `${game}:${identity}`;
}
