import { z } from 'zod';

import { cursorPage, encodeCursor, decodeCursor } from '../src/index.ts';

test('pagination emits a continuation only when more rows exist', () => {
  const encode = (id: number) => encodeCursor({ id });
  expect(cursorPage([1, 2], 2, encode)).toEqual({ page: [1, 2], nextCursor: null });
  expect(cursorPage([1, 2, 3], 2, encode)).toEqual({ page: [1, 2], nextCursor: encode(2) });
  const schema = z.strictObject({ id: z.number() });
  expect(decodeCursor(encode(2), schema)).toEqual({ id: 2 });
  expect(decodeCursor('bad', schema)).toBeUndefined();
  expect(decodeCursor(encodeCursor({ id: '2' }), schema)).toBeUndefined();
});
