import { z } from 'zod';

import source from './card-search-rules.json' with { type: 'json' };

const pattern = z
  .string()
  .nonempty()
  .refine(value => {
    try {
      new RegExp(value, 'u');

      return true;
    } catch {
      return false;
    }
  }, 'Expected a valid Unicode regular expression');

const width = z.number().int().min(1).max(10);

const schema = z.strictObject({
  version: z.literal(1),
  marker: pattern,
  numberPair: pattern,
  pokemon: z.strictObject({
    markedRules: z.array(z.enum(['pair', 'printed', 'collector'])).nonempty(),
    collector: pattern,
    printed: pattern,
    promo: pattern,
    setCode: pattern,
    pair: z.strictObject({ separator: z.string().length(1) }),
    promoExpansions: z.record(z.string().regex(/^[A-Z][A-Z0-9-]*$/), z.string().regex(/^[a-z0-9]+_[a-z]{2}$/)),
  }),
  onePiece: z.strictObject({
    markedRules: z.array(z.enum(['pair', 'printed'])).nonempty(),
    provider: pattern,
    printed: pattern,
    pair: z.strictObject({
      prefix: z.string().regex(/^[A-Z]+$/),
      setWidth: width,
      cardWidth: width,
      separator: z.string().length(1),
    }),
  }),
});

export const cardSearchRules = schema.parse(source);
