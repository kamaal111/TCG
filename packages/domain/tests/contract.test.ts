import { CARD_GAMES, CARD_CONDITIONS, MAX_COPIES_PER_CONDITION } from '../src/index.ts';

test('card identifiers and limits remain compatible with saved collections', () => {
  expect(CARD_GAMES).toEqual(['one_piece', 'pokemon']);
  expect(CARD_CONDITIONS).toEqual(['mint', 'near_mint', 'excellent', 'good', 'played', 'damaged']);
  expect(MAX_COPIES_PER_CONDITION).toBe(999);
});
