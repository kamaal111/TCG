import crypto from 'node:crypto';

import { z } from 'zod';

import { repeatedFilter } from './repeated-filter.ts';

export const RarityLabelSchema = z.string().trim().nonempty().max(200);

export const RarityFilterSchema = repeatedFilter(z.string(), z.array(RarityLabelSchema).max(30).optional())
  .transform(values => rarityChoices(values ?? []))
  .meta({
    type: 'array',
    items: { type: 'string' },
    description: 'Exact Scrydex rarity labels. Repeat rarity to match any selected label.',
  });

export const RarityChoicesSchema = z.array(RarityLabelSchema).optional().meta({
  description: 'Rarity labels available in the full list scope, independent of the selected rarities.',
});

export function rarityChoices(values: Iterable<string | null | undefined>): string[] {
  const labels = new Set<string>();

  for (const value of values) {
    const label = RarityLabelSchema.safeParse(value).data;

    if (label != null) {
      labels.add(label);
    }
  }

  return [...labels].sort();
}

export function rarityCursorScope(rarities: readonly string[]): string | undefined {
  return rarities.length ? crypto.createHash('sha256').update(JSON.stringify(rarities)).digest('hex') : undefined;
}
