import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame } from '../types.ts';
import { splitScrydexPricingId } from './printing-id.ts';

export const SCRYDEX_LEGACY_CATALOG = {
  source: PRICING_SOURCES.SCRYDEX_REAL,
  providerCardId(pricingId: string): string {
    return splitScrydexPricingId(pricingId).providerId;
  },
  setPrintingVariant(game: CardGame, pricingId: string) {
    const { providerId, variantName } = splitScrydexPricingId(pricingId);

    return {
      variantGroupId: providerId,
      variantName,
      slotAlias: game === CARD_GAME_MAP.POKEMON && variantName != null ? providerId : undefined,
    };
  },
};
