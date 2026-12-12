import crypto from 'node:crypto';

import { compactMap } from '@kamaalio/kamaal/arrays';
import { parseCardNumberAlias } from '@tcg/card-search';
import { NotFound, ServiceUnavailable } from '@tcg/http/exceptions';
import type { ExceptionContext } from '@tcg/http/exceptions';
import { serializePage } from '@tcg/http/pagination';

import type { SetExpansion, CatalogSetPrinting } from './catalog.ts';
import { SET_CHECKLIST_FILTER_MAP, SET_LIST_SECTION_MAP } from './constants.ts';
import {
  matchesChecklistCard,
  matchesSet,
  normalizeSetSearch,
  setChecklists,
  setPrintingKey,
  type ChecklistRow,
  type Slot,
} from './domain/checklist.ts';
import { setListSectionMatches, setListSorts, type SetListContext } from './list-options.ts';
import type { CardCatalog } from '../card-pricing/catalog.ts';
import type { PricingClient } from '../card-pricing/client.ts';
import { displayPricingResults } from '../card-pricing/display-results.ts';
import { cardLanguageFilter } from '../card-pricing/languages.ts';
import { catalogPrintingId } from '../card-pricing/printing-reference.ts';
import type { CardPricingRepository } from '../card-pricing/repository.ts';
import type { CardPricingService } from '../card-pricing/service.ts';
import { CARD_GAME_MAP, type CardGame } from '../card-pricing/types.ts';
import type { CardRepository } from '../cards/repository.ts';
import { decimalMicroUnits } from '../forex/domain/conversion.ts';
import type { ForexService } from '../forex/service.ts';
import { illustratorMatchKey } from '../schemas/illustrator-filter.ts';
import { rarityChoices, rarityCursorScope } from '../schemas/rarity-filter.ts';
import {
  compareNameSortKeys,
  comparePriceSortKeys,
  isDescendingSort,
  nameSortKey,
  orderBySortKey,
  priceSortDisplay,
  searchSortField,
  SEARCH_SORT_MAP,
  SORT_DIRECTION_MAP,
  SORT_FIELD_MAP,
  type SearchSort,
} from '../schemas/search-sort.ts';
import type { WishlistRepository } from '../wishlist/repository.ts';
import type { ChecklistQuery, SetCardDetailQuery, SetCardPath, SetListQuery, SetPath } from './schemas/params.ts';
import { setPage } from './utils/pagination.ts';

interface ChecklistOrderInput {
  c: SetsServiceDependencies;
  game: CardGame;
  descending: boolean;
  rows: readonly ChecklistRow[];
}

type ChecklistOrder =
  | { orderSlots: (slots: readonly Slot[], descending: boolean) => readonly Slot[] }
  | { orderRows: (input: ChecklistOrderInput) => readonly ChecklistRow[] | Promise<readonly ChecklistRow[]> };

const checklistOrderByField = {
  [SORT_FIELD_MAP.COLLECTOR_NUMBER]: {
    // The catalog orders slots once. Reverse the slots without changing the order of their printings.
    orderSlots: (slots, descending) => (descending ? slots.toReversed() : slots),
  },
  [SORT_FIELD_MAP.NAME]: {
    orderRows: ({ rows, descending }) => {
      return orderBySortKey(
        rows,
        ({ printing }) => (printing != null ? nameSortKey(printing.name) : undefined),
        compareNameSortKeys,
        descending,
      );
    },
  },
  [SORT_FIELD_MAP.PRICE]: {
    orderRows: async ({ c, game, rows, descending }) => {
      const ids = new Set(compactMap(rows, ({ printing }) => printing?.pricingId));

      if (ids.size === 0) {
        return rows;
      }

      const display = await priceSortDisplay(c.forexService);

      const quotes = await c.cardPricingRepository.cachedSortPrices(c.pricingClient.source, game, [...ids], display);

      return orderBySortKey(
        rows,
        ({ printing }) => {
          const amount = printing != null ? quotes.get(printing.pricingId) : undefined;

          return amount != null ? decimalMicroUnits(amount) : undefined;
        },
        comparePriceSortKeys,
        descending,
      );
    },
  },
} satisfies Record<ReturnType<typeof searchSortField>, ChecklistOrder>;

