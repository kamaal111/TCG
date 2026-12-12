import { normalizeCollectorNumber } from '@tcg/card-search/identifiers';
import { z } from 'zod';

import { isAllowedCardImageOrigin } from '../card-images/domain/origin-url.ts';
import { CARD_GAME_MAP, type PricingSource, type CardGame } from '../card-pricing/types.ts';
import { IllustratorNameSchema } from '../card-pricing/utils/illustrator.ts';
import { normalizeCardNumber } from '../card-pricing/utils/query.ts';
import { RarityLabelSchema } from '../schemas/rarity-filter.ts';

const ImageURLSchema = z.url().refine(isAllowedCardImageOrigin);

const GameSchema = z.enum(CARD_GAME_MAP);

export const SetProviderIdSchema = z.string().trim().nonempty().toLowerCase();

export const SetExpansionSchema = z.object({
  game: GameSchema,
  id: z.string().nonempty(),
  name: z.string().nonempty(),
  aliases: z.array(z.string()),
  code: z.string().nullish(),
  language: z.string().nullish(),
  releaseDate: z.string().nullish(),
  logo: ImageURLSchema.nullish(),
  symbol: ImageURLSchema.nullish(),
  providerRecord: z.record(z.string(), z.unknown()).optional(),
});

export const SetPrintingSchema = z.object({
  game: GameSchema,
  setId: z.string().nonempty(),
  pricingId: z.string().nonempty(),
  variantName: z.string().nonempty().nullish(),
  number: z.string().nonempty(),
  name: z.string().nonempty(),
  printedNumber: z.string().nonempty(),
  rarity: RarityLabelSchema.nullish(),
  illustrator: IllustratorNameSchema.nullish(),
  image: ImageURLSchema.nullish(),
});

export type SetExpansion = z.infer<typeof SetExpansionSchema>;

export type SetPrinting = z.infer<typeof SetPrintingSchema>;

export interface CatalogSetPrinting extends SetPrinting {
  readonly pricingSource: PricingSource;
  readonly variantGroupId: string;
  readonly slotAlias?: string;
}

type SetOrderFields = Pick<SetExpansion, 'id' | 'name' | 'releaseDate'>;

export function compareSets(a: SetOrderFields, b: SetOrderFields) {
  return (
    (b.releaseDate ?? '').localeCompare(a.releaseDate ?? '') || a.name.localeCompare(b.name) || a.id.localeCompare(b.id)
  );
}

export interface SetInventory<Printing extends SetPrinting = SetPrinting> {
  expansions: readonly SetExpansion[];
  printings: readonly Printing[];
}

export function setCollectorNumber(game: CardGame, value: string) {
  const printed = normalizeCardNumber(value);

  return game === CARD_GAME_MAP.ONE_PIECE ? printed : normalizeCollectorNumber(printed.split('/')[0] ?? printed);
}
