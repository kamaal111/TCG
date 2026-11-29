import { InternalServerError } from '@tcg/http/exceptions';

import { CARD_GAME_MAP } from '../src/card-pricing/types.ts';
import type { SQLiteCardCatalog } from '../src/persistence/sqlite/card-catalog.ts';
import { SetProviderIdSchema } from '../src/sets/catalog.ts';

export function verifyReleaseSetInventory(catalog: SQLiteCardCatalog, requireProviderRecords?: boolean): void {
  for (const game of Object.values(CARD_GAME_MAP)) {
    const inventory = catalog.setInventory(game);

    if (inventory == null || inventory.printings.length === 0) {
      throw new InternalServerError(undefined, {
        diagnosticMessage: `Card catalog is missing set checklist data for ${game}`,
      });
    }

    if (requireProviderRecords) {
      for (const { id, providerRecord } of inventory.expansions) {
        if (SetProviderIdSchema.safeParse(providerRecord?.id).data !== id) {
          throw new InternalServerError(undefined, {
            diagnosticMessage: `Card catalog is missing a matching Scrydex record for set ${game}/${id}`,
          });
        }
      }
    }
  }
}
