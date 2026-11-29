ALTER TABLE "card_metadata" ADD COLUMN "rarity" text;
--> statement-breakpoint
INSERT INTO "card_metadata" ("pricing_source", "game", "pricing_card_id", "rarity")
SELECT DISTINCT ON ("pricing_source", "game", "pricing_card_id")
  "pricing_source", "game", "pricing_card_id", btrim("prices"->>'rarity')
FROM "card_price"
WHERE nullif(btrim("prices"->>'rarity'), '') IS NOT NULL
ORDER BY "pricing_source", "game", "pricing_card_id", "priced_on" DESC, "fetched_at" DESC
ON CONFLICT ("pricing_source", "game", "pricing_card_id")
DO UPDATE SET "rarity" = excluded."rarity"
WHERE "card_metadata"."rarity" IS NULL;
