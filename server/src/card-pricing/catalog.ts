import { z } from 'zod';

import type { buildCatalogQuery, CatalogIdentifier } from './catalog-query.ts';
import type { CardLanguage } from './languages.ts';
import { CARD_GAME_MAP, type CardGame, type LivePricingSource, type PricingSearchOptions } from './types.ts';
import { RarityLabelSchema } from '../schemas/rarity-filter.ts';
import type { CatalogSetPrinting, SetExpansion, SetInventory } from '../sets/catalog.ts';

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

export const CatalogSearchIdentifierSchema = z.object({
  set_ids: z.array(z.string()),
  collector_number: z.string().nonempty(),
  printed_number: z.string().nonempty(),
});

export type CatalogSearchIdentifier = z.infer<typeof CatalogSearchIdentifierSchema>;

export interface CatalogSearch {
  game: CardGame;
  query: ReturnType<typeof buildCatalogQuery>;
  languages: readonly CardLanguage[];
  offset: number;
  rarities?: readonly string[];
  searchBy: PricingSearchOptions['searchBy'];
}

export interface CardCatalog {
  readonly version: string;
  readonly source?: LivePricingSource;
  resolvePrintingAlias?(game: CardGame, source: string, id: string): string | undefined;
  readonly supportsIllustratorSearch: boolean;
  availableRarities(game: CardGame, languages: readonly CardLanguage[]): readonly string[];
  savedPrintingIds?(game: CardGame, ids: readonly string[]): ReadonlyMap<string, readonly string[]>;
  setMemberships(
    game: CardGame,
    pricingIds: readonly string[],
  ): ReadonlyMap<string, Pick<SetExpansion, 'id' | 'name'>[]> | undefined;
  setInventory(game: CardGame): SetInventory<CatalogSetPrinting> | undefined;
  printingLanguages?(game: CardGame, pricingIds: readonly string[]): ReadonlyMap<string, string>;
  variantPrintings(game: CardGame, pricingIds: readonly string[]): Pick<CatalogPrinting, 'pricingId' | 'providerId'>[];
  searchIdentifiers(game: CardGame, pricingIds: readonly string[]): ReadonlyMap<string, CatalogSearchIdentifier[]>;
  printingCandidates(
    game: CardGame,
    cardNumber: string,
  ): Pick<CatalogPrinting, 'pricingId' | 'providerId' | 'names' | 'setName' | 'setIds'>[];
  matchingPricingIds(game: CardGame, identifiers: readonly CatalogIdentifier[]): string[];
  search(search: CatalogSearch): {
    printings: (Pick<CatalogPrinting, 'pricingId' | 'providerId'> & { setName: string | null })[];
    nextOffset: number | undefined;
  };
}
