import { compactMap } from '@kamaalio/kamaal/arrays';
import { TCGGRAPH_GAME_MAP, type TCGGraphCard, type TCGGraphClient } from '@tcg/tcggraph';
import { err, ok } from 'neverthrow';

import { isAllowedCardImageOrigin } from '../../card-images/domain/origin-url.ts';
import { CARD_CONDITION_MAP } from '../../cards/types.ts';
import { CARD_DATA_PROVIDER_MAP } from '../../config.ts';
import { CurrencySchema } from '../../forex/currencies.ts';
import { CatalogPricingSearch } from '../application/catalog-pricing-search.ts';
import type { CatalogPriceLookup, PricingClient, PricingClientResult } from '../client.ts';
import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame, type PricingCardRecord } from '../types.ts';

export const TCGGRAPH_GAMES = {
  [CARD_GAME_MAP.POKEMON]: TCGGRAPH_GAME_MAP.POKEMON,
  [CARD_GAME_MAP.ONE_PIECE]: TCGGRAPH_GAME_MAP.ONE_PIECE,
} as const;

const MARKETPLACE = {
  SNKRDUNK: 'snkrdunk',
  HARERUYA2: 'hareruya2',
  YUYUTEI: 'yuyutei',
  CARDMARKET: 'cardmarket',
  TCGPLAYER: 'tcgplayer',
} as const;

const DEFAULT_MARKETPLACES = [MARKETPLACE.TCGPLAYER, MARKETPLACE.CARDMARKET] as const;

const MARKETPLACES_BY_LANGUAGE = new Map([
  ['ja', [MARKETPLACE.SNKRDUNK, MARKETPLACE.HARERUYA2, MARKETPLACE.YUYUTEI, MARKETPLACE.CARDMARKET]],
]);

const PRINTING_SOURCE = {
  OWN: 'own',
  ENGLISH_TWIN: 'englishTwin',
  LOCALIZED_TWIN: 'localizedTwin',
} as const;

const FINISH = { NORMAL: 'normal' } as const;
const GRADE_CATEGORY = { RAW: 'raw', ANY: 'any' } as const;

export function tcgGraphImage(card: TCGGraphCard): string | undefined {
  return !(card.imageFrom === PRINTING_SOURCE.ENGLISH_TWIN)
    ? [card.images.large, card.images.normal, card.images.small].find(
        (url): url is string => url != null && isAllowedCardImageOrigin(url),
      )
    : undefined;
}

export function tcgGraphNumber(card: TCGGraphCard): string {
  return card.game === TCGGRAPH_GAMES[CARD_GAME_MAP.ONE_PIECE]
    ? (card.collectorNumber.split('_')[0] ?? card.collectorNumber)
    : card.collectorNumber;
}

export function tcgGraphNames(card: TCGGraphCard) {
  return {
    name: card.printedName || card.name,
    englishSearchAlias: card.printedName ? card.name : undefined,
  };
}

function normalize(card: TCGGraphCard): PricingCardRecord {
  const { name, englishSearchAlias } = tcgGraphNames(card);
  const sources = MARKETPLACES_BY_LANGUAGE.get(card.language) ?? DEFAULT_MARKETPLACES;

  const quotes = card.prices.filter(quote => quote.market != null || quote.low != null);
  const finishes = new Set(quotes.map(quote => quote.finish));

  const primaryFinish =
    (finishes.size === 1 ? quotes[0]?.finish : undefined) ??
    quotes.find(quote => quote.finish === FINISH.NORMAL)?.finish;

  const quote = !(
    card.pricesFrom === PRINTING_SOURCE.ENGLISH_TWIN || card.pricesFrom === PRINTING_SOURCE.LOCALIZED_TWIN
  )
    ? sources.map(source => quotes.find(row => row.source === source && row.finish === primaryFinish)).find(Boolean)
    : undefined;

  const quoteCurrency = CurrencySchema.safeParse(quote?.currency).data;

  return {
    raw: card,
    card: {
      id: card.id,
      name,
      cardNumber: tcgGraphNumber(card),
      pricing: {
        setName: card.set.name,
        image: tcgGraphImage(card),
        variantName: card.gameData?.variant ?? undefined,
        rarity: card.rarity ?? undefined,
        illustrator: card.artist ?? undefined,
        englishSearchAlias,
        market:
          quote != null && quoteCurrency != null
            ? {
                condition: CARD_CONDITION_MAP.NEAR_MINT,
                currency: quoteCurrency,
                low: quote.source !== MARKETPLACE.CARDMARKET ? (quote.low ?? undefined) : undefined,
                market: quote.market ?? undefined,
              }
            : undefined,
        gradedPrices:
          card.pricesFrom == null || card.pricesFrom === PRINTING_SOURCE.OWN
            ? compactMap(card.gradedPrices, row => {
                const grade = Number(row.grade);
                const currency = CurrencySchema.safeParse(row.currency).data;

                return currency != null &&
                  Number.isFinite(grade) &&
                  row.grader !== GRADE_CATEGORY.RAW &&
                  row.grader !== GRADE_CATEGORY.ANY
                  ? { company: row.grader.toUpperCase(), grade, currency, market: row.price }
                  : undefined;
              })
            : [],
      },
    },
  };
}

export class TCGGraphPricingClient implements PricingClient, CatalogPriceLookup {
  readonly provider = CARD_DATA_PROVIDER_MAP.TCGGRAPH;
  readonly search = new CatalogPricingSearch(this);
  readonly source = PRICING_SOURCES.TCGGRAPH;

  private readonly client: Pick<TCGGraphClient, 'getCardById'>;

  constructor(client: Pick<TCGGraphClient, 'getCardById'>) {
    this.client = client;
  }

  async getCardById(game: CardGame, id: string): Promise<PricingClientResult<PricingCardRecord | null>> {
    return (await this.client.getCardById(TCGGRAPH_GAMES[game], id)).map(card => {
      return card != null ? normalize(card) : null;
    });
  }

  async priceCatalogCards(game: CardGame, providerIds: readonly string[]) {
    const records: PricingCardRecord[] = [];

    for (const id of new Set(providerIds)) {
      const result = await this.getCardById(game, id);

      if (result.isErr()) {
        return err(result.error);
      }

      if (result.value != null) {
        records.push(result.value);
      }
    }

    return ok({
      records,
      providerResultCount: records.length,
      hasMore: false,
      rejectedCount: 0,
      missingBaseVariantCount: 0,
    });
  }
}
