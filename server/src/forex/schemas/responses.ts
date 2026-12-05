import { z } from 'zod';

import { FOREX_BASE_CURRENCY } from '../constants.ts';

export const ForexSnapshotSchema = z
  .object({
    base: z.literal(FOREX_BASE_CURRENCY),
    date: z.iso.date(),
    rates: z
      .record(z.string(), z.number().positive())
      .refine(rates => rates.EUR === 1 && rates.USD != null && rates.JPY != null),
  })
  .meta({
    $id: 'ForexSnapshot',
    title: 'Forex Snapshot',
    description: 'Daily exchange rates for one euro.',
    example: { base: FOREX_BASE_CURRENCY, date: '2026-07-23', rates: { EUR: 1, USD: 1.16, JPY: 174.35 } },
  });

export type ForexSnapshot = z.infer<typeof ForexSnapshotSchema>;
