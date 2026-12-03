CREATE TABLE "card_tag" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
	"user_id" text NOT NULL,
	"name" text NOT NULL,
	"name_key" text NOT NULL,
	"color_hex" text NOT NULL,
	CONSTRAINT "card_tag_name_check" CHECK (char_length("name") between 1 and 60),
	CONSTRAINT "card_tag_color_check" CHECK ("color_hex" ~ '^#[0-9A-F]{6}$')
);
--> statement-breakpoint
CREATE TABLE "card_tag_assignment" (
	"user_id" text,
	"card_id" uuid,
	"tag_id" uuid,
	"slot" integer NOT NULL,
	CONSTRAINT "card_tag_assignment_pkey" PRIMARY KEY("card_id","user_id","tag_id"),
	CONSTRAINT "card_tag_assignment_slot_check" CHECK ("slot" between 1 and 20)
);
--> statement-breakpoint
CREATE UNIQUE INDEX "card_tag_user_name_idx" ON "card_tag" ("user_id","name_key");--> statement-breakpoint
CREATE UNIQUE INDEX "card_tag_id_user_idx" ON "card_tag" ("id","user_id");--> statement-breakpoint
CREATE UNIQUE INDEX "card_tag_assignment_card_slot_idx" ON "card_tag_assignment" ("card_id","user_id","slot");--> statement-breakpoint
CREATE INDEX "card_tag_assignment_tag_user_card_idx" ON "card_tag_assignment" ("tag_id","user_id","card_id");--> statement-breakpoint
ALTER TABLE "card_tag" ADD CONSTRAINT "card_tag_user_id_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "user"("id") ON DELETE CASCADE;--> statement-breakpoint
ALTER TABLE "card_tag_assignment" ADD CONSTRAINT "card_tag_assignment_card_id_user_id_card_id_user_id_fkey" FOREIGN KEY ("card_id","user_id") REFERENCES "card"("id","user_id") ON DELETE CASCADE;--> statement-breakpoint
ALTER TABLE "card_tag_assignment" ADD CONSTRAINT "card_tag_assignment_tag_id_user_id_card_tag_id_user_id_fkey" FOREIGN KEY ("tag_id","user_id") REFERENCES "card_tag"("id","user_id") ON DELETE CASCADE;