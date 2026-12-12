import fs from 'node:fs';

import { matchesCardNumber, parseCardNumberAlias } from '@tcg/card-search';
import { z } from 'zod';

import { CARD_GAME_MAP } from '../card-pricing/types.ts';

const fixture = new URL(
  '../../../app/Modules/TCGClient/Tests/TCGClientTests/Fixtures/CardSearchCases.json',
  import.meta.url,
);

const cases = z
  .array(
    z.object({
      game: z.enum(CARD_GAME_MAP),
      query: z.string(),
      qualifier: z.string(),
      number: z.string(),
      stored: z.string(),
    }),
  )
  .parse(JSON.parse(fs.readFileSync(fixture, 'utf8')));

it.each(cases)('uses the shared interpretation of $game query $query', ({ game, query, qualifier, number, stored }) => {
  const alias = parseCardNumberAlias(game, query);

  expect(alias).toMatchObject({ prefix: qualifier, number });
  expect(alias != null && matchesCardNumber(alias, stored)).toBe(true);
});