export interface SetsServiceDependencies {
  exception: ExceptionContext;
  cardPricingService: Pick<CardPricingService, 'priceSetPrinting'>;
  cardPricingRepository: Pick<CardPricingRepository, 'cachedSortPrices'>;
  cardCatalog?: CardCatalog;
  pricingClient: Pick<PricingClient, 'source'>;
  cardRepository: Pick<CardRepository, 'listSetOwnership'>;
  wishlistRepository: Pick<WishlistRepository, 'savedPrintingKeys'>;
  forexService: Pick<ForexService, 'displayContext'>;
}

export class SetsService {
  private readonly dependencies: SetsServiceDependencies;

  constructor(c: SetsServiceDependencies) {
    this.dependencies = c;
  }

  async list({ game, query: requestedQuery, section: requestedSection, cursor, view, sort, languages }: SetListQuery) {
    const query = requestedQuery ?? '';
    const section = requestedSection ?? SET_LIST_SECTION_MAP.ALL;
    const { catalog, checklists } = this.catalogForGame(game);
    const owned = await this.ownership(game, checklists);
    const individual = view === 'printings';
    const totals = new Map<string, number>();

    const ownedSetIDs = individual
      ? owned.printings.values().map(printing => printing.setId)
      : owned.slots.values().map(slot => slot.setId);

    for (const setId of ownedSetIDs) {
      totals.set(setId, (totals.get(setId) ?? 0) + 1);
    }

    const scope = ['sets-v2', catalog.version, game, query, section, ...(individual ? [view] : [])];
    const selectedLanguages = new Set(cardLanguageFilter(game, languages));

    if (selectedLanguages.size > 0) {
      scope.push(`languages:${[...selectedLanguages].join(',')}`);
    }

    const order = setListSorts.get(sort);

    const optionContext: SetListContext = {
      collected: ({ expansion }) => totals.get(expansion.id) ?? 0,
      total: ({ slots, printingCount }) => {
        return individual ? printingCount : slots.length;
      },
    };

    const include = (row: (typeof checklists.ordered)[number]) => {
      return (
        (selectedLanguages.size === 0 || selectedLanguages.has(row.expansion.language?.trim().toLowerCase() ?? '')) &&
        setListSectionMatches[section](row, optionContext) &&
        matchesSet(row.expansion, query)
      );
    };

    const matches = order != null ? checklists.ordered.filter(include) : undefined;

    const ordered =
      order != null && matches != null
        ? order.rule({ rows: matches, context: optionContext, descending: order.descending })
        : matches;

    if (sort != null && ordered != null) {
      scope.push(sort, crypto.hash('sha256', JSON.stringify(ordered.map(({ expansion }) => expansion.id))));
    }

    const { entries, nextCursor } = setPage(
      this.dependencies.exception,
      JSON.stringify(scope),
      cursor,
      ordered ?? checklists.ordered,
      ordered == null ? include : undefined,
    );

    const summaries = entries.map(row => {
      return summarize(row.expansion, optionContext.collected(row), optionContext.total(row));
    });

    return serializePage(summaries, nextCursor);
  }

