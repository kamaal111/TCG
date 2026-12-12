import { collectionCatalogQuery, type CatalogIdentifier } from '../../card-pricing/catalog-query.ts';
import type { CardCatalog } from '../../card-pricing/catalog.ts';
import { cardLanguageFilter } from '../../card-pricing/languages.ts';
import { printingLanguageFilter } from '../../card-pricing/printing-languages.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import type { ForexDisplayContext } from '../../forex/display.ts';
import type { CardRepository } from '../repository.ts';
import type { CardsListQuery } from '../schemas/params.ts';

export function listCards(
  query: CardsListQuery,
  repository: Pick<CardRepository, 'listCollection'>,
  catalog: CardCatalog | undefined,
  sortDisplay: ForexDisplayContext | undefined,
) {
  const { game, set_name, illustrator, rarity, languages, ...pagination } = query;

  const pokemon = game == null || game === CARD_GAME_MAP.POKEMON;
  const catalogQuery = pokemon && pagination.query != null ? collectionCatalogQuery(pagination.query) : undefined;

  const catalogMatches =
    catalogQuery != null && catalog?.source != null
      ? {
          idsBySource: catalogMatchIds(catalog, catalog.source, catalogQuery.identifiers),
          qualifier: catalogQuery.qualifier,
        }
      : undefined;

  return repository.listCollection({
    ...pagination,
    sortDisplay,
    game,
    catalogMatches,
    setNames: set_name ?? [],
    illustrators: illustrator ?? [],
    rarities: rarity,
    languageFilter: printingLanguageFilter(catalog, cardLanguageFilter(game, languages)),
    backfillEnglishAliases: true,
  });
}

function catalogMatchIds(catalog: CardCatalog, source: string, identifiers: readonly CatalogIdentifier[]) {
  const game = CARD_GAME_MAP.POKEMON;
  const ids = catalog.matchingPricingIds(game, identifiers);

  return catalog.savedPrintingIds?.(game, ids) ?? new Map([[source, ids]]);
}
