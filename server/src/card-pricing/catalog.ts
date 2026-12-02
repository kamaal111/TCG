import { z } from 'zod';

import type { buildCatalogQuery } from './catalog-query.ts';
import type { CardLanguage } from './languages.ts';
import { CARD_GAME_MAP, type CardGame } from './types.ts';
import { RarityLabelSchema } from '../schemas/rarity-filter.ts';
import type { SetExpansion, SetInventory } from '../sets/catalog.ts';

export const CatalogPrintingSchema = z.object({
  game: z.enum(CARD_GAME_MAP),
  pricingId: z.string().nonempty(),
  providerId: z.string().nonempty(),
  language: z.string().nonempty(),
  names: z.array(z.string()),
  nameTokens: z.array(z.string()),
  setTokens: z.array(z.string()),
  setIds: z.array(z.string()),
  setKey: z.string(),
  setName: z.string().nullish(),
  primarySet: z.boolean(),
  collectorNumber: z.string().nonempty(),
  printedNumber: z.string().nonempty(),
  rarity: RarityLabelSchema.nullish(),
  illustratorTokens: z.array(z.string()).optional(),
});

export type CatalogPrinting = z.infer<typeof CatalogPrintingSchema>;

export interface CatalogSearch {
  game: CardGame;
  query: ReturnType<typeof buildCatalogQuery>;
  languages: readonly CardLanguage[];
  offset: number;
  rarities?: readonly string[];
  includeIllustrators?: boolean;
}

export interface CardCatalog {
  readonly version: string;
  readonly supportsIllustratorSearch: boolean;
  availableRarities(game: CardGame, languages: readonly CardLanguage[]): readonly string[];
  setMemberships(
    game: CardGame,
    pricingIds: readonly string[],
  ): ReadonlyMap<string, Pick<SetExpansion, 'id' | 'name'>[]> | undefined;
  setInventory(game: CardGame): SetInventory | undefined;
  variantPrintings(game: CardGame, pricingIds: readonly string[]): Pick<CatalogPrinting, 'pricingId' | 'providerId'>[];
  search(search: CatalogSearch): {
    printings: (Pick<CatalogPrinting, 'pricingId' | 'providerId'> & { setName: string | null })[];
    nextOffset: number | undefined;
  };
}