  async checklist(
    { game, set_id }: SetPath,
    { filter: requestedFilter, order, cursor, rarity, illustrator, query, view, sort }: ChecklistQuery,
  ) {
    const filter = requestedFilter ?? SET_CHECKLIST_FILTER_MAP.ALL;
    const { catalog, checklists } = this.catalogForGame(game);
    const checklist = checklists.byId.get(set_id.toLowerCase());

    if (checklist == null) {
      throw new NotFound(this.dependencies.exception);
    }

    const owned = await this.ownership(game, checklists);
    const individual = view === 'printings';
    const selectedSort = sort ?? collectorSort(order);
    const ordering = checklistOrderByField[searchSortField(selectedSort)];
    const usesCatalogOrder = 'orderSlots' in ordering;
    const descending = isDescendingSort(selectedSort);
    const rarityScope = rarityCursorScope(rarity);
    const selectedRarities = new Set(rarity);
    const selectedIllustrators = new Set(illustrator?.map(illustratorMatchKey));
    const rawQuery = query ?? '';
    const search = normalizeSetSearch(rawQuery);
    const rawAlias = parseCardNumberAlias(game, rawQuery);
    const marked = rawAlias != null && rawAlias.kind !== 'shorthand';
    const alias = marked ? rawAlias : parseCardNumberAlias(game, search);

    const inferredNumber =
      alias?.kind === 'shorthand' && alias.prefix === '' ? normalizeSetSearch(alias.number) : undefined;

    const scopeParts = [
      'checklist',
      catalog.version,
      game,
      checklist.expansion.id,
      filter,
      ...(individual ? [view] : []),
      ...(usesCatalogOrder && descending ? [SORT_DIRECTION_MAP.DESCENDING] : []),
      ...(rarityScope != null ? [rarityScope] : []),
      ...(selectedIllustrators.size > 0
        ? [['illustrator', crypto.hash('sha256', JSON.stringify([...selectedIllustrators].sort()))]]
        : []),
      ...(search !== '' ? [['query', crypto.hash('sha256', search)]] : []),
      ...(marked ? [['marked-number', rawAlias.kind, rawAlias.prefix, rawAlias.number]] : []),
      ...(inferredNumber != null ? [['number', inferredNumber]] : []),
    ];

    const slots = usesCatalogOrder ? ordering.orderSlots(checklist.slots, descending) : checklist.slots;

    const matchesPrinting = (slot: Slot, printing: CatalogSetPrinting) => {
      return (
        (selectedRarities.size === 0 || (printing.rarity != null && selectedRarities.has(printing.rarity))) &&
        (selectedIllustrators.size === 0 ||
          (printing.illustrator != null && selectedIllustrators.has(illustratorMatchKey(printing.illustrator)))) &&
        matchesChecklistCard(slot, printing, search, alias)
      );
    };

    const rows: ChecklistRow[] = individual
      ? slots.flatMap(slot => slot.printings.map(printing => ({ slot, printing })))
      : slots.map(slot => ({ slot, printing: slot.printings.find(printing => matchesPrinting(slot, printing)) }));

    const isOwned = (slot: Slot, printing: CatalogSetPrinting) => {
      return individual ? owned.printings.has(printing) : owned.slots.has(slot);
    };

    const matches = ({ slot, printing }: ChecklistRow) => {
      if (printing == null) {
        return false;
      }

      const matchesOwnership =
        filter === SET_CHECKLIST_FILTER_MAP.ALL ||
        (filter === SET_CHECKLIST_FILTER_MAP.OWNED) === isOwned(slot, printing);

      return matchesOwnership && (!individual || matchesPrinting(slot, printing));
    };

    const ordered = usesCatalogOrder
      ? rows
      : await ordering.orderRows({ c: this.dependencies, game, descending, rows: rows.filter(matches) });

    if (!usesCatalogOrder) {
      // The cursor indexes the ordered matches. Refresh if a quote or ownership change moves an entry.
      const identities = ordered.map(({ slot, printing }) => [slot.number, printing?.pricingId]);
      scopeParts.push(selectedSort, crypto.hash('sha256', JSON.stringify(identities)));
    }

    const { entries, nextCursor } = setPage(
      this.dependencies.exception,
      JSON.stringify(scopeParts),
      cursor,
      ordered,
      usesCatalogOrder ? matches : undefined,
    );

    return {
      ...serializePage(
        compactMap(entries, ({ slot, printing }) => {
          if (printing == null) {
            return undefined;
          }

          const entry = {
            number: slot.number,
            printed_number: printing.printedNumber,
            name: printing.name,
            image_url: printing.image ?? undefined,
            owned: isOwned(slot, printing),
          };

          return individual
            ? { ...entry, printing_key: setPrintingKey(printing), ...variantLabel(slot, printing) }
            : entry;
        }),
        nextCursor,
      ),
      available_rarities:
        cursor == null
          ? rarityChoices(checklist.slots.values().flatMap(slot => slot.printings.map(printing => printing.rarity)))
          : undefined,
      available_illustrators:
        cursor == null && game === CARD_GAME_MAP.POKEMON
          ? [
              ...new Set(
                checklist.slots.values().flatMap(slot => compactMap(slot.printings, ({ illustrator }) => illustrator)),
              ),
            ].sort()
          : undefined,
      set: summarize(
        checklist.expansion,
        individual
          ? rows.filter(({ printing }) => printing != null && owned.printings.has(printing)).length
          : checklist.slots.filter(slot => owned.slots.has(slot)).length,
        rows.length,
      ),
    };
  }

