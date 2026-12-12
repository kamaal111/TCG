import assert from 'node:assert/strict';

import { TCGGraphClient, TCGGRAPH_ERROR_REASONS, TCGGRAPH_GAME_MAP } from '../src/index.ts';

const game = TCGGRAPH_GAME_MAP.ONE_PIECE;
const id = 'op_op05_119_p1';

const printing = {
  id,
  game,
  name: 'Monkey.D.Luffy',
  language: 'en',
  collectorNumber: 'OP05-119_p1',
  set: { code: 'OP05', name: 'Awakening of the New Era', language: 'en' },
  images: {},
  prices: [],
  gradedPrices: [],
};

it('requests the exact live printing with bearer authentication', async () => {
  const transport = vi.fn<typeof fetch>().mockResolvedValue(Response.json({ data: printing }));
  const client = new TCGGraphClient({ apiKey: 'fixture-key', transport });
  const result = await client.getCardById(game, id);

  assert(result.isOk());
  expect(result.value).toMatchObject({ id, game });
  expect(transport).toHaveBeenCalledWith(
    `https://api.tcggraph.com/v1/cards/${id}`,
    expect.objectContaining({ headers: { Authorization: 'Bearer fixture-key' }, redirect: 'error' }),
  );
});

it('requests a catalog page with the given game and language', async () => {
  const page = { data: [printing], meta: { page: 2, totalCount: 101, hasMore: false } };
  const transport = vi.fn<typeof fetch>().mockResolvedValue(Response.json(page));
  const result = await new TCGGraphClient({ apiKey: 'fixture-key', transport }).listCards(game, 'en', 2);

  assert(result.isOk());
  expect(result.value?.meta).toEqual(page.meta);
  expect(transport).toHaveBeenCalledWith(
    'https://api.tcggraph.com/v1/cards?game=one-piece&language=en&page=2&limit=100',
    expect.anything(),
  );
});

it('rejects a response for a different printing', async () => {
  const transport = vi.fn<typeof fetch>().mockResolvedValue(Response.json({ data: printing }));
  const result = await new TCGGraphClient({ apiKey: 'fixture-key', transport }).getCardById(game, 'op_op05_119');

  assert(result.isErr());
  expect(result.error.reason).toBe(TCGGRAPH_ERROR_REASONS.INVALID_RESPONSE);
});

it('marks a rate limit as retryable', async () => {
  const transport = vi.fn<typeof fetch>().mockResolvedValue(new Response(null, { status: 429 }));
  const result = await new TCGGraphClient({ apiKey: 'fixture-key', transport }).getCardById(game, id);

  assert(result.isErr());
  expect(result.error).toMatchObject({
    reason: TCGGRAPH_ERROR_REASONS.HTTP_ERROR,
    statusCode: 429,
    isRetryable: true,
  });
});
