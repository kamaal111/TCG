import { z } from 'zod';

import { CATALOG_PRINTING_EXAMPLE } from '../../card-pricing/schemas/examples.ts';
import { PricedCardSchema, PrintingKeySchema } from '../../card-pricing/schemas/responses.ts';
import { IllustratorNameSchema } from '../../card-pricing/utils/illustrator.ts';
import { paginatedResponseSchema } from '../../schemas/pagination.ts';
import { RarityChoicesSchema } from '../../schemas/rarity-filter.ts';

const ProgressCountSchema = z.int().nonnegative().meta({ maximum: undefined });
const ProgressSchema = z.object({ collected: ProgressCountSchema, total: ProgressCountSchema });

const SetSummarySchema = ProgressSchema.extend({
  id: z.string(),
  name: z.string(),
  code: z.string().optional(),
  language: z.string().optional(),
  release_date: z.string().optional(),
  logo: z.url().optional(),
  symbol: z.url().optional(),
}).meta({
  $id: 'SetSummary',
  description: 'Catalog set and the account’s checklist progress.',
  example: { id: 'swsh12pt5', name: CATALOG_PRINTING_EXAMPLE.set_name, code: 'CRZ', collected: 37, total: 230 },
});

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
  .meta({
    $id: 'SetChecklistCard',
    description: 'A catalog checklist slot with its printing and ownership state.',
    example: {
      number: CATALOG_PRINTING_EXAMPLE.card_number,
      printed_number: CATALOG_PRINTING_EXAMPLE.card_number,
      name: CATALOG_PRINTING_EXAMPLE.name,
      owned: true,
      printing_key: CATALOG_PRINTING_EXAMPLE.printing_key,
    },
  });

export const SetListResponseSchema = paginatedResponseSchema(SetSummarySchema);

export const ChecklistResponseSchema = paginatedResponseSchema(ChecklistCardSchema).extend({
  set: SetSummarySchema,
  available_rarities: RarityChoicesSchema,
  available_illustrators: z.array(IllustratorNameSchema).optional().meta({
    description: 'Pokémon illustrator names in the full set, returned on the first page.',
  }),
});

export const SetCardDetailResponseSchema = z.object({ printings: z.array(PricedCardSchema) });