  async cardDetail({ game, set_id, number }: SetCardPath, { printing_key: key }: SetCardDetailQuery) {
    const { checklists } = this.catalogForGame(game);
    const slot = checklists.byId.get(set_id.toLowerCase())?.slots.find(candidate => candidate.number === number);

    const selected =
      key == null ? slot?.printings : slot?.printings.filter(printing => setPrintingKey(printing) === key);

    if (selected == null || selected.length === 0) {
      throw new NotFound(this.dependencies.exception);
    }

    const pricing = this.dependencies.cardPricingService;

    const [prices, display] = await Promise.all([
      Promise.all(selected.map(printing => pricing.priceSetPrinting(game, printing.pricingId))),
      this.dependencies.forexService.displayContext(),
    ]);

    if (display.isErr()) {
      throw display.error;
    }

    const printings = await displayPricingResults(
      this.dependencies.wishlistRepository,
      compactMap(prices, price => {
        if (price == null) {
          return undefined;
        }

        const sets = price.printing_key != null ? checklists.memberships(price.printing_key) : undefined;

        return { ...price, catalog_sets: sets };
      }),
      display.value,
    );

    return { printings };
  }

  private catalogForGame(game: CardGame) {
    const catalog = this.dependencies.cardCatalog;
    const inventory = catalog?.setInventory(game);

    if (catalog == null || inventory == null) {
      throw new ServiceUnavailable(this.dependencies.exception, {
        code: 'SET_CATALOG_UNAVAILABLE',
        message: 'Set catalog is unavailable',
      });
    }

    return { catalog, checklists: setChecklists(inventory) };
  }

  private async ownership(game: CardGame, checklists: ReturnType<typeof setChecklists>) {
    const cards = await this.dependencies.cardRepository.listSetOwnership(game);
    const catalog = this.dependencies.cardCatalog;

    return checklists.ownership(
      game,
      cards.map(card => {
        const id = catalogPrintingId(catalog, { ...card, game });

        return catalog?.source != null && id != null
          ? { ...card, pricingSource: catalog.source, pricingCardId: id }
          : card;
      }),
    );
  }
}

function variantLabel(slot: Slot, printing: CatalogSetPrinting) {
  if (slot.printings.length < 2) {
    return {};
  }

  const { variantGroupId, variantName } = printing;

  if (variantName != null) {
    return { variant_name: variantName };
  }

  const hasNamedSibling = slot.printings.some(candidate => {
    return candidate.variantGroupId === variantGroupId && candidate.variantName != null;
  });

  return hasNamedSibling ? { variant_name: 'standard' } : { variant_index: slot.printings.indexOf(printing) + 1 };
}

function summarize(expansion: SetExpansion, collected: number, total: number) {
  return {
    id: expansion.id,
    name: expansion.name,
    code: expansion.code ?? undefined,
    logo: expansion.logo ?? undefined,
    symbol: expansion.symbol ?? undefined,
    language: expansion.language ?? undefined,
    release_date: expansion.releaseDate ?? undefined,
    collected,
    total,
  };
}

function collectorSort(order: ChecklistQuery['order']): SearchSort {
  return order === SORT_DIRECTION_MAP.DESCENDING
    ? SEARCH_SORT_MAP.COLLECTOR_NUMBER_DESCENDING
    : SEARCH_SORT_MAP.COLLECTOR_NUMBER_ASCENDING;
}
