import { ScrydexClient } from '@tcg/scrydex';
import { z } from 'zod';

const RequestLimitSchema = z.coerce.number().int().nonnegative();

const CredentialsSchema = z.object({
  SCRYDEX_API_KEY: z.string().nonempty(),
  SCRYDEX_TEAM_ID: z.string().nonempty(),
});

export function catalogProvider(limit: string | undefined) {
  const requestLimit = RequestLimitSchema.parse(limit);

  if (requestLimit === 0) {
    return { requestLimit, client: new ScrydexClient({}) };
  }

  const { SCRYDEX_API_KEY: apiKey, SCRYDEX_TEAM_ID: teamId } = CredentialsSchema.parse(process.env);

  return { requestLimit, client: new ScrydexClient({ apiKey, teamId }) };
}
