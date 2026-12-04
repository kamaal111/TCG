import { z } from 'zod';

import { PricedCardSchema, PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { IllustratorNameSchema } from '../../card-pricing/utils/illustrator.ts';
import { paginatedResponseSchema } from '../../schemas/pagination.ts';
import { RarityChoicesSchema } from '../../schemas/rarity-filter.ts';

const ProgressSchema = z.object({ collected: z.int().nonnegative(), total: z.int().nonnegative() });

const SetSummarySchema = ProgressSchema.extend({
  id: z.string(),
  name: z.string(),
  code: z.string().optional(),
  language: z.string().optional(),
  release_date: z.string().optional(),
  logo: z.url().optional(),
  symbol: z.url().optional(),
}).meta({ $id: 'SetSummary' });

const ChecklistCardSchema = z
  .object({
    number: z.string(),
    printed_number: z.string(),
    name: z.string(),
    image_url: z.url().optional(),
    owned: z.boolean(),
    printing_key: PrintingKeySchema.optional(),
    variant_name: z.string().optional(),
    variant_index: z
      .int()
      .positive()
      .meta({
        description: 'One-based position among printings sharing the collector number.',
        maximum: undefined,
      })
      .optional(),
  })
  .meta({ $id: 'SetChecklistCard' });

export const SetListResponseSchema = paginatedResponseSchema(SetSummarySchema);

export const ChecklistResponseSchema = paginatedResponseSchema(ChecklistCardSchema).extend({
  set: SetSummarySchema,
  available_rarities: RarityChoicesSchema,
  available_illustrators: z.array(IllustratorNameSchema).optional().meta({
    description: 'Pokémon illustrator names in the full set, returned on the first page.',
  }),
});

export const SetCardDetailResponseSchema = z.object({ printings: z.array(PricedCardSchema) });
