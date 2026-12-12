import { compactMap } from '@kamaalio/kamaal/arrays';
import { matchesCardNumber, type CardNumberAlias } from '@tcg/card-search';

import { CARD_GAME_MAP, PRICING_SOURCES, type CardGame } from '../../card-pricing/types.ts';
import { printingKey } from '../../card-pricing/utils/printing-key.ts';
import { splitScrydexPricingId } from '../../card-pricing/utils/variant-identity.ts';
import type { SetOwnershipCard } from '../../cards/types.ts';
import { compareSets, setCollectorNumber, type SetExpansion, type SetInventory, type SetPrinting } from '../catalog.ts';

const byNumber = new Intl.Collator('en', { numeric: true });
export const normalizeSetSearch = (value: string) => value.normalize('NFKC').trim().toLowerCase().replace(/\s+/g, ' ');

export interface Slot {
  setId: string;
  number: string;
  printings: readonly SetPrinting[];
}

export interface ChecklistRow {
  slot: Slot;
  printing: SetPrinting | undefined;
}

interface ChecklistPrinting {
  slot: Slot;
  printing: SetPrinting;
}

interface Checklist {
  expansion: SetExpansion;
  slots: readonly Slot[];
  printingCount: number;
}

function setAliases(set: SetExpansion) {
  return [set.id, set.name, set.code ?? '', ...set.aliases].values().filter(Boolean).map(normalizeSetSearch).toArray();
}

const inventories = new WeakMap<SetInventory, SetChecklists>();

export function setChecklists(inventory: SetInventory) {
  const cached = inventories.get(inventory);

  if (cached != null) {
    return cached;
  }

  const checklists = new SetChecklists(inventory);
  inventories.set(inventory, checklists);

  return checklists;
}

class SetChecklists {
  readonly ordered: readonly Checklist[];
  readonly byId: ReadonlyMap<string, Checklist>;
  private readonly byPricingId = new Map<string, ChecklistPrinting[]>();
  private readonly pokemonSlotsByProviderId = new Map<string, Set<Slot>>();
  private readonly byAliasAndNumber = new Map<string, Set<Slot>>();
  private readonly byPrintingKey = new Map<string, readonly ChecklistPrinting[]>();

  constructor({ expansions, printings }: SetInventory) {
    const byExpansion = Map.groupBy(printings, printing => printing.setId);
    this.ordered = expansions.toSorted(compareSets).map(expansion => {
      const aliases = setAliases(expansion);
      const setPrintings = byExpansion.get(expansion.id) ?? [];

      const byCollectorNumber = Map.groupBy(setPrintings, printing => {
        return setCollectorNumber(expansion.game, printing.number);
      });

      const slots = Array.from(byCollectorNumber, ([number, variants]): Slot => ({
        setId: expansion.id,
        number,
        printings: variants.toSorted((a, b) => a.pricingId.localeCompare(b.pricingId)),
      })).sort((a, b) => byNumber.compare(a.number, b.number) || a.number.localeCompare(b.number));

      for (const slot of slots) {
        for (const printing of slot.printings) {
          const matches = this.byPricingId.get(printing.pricingId) ?? [];
          matches.push({ slot, printing });
          this.byPricingId.set(printing.pricingId, matches);
          this.byPrintingKey.set(setPrintingKey(printing), matches);

          if (printing.game === CARD_GAME_MAP.POKEMON) {
            const { providerId, variantName } = splitScrydexPricingId(printing.pricingId);

            if (variantName != null) {
              const providerSlots = this.pokemonSlotsByProviderId.get(providerId) ?? new Set<Slot>();
              providerSlots.add(slot);
              this.pokemonSlotsByProviderId.set(providerId, providerSlots);
            }
          }
        }

        for (const alias of aliases) {
          const key = JSON.stringify([alias, slot.number]);
          const matches = this.byAliasAndNumber.get(key) ?? new Set<Slot>();
          matches.add(slot);
          this.byAliasAndNumber.set(key, matches);
        }
      }

      return { expansion, slots, printingCount: setPrintings.length };
    });
    this.byId = new Map(this.ordered.map(checklist => [checklist.expansion.id, checklist]));
  }

  ownership(game: CardGame, cards: readonly SetOwnershipCard[]) {
    const slots = new Set<Slot>();
    const printings = new Set<SetPrinting>();

    for (const card of cards) {
      if (card.pricingCardId != null) {
        if (card.pricingSource === PRICING_SOURCES.SCRYDEX_REAL) {
          const matches = this.byPricingId.get(card.pricingCardId);

          for (const { slot, printing } of matches ?? []) {
            slots.add(slot);
            printings.add(printing);
          }

          if (matches == null && game === CARD_GAME_MAP.POKEMON) {
            // A legacy bare ID can identify a collector slot without identifying a finish.
            for (const slot of this.pokemonSlotsByProviderId.get(card.pricingCardId) ?? []) {
              slots.add(slot);
            }
          }
        }
      } else {
        const matches = this.byAliasAndNumber.get(
          JSON.stringify([normalizeSetSearch(card.setName), setCollectorNumber(game, card.cardNumber)]),
        );

        if (matches?.size === 1) {
          for (const slot of matches) {
            slots.add(slot);
            const [printing] = slot.printings;

            if (slot.printings.length === 1 && printing != null) {
              printings.add(printing);
            }
          }
        }
      }
    }

    return { slots, printings };
  }

  memberships(key: string) {
    const setIds = new Set((this.byPrintingKey.get(key) ?? []).map(({ slot }) => slot.setId));

    return compactMap([...setIds], id => {
      const expansion = this.byId.get(id)?.expansion;

      return expansion != null ? { id, name: expansion.name } : undefined;
    });
  }
}

export function setPrintingKey({ game, pricingId }: SetPrinting) {
  return printingKey({
    game,
    pricingSource: PRICING_SOURCES.SCRYDEX_REAL,
    pricingCardId: pricingId,
  });
}

export function matchesSet(expansion: SetExpansion, query: string) {
  const search = normalizeSetSearch(query);

  return setAliases(expansion).some(alias => alias.includes(search));
}

export function matchesChecklistCard(
  slot: Slot,
  printing: SetPrinting,
  search: string,
  alias: CardNumberAlias | undefined,
) {
  if (alias != null && alias.kind !== 'shorthand') {
    const name = normalizeSetSearch(printing.name).includes(normalizeSetSearch(alias.prefix));
    const collector = alias.kind === 'collector' && matchesCardNumber(alias, slot.number);

    return name && (matchesCardNumber(alias, printing.printedNumber) || collector);
  }

  if (
    search === '' ||
    normalizeSetSearch(printing.name).includes(search) ||
    (printing.game === CARD_GAME_MAP.POKEMON &&
      printing.illustrator != null &&
      normalizeSetSearch(printing.illustrator).includes(search))
  ) {
    return true;
  }

  const printed = normalizeSetSearch(printing.printedNumber);
  const collector = normalizeSetSearch(slot.number);
  const inferred = alias?.prefix === '' ? normalizeSetSearch(alias.number) : undefined;

  return printed.includes(search) || collector.includes(search) || printed === inferred || collector === inferred;
}
