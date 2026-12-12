import { sql } from 'drizzle-orm';
import {
  check,
  boolean,
  foreignKey,
  index,
  integer,
  numeric,
  date,
  pgEnum,
  pgTable,
  primaryKey,
  text,
  timestamp,
  uniqueIndex,
  uuid,
} from 'drizzle-orm/pg-core';

import { user } from './better-auth.ts';
import { currencyConstraint } from './currency.ts';
import { wishlist } from './wishlist.ts';
import type { Currency } from '../../card-pricing/types.ts';
import { MAX_CARD_TAGS } from '../../cards/constants.ts';
import { CARD_GAMES, CARD_CONDITIONS, MAX_COPIES_PER_CONDITION } from '../../cards/types.ts';
import { MAX_BINDER_DIMENSION } from '../../collections/constants.ts';
import { COLLECTION_KIND_MAP } from '../../collections/domain/kinds.ts';

export const cardGameEnum = pgEnum('card_game', CARD_GAMES);

export const cardConditionEnum = pgEnum('card_condition', CARD_CONDITIONS);

export const cardMetadata = pgTable(
  'card_metadata',
  {
    pricingSource: text('pricing_source').notNull(),
    game: cardGameEnum('game').notNull(),
    pricingCardId: text('pricing_card_id').notNull(),
    illustrator: text('illustrator'),
    rarity: text('rarity'),
    englishSearchAlias: text('english_search_alias'),
    updatedAt: timestamp('updated_at')
      .defaultNow()
      .$onUpdate(() => new Date())
      .notNull(),
  },
  table => [primaryKey({ columns: [table.pricingSource, table.game, table.pricingCardId] })],
);

export const collectionKind = pgEnum('collection_kind', COLLECTION_KIND_MAP);

export const cardCollection = pgTable(
  'card_collection',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    userId: text('user_id')
      .notNull()
      .references(() => user.id, { onDelete: 'cascade' }),
    importSourceId: uuid('import_source_id'),
    name: text('name').notNull(),
    kind: collectionKind().notNull().default(COLLECTION_KIND_MAP.REGULAR),
    isUnfiled: boolean('is_unfiled').notNull().default(false),
    columns: integer('columns').notNull().default(3),
    rows: integer('rows').notNull().default(3),
    revision: integer('revision').notNull().default(0),
  },
  t => {
    return [
      index('collection_user_id_idx').on(t.userId, t.id),
      uniqueIndex('collection_id_user_idx').on(t.id, t.userId),
      uniqueIndex('collection_user_source_idx').on(t.userId, t.importSourceId),
      check(
        'collection_unfiled_kind_check',
        sql`not ${t.isUnfiled} or ${t.kind} = ${sql.raw(`'${COLLECTION_KIND_MAP.REGULAR}'`)}`,
      ),
      uniqueIndex('collection_user_unfiled_idx')
        .on(t.userId)
        .where(sql`${t.isUnfiled}`),
      check(
        'collection_dimensions_check',
        sql`${t.columns} between 1 and ${sql.raw(String(MAX_BINDER_DIMENSION))} and ${t.rows} between 1 and ${sql.raw(String(MAX_BINDER_DIMENSION))}`,
      ),
    ];
  },
);

export const card = pgTable(
  'card',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    importSourceId: uuid('import_source_id'),
    collectionId: uuid('collection_id'),
    userId: text('user_id')
      .notNull()
      .references(() => user.id, { onDelete: 'cascade' }),
    game: cardGameEnum('game').notNull(),
    name: text('name').notNull(),
    setName: text('set_name').notNull(),
    cardNumber: text('card_number').notNull(),
    pricingCardId: text('pricing_card_id'),
    pricingSource: text('pricing_source'),
    notes: text('notes'),
    createdAt: timestamp('created_at').defaultNow().notNull(),
    updatedAt: timestamp('updated_at')
      .defaultNow()
      .$onUpdate(() => new Date())
      .notNull(),
  },
  table => {
    return [
      uniqueIndex('card_id_user_idx').on(table.id, table.userId),
      foreignKey({
        columns: [table.collectionId, table.userId],
        foreignColumns: [cardCollection.id, cardCollection.userId],
      }),
      index('card_user_collection_idx').on(table.userId, table.collectionId, table.createdAt.desc(), table.id.desc()),
      index('card_user_printing_idx').on(table.userId, table.game, table.pricingSource, table.pricingCardId),
      uniqueIndex('card_userId_importSourceId_idx').on(table.userId, table.importSourceId),
      index('card_userId_createdAt_id_idx').on(table.userId, table.createdAt.desc(), table.id.desc()),
      check(
        'card_pricing_identity_pair_check',
        sql`(${table.pricingCardId} is null and ${table.pricingSource} is null) or (${table.pricingCardId} is not null and ${table.pricingSource} is not null)`,
      ),
    ];
  },
);

export const cardTag = pgTable(
  'card_tag',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    userId: text('user_id')
      .notNull()
      .references(() => user.id, { onDelete: 'cascade' }),
    name: text('name').notNull(),
    nameKey: text('name_key').notNull(),
    colorHex: text('color_hex').notNull(),
  },
  t => {
    return [
      uniqueIndex('card_tag_user_name_idx').on(t.userId, t.nameKey),
      uniqueIndex('card_tag_id_user_idx').on(t.id, t.userId),
      check('card_tag_name_check', sql`char_length(${t.name}) between 1 and 60`),
      check('card_tag_color_check', sql`${t.colorHex} ~ '^#[0-9A-F]{6}$'`),
    ];
  },
);

