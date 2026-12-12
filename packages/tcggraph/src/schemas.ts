import { z } from 'zod';

import { TCGGRAPH_GAME_MAP } from './types.ts';

const CurrencyCodeSchema = z.string().regex(/^[A-Z]{3}$/);
const amount = z.number().nonnegative().nullish();
const image = z.url().nullish();

export const TCGGraphCardSchema = z.object({
  id: z.string().nonempty(),
  game: z.enum(Object.values(TCGGRAPH_GAME_MAP)),
  name: z.string().nonempty(),
  printedName: z.string().nullish(),
  language: z.string(),
  collectorNumber: z.string().nonempty(),
  rarity: z.string().nullish(),
  artist: z.string().nullish(),
  set: z.object({
    code: z.string().nonempty(),
    name: z.string().nonempty(),
    language: z.string(),
    releasedAt: z.string().nullish(),
  }),
  images: z.object({ large: image, normal: image, small: image }),
  imageFrom: z.string().optional(),
  pricesFrom: z.string().optional(),
  gameData: z.object({ variant: z.string().nullish() }).optional(),
  prices: z.array(
    z.object({ source: z.string(), finish: z.string(), currency: CurrencyCodeSchema, market: amount, low: amount }),
  ),
  gradedPrices: z.array(
    z.object({ grader: z.string(), grade: z.string(), currency: CurrencyCodeSchema, price: z.number().nonnegative() }),
  ),
});

export type TCGGraphCard = z.infer<typeof TCGGraphCardSchema>;

export const CardPageSchema = z.object({
  data: z.array(TCGGraphCardSchema),
  meta: z.object({
    page: z.number().int().positive(),
    totalCount: z.number().int().nonnegative(),
    hasMore: z.boolean(),
  }),
});
