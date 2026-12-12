import fs from 'node:fs/promises';

import { InternalServerError } from '@tcg/http/exceptions';
import { TCGGraphClient } from '@tcg/tcggraph';
import { z } from 'zod';

import { writeCatalog } from './card-catalog-file.ts';
import { catalogTerms } from '../src/card-pricing/catalog-query.ts';
import type { CatalogPrinting } from '../src/card-pricing/catalog.ts';
import { supportedCardLanguages } from '../src/card-pricing/languages.ts';
import { TCGGRAPH_GAMES, tcgGraphImage, tcgGraphNumber } from '../src/card-pricing/tcggraph/client.ts';
import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame } from '../src/card-pricing/types.ts';
import { setCollectorNumber, type SetExpansion, type SetPrinting } from '../src/sets/catalog.ts';

const AliasSchema = z.array(
  z.object({
    game: z.enum(CARD_GAME_MAP),
    scrydexId: z.string().nonempty(),
    tcgGraphId: z.string().nonempty(),
  }),
);

async function* listCards(client: TCGGraphClient, game: CardGame, language: string) {
  const seen = new Set<string>();

  for (let page = 1; ; page += 1) {
    const result = await client.listCards(TCGGRAPH_GAMES[game], language, page);
    const response = result.isOk() ? result.value : null;

    if (response == null || response.meta.page !== page || response.data.length === 0) {
      throw new InternalServerError(undefined, {
        diagnosticMessage: `Could not import TCGGraph ${game}/${language} page ${page}`,
      });
    }

    for (const card of response.data) {
      if (card.game !== TCGGRAPH_GAMES[game] || card.language !== language || seen.has(card.id)) {
        throw new InternalServerError(undefined, {
          diagnosticMessage: 'Invalid or duplicate printing in TCGGraph catalog page',
        });
      }

      seen.add(card.id);
      yield card;
    }

    if (!response.meta.hasMore) {
      if (seen.size !== response.meta.totalCount) {
        throw new InternalServerError(undefined, { diagnosticMessage: 'Incomplete TCGGraph catalog import' });
      }

      return;
    }
  }
}

const [target, aliasFile] = process.argv.slice(2);
const apiKey = process.env.TCGGRAPH_API_KEY;

if (!target || !apiKey) {
  throw new InternalServerError(undefined, {
    diagnosticMessage: 'Usage with TCGGRAPH_API_KEY: build-tcggraph-catalog.ts OUTPUT [VERIFIED_ALIASES_JSON]',
  });
}

const aliases =
  aliasFile != null && aliasFile !== '' ? AliasSchema.parse(JSON.parse(await fs.readFile(aliasFile, 'utf8'))) : [];

const client = new TCGGraphClient({ apiKey });
const catalog: CatalogPrinting[] = [];
const printings: SetPrinting[] = [];
const expansions = new Map<string, SetExpansion>();

for (const game of Object.values(CARD_GAME_MAP)) {
  for (const language of supportedCardLanguages(game)) {
    for await (const card of listCards(client, game, language)) {
      const { id, set } = card;
      const setId = `${set.code.toLowerCase()}_${language}`;
      const name = card.printedName || card.name;
      const printedNumber = tcgGraphNumber(card);
      const number = setCollectorNumber(game, printedNumber);
      const rarity = card.rarity || undefined;
      const illustrator = card.artist || undefined;

      expansions.set(`${game}/${setId}`, {
        game,
        id: setId,
        name: set.name,
        aliases: [set.code],
        code: set.code,
        language,
        releaseDate: set.releasedAt,
      });

      printings.push({
        game,
        setId,
        pricingId: id,
        number,
        name,
        printedNumber,
        rarity,
        illustrator,
        image: tcgGraphImage(card),
        variantName: card.gameData?.variant,
      });
      catalog.push({
        game,
        pricingId: id,
        providerId: id,
        language,
        setKey: setId,
        setName: set.name,
        names: [name, card.name].map(value => catalogTerms(value).join(' ')),
        nameTokens: [...new Set([name, card.name].flatMap(catalogTerms))],
        setTokens: catalogTerms(`${set.name} ${set.code}`),
        setIds: [setId, set.code.toLowerCase()],
        primarySet: true,
        collectorNumber: number,
        printedNumber,
        rarity,
        illustratorTokens: illustrator != null ? catalogTerms(illustrator) : undefined,
      });
    }
  }
}

await writeCatalog(target, catalog, undefined, { expansions: [...expansions.values()], printings }, undefined, {
  source: PRICING_SOURCES.TCGGRAPH,
  aliases: aliases.map(({ game, scrydexId, tcgGraphId }) => ({
    game,
    source: PRICING_SOURCES.SCRYDEX_REAL,
    sourceId: scrydexId,
    pricingId: tcgGraphId,
  })),
});
