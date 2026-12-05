import { sha256Hex } from '@tcg/crypto/sha256';

export function printingKey(row: { pricingSource: string; game: string; pricingCardId: string }): string {
  return sha256Hex(JSON.stringify([row.pricingSource, row.game, row.pricingCardId]));
}

export function catalogPrintingUUID(key: string): string {
  return `${key.slice(0, 8)}-${key.slice(8, 12)}-8${key.slice(13, 16)}-8${key.slice(17, 20)}-${key.slice(20, 32)}`;
}