export const cardTagAssignment = pgTable(
  'card_tag_assignment',
  {
    userId: text('user_id').notNull(),
    cardId: uuid('card_id').notNull(),
    tagId: uuid('tag_id').notNull(),
    slot: integer('slot').notNull(),
  },
  t => {
    return [
      primaryKey({ columns: [t.cardId, t.userId, t.tagId] }),
      uniqueIndex('card_tag_assignment_card_slot_idx').on(t.cardId, t.userId, t.slot),
      check('card_tag_assignment_slot_check', sql`${t.slot} between 1 and ${sql.raw(String(MAX_CARD_TAGS))}`),
      index('card_tag_assignment_tag_user_card_idx').on(t.tagId, t.userId, t.cardId),
      foreignKey({ columns: [t.cardId, t.userId], foreignColumns: [card.id, card.userId] }).onDelete('cascade'),
      foreignKey({ columns: [t.tagId, t.userId], foreignColumns: [cardTag.id, cardTag.userId] }).onDelete('cascade'),
    ];
  },
);

export const binderPage = pgTable(
  'binder_page',
  {
    id: uuid('id').primaryKey(),
    collectionId: uuid('collection_id')
      .notNull()
      .references(() => cardCollection.id, { onDelete: 'cascade' }),
    position: integer('position').notNull(),
  },
  t => [uniqueIndex('binder_page_position_idx').on(t.collectionId, t.position)],
);

export const collectionSlot = pgTable(
  'collection_slot',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    pageId: uuid('page_id')
      .notNull()
      .references(() => binderPage.id, { onDelete: 'cascade' }),
    cardId: uuid('card_id').references(() => card.id, { onDelete: 'set null' }),
    wishlistUserId: text('wishlist_user_id'),
    wishlistPrintingKey: text('wishlist_printing_key'),
    plannedAt: timestamp('planned_at', { withTimezone: true, mode: 'string' }),
    label: text('label'),
    row: integer('row').notNull(),
    column: integer('column').notNull(),
    quantity: integer('quantity').notNull().default(0),
  },
  t => {
    return [
      uniqueIndex('collection_slot_position_idx').on(t.pageId, t.row, t.column),
      index('collection_slot_card_idx').on(t.cardId),
      index('collection_slot_wishlist_idx')
        .on(t.wishlistUserId, t.wishlistPrintingKey, t.plannedAt, t.id)
        .where(sql`${t.wishlistPrintingKey} is not null`),
      foreignKey({
        columns: [t.wishlistUserId, t.wishlistPrintingKey],
        foreignColumns: [wishlist.userId, wishlist.printingKey],
      }).onDelete('set null'),
      check('collection_slot_position_check', sql`${t.row} > 0 and ${t.column} > 0 and ${t.quantity} >= 0`),
      check(
        'collection_slot_wishlist_check',
        sql`(${t.wishlistUserId} is null) = (${t.wishlistPrintingKey} is null)
        and (${t.wishlistPrintingKey} is null or (${t.cardId} is null and ${t.plannedAt} is not null))`,
      ),
    ];
  },
);

export const cardConditionQuantity = pgTable(
  'card_condition_quantity',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    cardId: uuid('card_id')
      .notNull()
      .references(() => card.id, { onDelete: 'cascade' }),
    condition: cardConditionEnum('condition').notNull(),
    quantity: integer('quantity').notNull(),
    createdAt: timestamp('created_at').defaultNow().notNull(),
    updatedAt: timestamp('updated_at')
      .defaultNow()
      .$onUpdate(() => new Date())
      .notNull(),
  },
  table => [uniqueIndex('card_condition_quantity_cardId_condition_idx').on(table.cardId, table.condition)],
);

export const cardPurchaseBatch = pgTable(
  'card_purchase_batch',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    cardId: uuid('card_id')
      .notNull()
      .references(() => card.id, { onDelete: 'cascade' }),
    condition: cardConditionEnum('condition').notNull(),
    quantity: integer('quantity').notNull(),
    purchasePrice: numeric('purchase_price', { precision: 20, scale: 6 }),
    currency: text('currency').$type<Currency>(),
    automaticPriceDate: date('automatic_price_date'),
    createdAt: timestamp('created_at').defaultNow().notNull(),
    updatedAt: timestamp('updated_at')
      .defaultNow()
      .$onUpdate(() => new Date())
      .notNull(),
  },
  table => {
    return [
      index('card_purchase_batch_cardId_idx').on(table.cardId, table.id),
      check(
        'card_purchase_batch_quantity_check',
        sql`${table.quantity} between 1 and ${sql.raw(String(MAX_COPIES_PER_CONDITION))}`,
      ),
      check(
        'card_purchase_batch_price_check',
        sql`${table.purchasePrice} >= 0 and ${table.purchasePrice} < 'Infinity'::numeric`,
      ),
      check('card_purchase_batch_currency_check', sql`${table.currency} in ${currencyConstraint}`),
      check(
        'card_purchase_batch_price_pair_check',
        sql`(${table.purchasePrice} is null) = (${table.currency} is null)`,
      ),
      check(
        'card_purchase_batch_date_check',
        sql`${table.automaticPriceDate} is null or ${table.purchasePrice} is not null`,
      ),
    ];
  },
);
