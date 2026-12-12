import { compactMap } from '@kamaalio/kamaal/arrays';
import {
  caseWhen,
  coalesce,
  excluded,
  jsonPath,
  jsonPathText,
  jsonType,
  jsonText,
  now,
  nullIf,
  regexpReplaceAll,
  scalarSubquery,
} from 'drizzle-extensions/postgres';
import { and, desc, eq, inArray, isNotNull, isNull, type SQLWrapper } from 'drizzle-orm';

import { SCRYDEX_PRICING_SOURCES } from '../../card-pricing/scrydex/printing-id.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import type { CardWithPurchases } from '../../cards/types.ts';
import type { Database } from '../../db/index.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card, cardMetadata } from '../../db/schema/cards.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

type PrintingIdentity = Record<'pricingSource' | 'game' | 'pricingCardId', SQLWrapper>;

const translationPath = ['translation', 'en', 'name'] as const;

const legacyEnglishName = caseWhen<string | null>(
  [
    {
      when:
        and(
          inArray(cardPrice.pricingSource, SCRYDEX_PRICING_SOURCES),
          eq(jsonType(jsonPath(cardPrice.raw, translationPath)), 'string'),
        ) ?? false,
      result: nullIf<string>(
        regexpReplaceAll(jsonPathText(cardPrice.raw, translationPath), '^[[:space:]]+|[[:space:]]+$', ''),
        '',
      ),
    },
  ],
  null,
);

const cachedEnglishName = coalesce<string | null>(
  nullIf<string>(jsonText(cardPrice.prices, 'englishSearchAlias'), ''),
  legacyEnglishName,
);

export class PostgresCardMetadataRepository {
  private readonly db: Database;
  private readonly identity: AuthenticatedIdentity;

  constructor(db: Database, identity: AuthenticatedIdentity) {
    this.db = db;
    this.identity = identity;
  }

  cachedEnglishSearchAlias(printing: PrintingIdentity) {
    return scalarSubquery<string | null>(this.latestCachedEnglishName(printing));
  }

  private latestCachedEnglishName(printing: PrintingIdentity) {
    return this.db
      .select({ name: cachedEnglishName.as('english_search_alias') })
      .from(cardPrice)
      .where(
        and(
          eq(printing.game, CARD_GAME_MAP.POKEMON),
          eq(cardPrice.pricingSource, printing.pricingSource),
          eq(cardPrice.game, printing.game),
          eq(cardPrice.pricingCardId, printing.pricingCardId),
          isNotNull(cachedEnglishName),
        ),
      )
      .orderBy(desc(cardPrice.pricedOn))
      .limit(1);
  }

  async backfillEnglishSearchAliases(cards: CardWithPurchases[]) {
    const candidateIds = compactMap(cards, ({ id, game, englishSearchAlias, pricingSource, pricingCardId }) => {
      return game === CARD_GAME_MAP.POKEMON &&
        englishSearchAlias == null &&
        pricingSource != null &&
        pricingCardId != null
        ? id
        : undefined;
    });

    if (candidateIds.length === 0) {
      return cards;
    }

    const printings = this.db
      .selectDistinct({
        pricingSource: card.pricingSource,
        game: card.game,
        pricingCardId: card.pricingCardId,
      })
      .from(card)
      .where(and(eq(card.userId, this.identity.requireUserId()), inArray(card.id, candidateIds)))
      .as('printings');

    const cached = this.latestCachedEnglishName(printings).as('cached_english_name');

    const aliasesToInsert = this.db
      .select({
        pricingSource: printings.pricingSource,
        game: printings.game,
        pricingCardId: printings.pricingCardId,
        englishSearchAlias: cached.name,
      })
      .from(printings)
      .crossJoinLateral(cached)
      .orderBy(printings.pricingSource, printings.pricingCardId);

    const written = await this.db
      .insert(cardMetadata)
      .select(aliasesToInsert)
      .onConflictDoUpdate({
        target: [cardMetadata.pricingSource, cardMetadata.game, cardMetadata.pricingCardId],
        set: {
          englishSearchAlias: coalesce<string | null>(
            cardMetadata.englishSearchAlias,
            excluded(cardMetadata.englishSearchAlias),
          ),
          updatedAt: caseWhen<Date>(
            [{ when: isNull(cardMetadata.englishSearchAlias), result: now() }],
            cardMetadata.updatedAt,
          ),
        },
      })
      .returning({
        pricingSource: cardMetadata.pricingSource,
        pricingCardId: cardMetadata.pricingCardId,
        englishSearchAlias: cardMetadata.englishSearchAlias,
      });

    const key = (source: string | null, printing: string | null) => JSON.stringify([source, printing]);
    const aliases = new Map(written.map(row => [key(row.pricingSource, row.pricingCardId), row.englishSearchAlias]));

    return cards.map(card => {
      const alias = aliases.get(key(card.pricingSource, card.pricingCardId));

      return card.game === CARD_GAME_MAP.POKEMON && card.englishSearchAlias == null && alias != null
        ? { ...card, englishSearchAlias: alias }
        : card;
    });
  }
}
