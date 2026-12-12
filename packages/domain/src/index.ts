export const CARD_GAME_MAP = {
  ONE_PIECE: 'one_piece',
  POKEMON: 'pokemon',
} as const;

export const CARD_GAMES = [CARD_GAME_MAP.ONE_PIECE, CARD_GAME_MAP.POKEMON] as const;

export const CARD_CONDITION_MAP = {
  MINT: 'mint',
  NEAR_MINT: 'near_mint',
  EXCELLENT: 'excellent',
  GOOD: 'good',
  PLAYED: 'played',
  DAMAGED: 'damaged',
} as const;

export const CARD_CONDITIONS = [
  CARD_CONDITION_MAP.MINT,
  CARD_CONDITION_MAP.NEAR_MINT,
  CARD_CONDITION_MAP.EXCELLENT,
  CARD_CONDITION_MAP.GOOD,
  CARD_CONDITION_MAP.PLAYED,
  CARD_CONDITION_MAP.DAMAGED,
] as const;

export const MAX_COPIES_PER_CONDITION = 999;

export type CardCondition = (typeof CARD_CONDITIONS)[number];

export type CardGame = (typeof CARD_GAMES)[number];
