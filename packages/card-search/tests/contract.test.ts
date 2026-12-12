import { parseCardNumberAlias, matchesCardNumber } from '../src/index.ts';

test('One Piece identifiers match within the correct expansion', () => {
  const alias = parseCardNumberAlias('one_piece', '#1 1');
  assert(alias);
  expect(matchesCardNumber(alias, 'OP01-001')).toBe(true);
  expect(matchesCardNumber(alias, 'OP02-001')).toBe(false);
});
