import { z } from 'zod';

export function repeatedFilter<Values extends z.ZodType>(singleValue: z.ZodType<string>, values: Values) {
  return z.preprocess(value => {
    const single = singleValue.safeParse(value);

    return single.success ? [single.data] : value;
  }, values);
}
