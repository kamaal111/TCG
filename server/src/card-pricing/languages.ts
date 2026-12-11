import { z } from 'zod';

import source from './card-languages.json' with { type: 'json' };
import { CARD_GAME_MAP, type CardGame } from './types.ts';

const LanguageCodeSchema = z.string().regex(/^[a-z]{2,8}(?:-[a-z0-9]{1,8})*$/);

const supported = z
  .record(
    z.enum(CARD_GAME_MAP),
    z
      .array(LanguageCodeSchema)
      .nonempty()
      .refine(codes => new Set(codes).size === codes.length),
  )
  .parse(source);

const allCodes = [...new Set(Object.values(supported).flat())].sort();

export const CardLanguageSchema = LanguageCodeSchema.refine(code => allCodes.includes(code));

export type CardLanguage = z.infer<typeof CardLanguageSchema>;

export function supportedCardLanguages(game: CardGame | undefined): readonly CardLanguage[] {
  return game == null ? allCodes : supported[game];
}

export const CardLanguagesQuerySchema = z.string().max(512).optional();

export function parseCardLanguages(value: string | undefined): CardLanguage[] {
  if (value == null || value.trim() === '') {
    return [];
  }

  return [
    ...new Set(z.array(CardLanguageSchema).parse(value.split(',').map(code => code.trim().toLowerCase()))),
  ].sort();
}

export function normalizeCardLanguages(game: CardGame | undefined, languages: readonly CardLanguage[]): CardLanguage[] {
  const selected = [...new Set(languages)].sort();
  const available = supportedCardLanguages(game);

  return !(selected.length === available.length && available.every(code => selected.includes(code))) ? selected : [];
}

export function cardLanguageFilter(game: CardGame | undefined, value: string | undefined) {
  const parsed = z.string().max(512).optional().safeParse(value);

  if (!parsed.success) {
    return undefined;
  }

  const codes = value?.trim() ? value.split(',').map(code => code.trim().toLowerCase()) : [];

  return codes.every(code => supportedCardLanguages(game).includes(code))
    ? normalizeCardLanguages(game, codes)
    : undefined;
}

export function validateCardLanguageFilter(
  { game, languages }: { game?: CardGame; languages?: string },
  ctx: z.RefinementCtx,
) {
  if (cardLanguageFilter(game, languages) == null) {
    ctx.addIssue({ code: 'custom', path: ['languages'], message: 'Unsupported language for the selected game' });
  }
}
