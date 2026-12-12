import { TCGGraphClient } from '@tcg/tcggraph';

import type { PricingClient } from '../../card-pricing/client.ts';
import { createPricingClient as createScrydexClient } from '../../card-pricing/scrydex/factory.ts';
import { TCGGraphPricingClient } from '../../card-pricing/tcggraph/client.ts';
import { CARD_DATA_PROVIDER_MAP, type ApplicationConfig } from '../../config.ts';
import { PRICING_CLIENT_MODES } from '../../constants/common.ts';
import { CARD_CATALOG_PATH } from '../../persistence/sqlite/card-catalog.ts';

interface CardDataProvider {
  createClient(config: ApplicationConfig): PricingClient;
  catalogPath(config: ApplicationConfig): string | undefined;
}

const providers = {
  [CARD_DATA_PROVIDER_MAP.SCRYDEX]: {
    createClient: createScrydexClient,
    catalogPath: config => (config.SCRYDEX_CLIENT === PRICING_CLIENT_MODES.REAL ? CARD_CATALOG_PATH : undefined),
  },
  [CARD_DATA_PROVIDER_MAP.TCGGRAPH]: {
    createClient: config => new TCGGraphPricingClient(new TCGGraphClient({ apiKey: config.TCGGRAPH_API_KEY })),
    catalogPath: config => config.TCGGRAPH_CATALOG_PATH,
  },
} satisfies Record<ApplicationConfig['CARD_DATA_PROVIDER'], CardDataProvider>;

export function cardDataProvider(config: ApplicationConfig): CardDataProvider {
  return providers[config.CARD_DATA_PROVIDER];
}
