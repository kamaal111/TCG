CREATE TYPE "collection_kind" AS ENUM('regular', 'display');--> statement-breakpoint
ALTER TABLE "binder_slot" RENAME TO "collection_slot";--> statement-breakpoint
ALTER TABLE "collection_slot" DROP CONSTRAINT "binder_slot_card_id_card_id_fkey";--> statement-breakpoint
ALTER TABLE "collection_slot" DROP CONSTRAINT "binder_slot_positive_check";--> statement-breakpoint
ALTER INDEX "binder_slot_position_idx" RENAME TO "collection_slot_position_idx";--> statement-breakpoint
ALTER INDEX "binder_slot_card_idx" RENAME TO "collection_slot_card_idx";--> statement-breakpoint
ALTER TABLE "card_collection" ADD COLUMN "kind" "collection_kind" DEFAULT 'regular'::"collection_kind" NOT NULL;--> statement-breakpoint
ALTER TABLE "collection_slot" ADD COLUMN "wishlist_user_id" text;--> statement-breakpoint
ALTER TABLE "collection_slot" ADD COLUMN "wishlist_printing_key" text;--> statement-breakpoint
ALTER TABLE "collection_slot" ADD COLUMN "planned_at" timestamp with time zone;--> statement-breakpoint
ALTER TABLE "collection_slot" ADD COLUMN "label" text;--> statement-breakpoint
ALTER TABLE "collection_slot" ALTER COLUMN "card_id" DROP NOT NULL;--> statement-breakpoint
ALTER TABLE "collection_slot" ALTER COLUMN "quantity" SET DEFAULT 0;--> statement-breakpoint
CREATE INDEX "collection_slot_wishlist_idx" ON "collection_slot" ("wishlist_user_id","wishlist_printing_key","planned_at","id") WHERE "wishlist_printing_key" is not null;--> statement-breakpoint
ALTER TABLE "collection_slot" ADD CONSTRAINT "collection_slot_card_id_card_id_fkey" FOREIGN KEY ("card_id") REFERENCES "card"("id") ON DELETE SET NULL;--> statement-breakpoint
ALTER TABLE "collection_slot" ADD CONSTRAINT "collection_slot_tgjc4O4Qf4OZ_fkey" FOREIGN KEY ("wishlist_user_id","wishlist_printing_key") REFERENCES "wishlist"("user_id","printing_key") ON DELETE SET NULL;--> statement-breakpoint
ALTER TABLE "card_collection" ADD CONSTRAINT "collection_unfiled_kind_check" CHECK (not "is_unfiled" or "kind" = 'regular');--> statement-breakpoint
ALTER TABLE "collection_slot" ADD CONSTRAINT "collection_slot_position_check" CHECK ("row" > 0 and "column" > 0 and "quantity" >= 0);--> statement-breakpoint
ALTER TABLE "collection_slot" ADD CONSTRAINT "collection_slot_wishlist_check" CHECK (("wishlist_user_id" is null) = ("wishlist_printing_key" is null)
        and ("wishlist_printing_key" is null or ("card_id" is null and "planned_at" is not null)));