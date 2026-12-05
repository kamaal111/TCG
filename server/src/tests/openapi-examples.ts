import { z } from 'zod';

type JSONExample = z.infer<ReturnType<typeof z.json>>;

export const PopulatedExampleSchema: z.ZodType<JSONExample> = z.lazy(() => {
  return z.union([
    z.string().trim().nonempty(),
    z.number(),
    z.boolean(),
    z.null(),
    z.array(PopulatedExampleSchema).nonempty(),
    z.record(z.string(), PopulatedExampleSchema).refine(record => Object.keys(record).length > 0),
  ]);
});
