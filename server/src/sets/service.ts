import crypto from 'node:crypto';

import { compactMap } from '@kamaalio/kamaal/arrays';
import { NotFound, ServiceUnavailable } from '@tcg/http/exceptions';

import type { SetExpansion, SetPrinting } from './catalog.ts';
import {
  matchesChecklistCard,
  matchesSet,
  normalizeSetSearch,
  setChecklists,
  setPrintingKey,
  type Slot,
} from './checklist.ts';
import { SET_CHECKLIST_FILTER_MAP, SET_LIST_SECTION_MAP } from './constants.ts';
import { displayPricingResults } from '../card-pricing/display-results.ts';
import { splitScrydexPricingId } from '../card-pricing/scrydex/normalize.ts';
import type { CardGame } from '../card-pricing/types.ts';
import type { HonoContext } from '../context.ts';
import { serializePage } from '../schemas/pagination.ts';
import { rarityChoices, rarityCursorScope } from '../schemas/rarity-filter.ts';
import { parseCardNumberAlias } from '../utils/card-search-query.ts';
import type { ChecklistQuery, SetCardDetailQuery, SetCardPath, SetListQuery, SetPath } from './schemas/params.ts';
import { setPage } from './utils/pagination.ts';

export class SetsService {
  private readonly c: HonoContext;

  constructor(c: HonoContext) {
    this.c = c;
  }

  async list({ game, query: requestedQuery, section: requestedSection, cursor, view }: SetListQuery) {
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

    const scope = JSON.stringify(['sets', catalog.version, game, query, section, ...(individual ? [view] : [])]);

    const { entries, nextCursor } = setPage(this.c, scope, cursor, checklists.ordered, checklist => {
      const { expansion, slots, printingCount } = checklist;
      const total = individual ? printingCount : slots.length;

      const collected = totals.get(expansion.id) ?? 0;

      return (
        matchesSet(expansion, query) && (section === SET_LIST_SECTION_MAP.ALL || (collected > 0 && collected < total))
      );
    });

    const summaries = entries.map(({ expansion, slots, printingCount }) => {
      return summarize(expansion, totals.get(expansion.id) ?? 0, individual ? printingCount : slots.length);
    });

    return serializePage(summaries, nextCursor);
  }

  async checklist(
    { game, set_id }: SetPath,
    { filter: requestedFilter, order, cursor, rarity, query, view }: ChecklistQuery,
  ) {
    const filter = requestedFilter ?? SET_CHECKLIST_FILTER_MAP.ALL;
    const { catalog, checklists } = this.catalogForGame(game);
    const checklist = checklists.byId.get(set_id.toLowerCase());

    if (checklist == null) {
      throw new NotFound(this.c);
    }

    const owned = await this.ownership(game, checklists);
    const individual = view === 'printings';
    const descending = order === 'desc';
    const rarityScope = rarityCursorScope(rarity);
    const selected = new Set(rarity);
    const search = normalizeSetSearch(query ?? '');
    const alias = parseCardNumberAlias(game, search);
    const inferredNumber = alias?.prefix === '' ? normalizeSetSearch(alias.number) : undefined;

    const scope = JSON.stringify([
      'checklist',
      catalog.version,
      game,
      checklist.expansion.id,
      filter,
      ...(individual ? [view] : []),
      ...(descending ? ['desc'] : []),
      ...(rarityScope != null ? [rarityScope] : []),
      ...(search === '' ? [] : [['query', crypto.hash('sha256', search)]]),
      ...(inferredNumber != null ? [['number', inferredNumber]] : []),
    ]);

    const slots = descending ? checklist.slots.toReversed() : checklist.slots;

    const matchesRarity = (printing: SetPrinting) => {
      return selected.size === 0 || (printing.rarity != null && selected.has(printing.rarity));
    };

    const rows = individual
      ? slots.flatMap(slot => slot.printings.map(printing => ({ slot, printing })))
      : slots.map(slot => ({ slot, printing: slot.printings.find(matchesRarity) }));

    const isOwned = (slot: Slot, printing: SetPrinting) => {
      return individual ? owned.printings.has(printing) : owned.slots.has(slot);
    };

    const { entries, nextCursor } = setPage(this.c, scope, cursor, rows, ({ slot, printing }) => {
      if (printing == null) {
        return false;
      }

      const matchesOwnership =
        filter === SET_CHECKLIST_FILTER_MAP.ALL ||
        (filter === SET_CHECKLIST_FILTER_MAP.OWNED) === isOwned(slot, printing);

      return (
        matchesOwnership && matchesRarity(printing) && matchesChecklistCard(slot, printing, search, inferredNumber)
      );
    });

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
      throw new NotFound(this.c);
    }

    const pricing = this.c.get('cardPricingService');

    const [prices, display] = await Promise.all([
      Promise.all(selected.map(printing => pricing.priceSetPrinting(game, printing.pricingId))),
      this.c.get('forexService').displayContext(),
    ]);

    if (display.isErr()) {
      throw display.error;
    }

    const printings = await displayPricingResults(
      this.c,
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
    const catalog = this.c.get('cardCatalog');
    const inventory = catalog?.setInventory(game);

    if (catalog == null || inventory == null) {
      throw new ServiceUnavailable(this.c, {
        code: 'SET_CATALOG_UNAVAILABLE',
        message: 'Set catalog is unavailable',
      });
    }

    return { catalog, checklists: setChecklists(inventory) };
  }

  private async ownership(game: CardGame, checklists: ReturnType<typeof setChecklists>) {
    return checklists.ownership(game, await this.c.get('cardRepository').listSetOwnership(game));
  }
}

function variantLabel(slot: Slot, printing: SetPrinting) {
  if (slot.printings.length < 2) {
    return {};
  }

  const { providerId, variantName } = splitScrydexPricingId(printing.game, printing.pricingId);

  if (variantName != null) {
    return { variant_name: variantName };
  }

  const hasNamedSibling = slot.printings.some(candidate => {
    const sibling = splitScrydexPricingId(candidate.game, candidate.pricingId);

    return sibling.providerId === providerId && sibling.variantName != null;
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
