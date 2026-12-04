import type { ScrydexClientOptions } from '@tcg/scrydex';

import { RealScrydexClient } from '../scrydex/real-client.ts';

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
