import type { ScrydexClientOptions, ScrydexRawCard } from '@tcg/scrydex';

import { RealScrydexClient } from '../scrydex/real-client.ts';

export const XERNEAS = {
  id: 'swsh8a_ja-12',
  name: 'ゼルネアス',
  number: '12',
  printed_number: '012/028',
  language_code: 'JA',
  expansion: { id: 'swsh8a_ja', code: 'S8A', name: '25th Anniversary Collection' },
  images: [{ type: 'front', large: 'https://images.example.com/xerneas.png' }],
  variants: [
    { name: 'holofoil', prices: [{ condition: 'NM', type: 'raw', currency: 'USD', low: 2, market: 3 }] },
    { name: 'reverseHolofoil', prices: [{ condition: 'NM', type: 'raw', currency: 'USD', low: 8, market: 9 }] },
  ],
} as const satisfies ScrydexRawCard;

export function createTestScrydexClient(
  fetchImplementation: typeof fetch,
  overrides: Omit<ScrydexClientOptions, 'fetch'>,
) {
  const defaults = {
    apiKey: 'test-api-key',
    teamId: 'test-team-id',
    baseURL: 'https://api.scrydex.test',
  };

  return new RealScrydexClient({ ...defaults, ...overrides, fetch: fetchImplementation });
}
