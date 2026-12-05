import { compactMap } from '@kamaalio/kamaal/arrays';
import { InvalidValidation } from '@tcg/http/exceptions';
import { anyOf, cast, jsonbToTextRecordset, qualifiedColumn } from 'drizzle-extensions/postgres';
import { and, eq, exists, gt, like, or } from 'drizzle-orm';

import type { Transaction } from './collection-transactions.ts';
import { MAX_CARD_TAGS } from '../../cards/constants.ts';
import { DuplicateCardTagName } from '../../cards/exceptions.ts';
import {
  tagNameKey,
  type CardTag,
  type CardTagsQuery,
  type CardTagSelection,
  type NewCardTag,
} from '../../cards/schemas/tags.ts';
import { isPostgresUniqueViolation } from '../../db/errors.ts';
import type { Database } from '../../db/index.ts';
import { card, cardTag, cardTagAssignment } from '../../db/schema/cards.ts';
import { serializePage } from '../../schemas/pagination.ts';
import { cursorPage, encodeCursor } from '../../utils/pagination.ts';
import { literalSubstringPattern } from '../../utils/search.ts';
import type { AuthenticatedIdentity } from '../contracts.ts';

const tagFields = { id: cardTag.id, name: cardTag.name, color_hex: cardTag.colorHex };

export class PostgresCardTagRepository {
  private readonly db: Database;
  private readonly identity: AuthenticatedIdentity;

  constructor(db: Database, identity: AuthenticatedIdentity) {
    this.db = db;
    this.identity = identity;
  }

  async resolveForEdit(tx: Transaction, selections: readonly CardTagSelection[]) {
    return selectCardTags(await this.resolveSelections(tx, selections), selections, 'edit');
  }

  assignmentPredicate(tx: Transaction, tagId: string) {
    return exists(
      tx
        .select({ tagId: cardTagAssignment.tagId })
        .from(cardTagAssignment)
        .where(
          and(
            eq(cardTagAssignment.tagId, tagId),
            eq(cardTagAssignment.userId, this.identity.requireUserId()),
            eq(cardTagAssignment.cardId, card.id),
          ),
        ),
    );
  }

  async list(options: CardTagsQuery) {
    const { cursor, limit } = options;
    const query = tagNameKey(options.query ?? '');

    if (cursor != null && cursor.query !== query) {
      throw new InvalidValidation(undefined, [{ path: ['cursor'], message: 'Invalid pagination cursor' }]);
    }

    const rows = await this.db
      .select({ ...tagFields, nameKey: cardTag.nameKey })
      .from(cardTag)
      .where(
        and(
          eq(cardTag.userId, this.identity.requireUserId()),
          cursor != null ? gt(cardTag.nameKey, cursor.name) : undefined,
          query ? like(cardTag.nameKey, literalSubstringPattern(query)) : undefined,
        ),
      )
      .orderBy(cardTag.nameKey)
      .limit(limit + 1);

    const { page, nextCursor } = cursorPage(rows, limit, last => encodeCursor({ name: last.nameKey, query }));

    return serializePage(
      page.map(({ nameKey: _nameKey, ...tag }) => tag),
      nextCursor,
    );
  }

  async update(tagId: string, values: NewCardTag) {
    try {
      const [tag] = await this.db
        .update(cardTag)
        .set({ name: values.name, nameKey: tagNameKey(values.name), colorHex: values.color_hex })
        .where(and(eq(cardTag.userId, this.identity.requireUserId()), eq(cardTag.id, tagId)))
        .returning(tagFields);

      return tag;
    } catch (error) {
      if (error instanceof Error && isPostgresUniqueViolation(error, 'card_tag_user_name_idx')) {
        throw new DuplicateCardTagName();
      }

      throw error;
    }
  }

  async readForCards(tx: Transaction, cardIds: string[]) {
    const tags = new Map<string, CardTag[]>();

    if (cardIds.length === 0) {
      return tags;
    }

    const rows = await tx
      .select({ ...tagFields, cardId: cardTagAssignment.cardId })
      .from(cardTagAssignment)
      .innerJoin(cardTag, and(eq(cardTag.id, cardTagAssignment.tagId), eq(cardTag.userId, cardTagAssignment.userId)))
      .where(
        and(
          eq(cardTagAssignment.userId, this.identity.requireUserId()),
          anyOf(cardTagAssignment.cardId, cardIds, 'uuid'),
        ),
      )
      .orderBy(cardTag.nameKey);

    for (const { cardId, ...tag } of rows) {
      const current = tags.get(cardId);

      if (current == null) {
        tags.set(cardId, [tag]);
      } else {
        current.push(tag);
      }
    }

    return tags;
  }

  async withTags<Row extends { id: string }>(tx: Transaction, cards: Row[]) {
    const tags = await this.readForCards(
      tx,
      cards.map(({ id }) => id),
    );

    return cards.map(card => ({ ...card, tags: tags.get(card.id) ?? [] }));
  }

  async resolveSelections(tx: Transaction, selections: readonly CardTagSelection[]) {
    const userId = this.identity.requireUserId();
    const ids = new Set<string>();
    const names = new Map<string, NewCardTag>();

    for (const tag of selections) {
      if ('id' in tag) {
        ids.add(tag.id.toLowerCase());
      } else {
        const key = tagNameKey(tag.name);

        if (!names.has(key)) {
          names.set(key, tag);
        }
      }
    }

    const keys = [...names.keys()].sort();

    if (keys.length > 0) {
      await tx
        .insert(cardTag)
        .values(
          compactMap(keys, nameKey => {
            const tag = names.get(nameKey);

            return tag != null ? { userId, nameKey, name: tag.name, colorHex: tag.color_hex } : undefined;
          }),
        )
        .onConflictDoNothing({ target: [cardTag.userId, cardTag.nameKey] });
    }

    const rows =
      selections.length === 0
        ? []
        : await tx
            .select({ ...tagFields, nameKey: cardTag.nameKey })
            .from(cardTag)
            .where(
              and(
                eq(cardTag.userId, userId),
                or(
                  ids.size > 0 ? anyOf(cardTag.id, [...ids], 'uuid') : undefined,
                  keys.length > 0 ? anyOf(cardTag.nameKey, keys, 'text') : undefined,
                ),
              ),
            )
            .orderBy(cardTag.nameKey);

    return {
      byId: new Map(rows.map(({ nameKey: _key, ...tag }) => [tag.id, tag])),
      byName: new Map(rows.map(({ nameKey, ...tag }) => [nameKey, tag])),
      order: new Map(rows.map(({ id }, index) => [id, index])),
    };
  }

  async writeChanges(
    tx: Transaction,
    changes: readonly { cardId: string; before: readonly CardTag[]; after: readonly CardTag[] }[],
  ) {
    const userId = this.identity.requireUserId();
    const removed: { cardId: string; tagId: string }[] = [];
    const added: { cardId: string; tagId: string }[] = [];

    for (const { cardId, before, after } of changes) {
      const oldIds = new Set(before.map(({ id }) => id));
      const newIds = new Set(after.map(({ id }) => id));

      for (const tagId of oldIds) {
        if (!newIds.has(tagId)) {
          removed.push({ cardId, tagId });
        }
      }

      for (const tagId of newIds) {
        if (!oldIds.has(tagId)) {
          added.push({ cardId, tagId });
        }
      }
    }

    if (removed.length > 0) {
      const alias = 'removed_tags';
      const cardId = cast<string>(qualifiedColumn<string>(alias, 'cardId'), 'uuid');
      const tagId = cast<string>(qualifiedColumn<string>(alias, 'tagId'), 'uuid');

      const matches = tx
        .select({ cardId })
        .from(jsonbToTextRecordset(removed, alias, ['cardId', 'tagId']))
        .where(and(eq(cardTagAssignment.cardId, cardId), eq(cardTagAssignment.tagId, tagId)));

      await tx.delete(cardTagAssignment).where(and(eq(cardTagAssignment.userId, userId), exists(matches)));
    }

    if (added.length > 0) {
      const cardIds = [...new Set(added.map(({ cardId }) => cardId))];

      const assignments = await tx
        .select({ cardId: cardTagAssignment.cardId, slot: cardTagAssignment.slot })
        .from(cardTagAssignment)
        .where(and(eq(cardTagAssignment.userId, userId), anyOf(cardTagAssignment.cardId, cardIds, 'uuid')));

      const slotsByCard = new Map<string, Set<number>>();

      for (const [cardId, rows] of Map.groupBy(assignments, ({ cardId }) => cardId)) {
        slotsByCard.set(cardId, new Set(rows.map(({ slot }) => slot)));
      }

      const newAssignments = added.map(assignment => {
        const slots = slotsByCard.get(assignment.cardId) ?? new Set<number>();
        let slot = 1;

        while (slots.has(slot)) {
          slot += 1;
        }

        if (slot > MAX_CARD_TAGS) {
          throw new InvalidValidation(undefined, [
            { path: ['tags'], message: `A card can have at most ${MAX_CARD_TAGS} tags` },
          ]);
        }

        slots.add(slot);
        slotsByCard.set(assignment.cardId, slots);

        return { ...assignment, slot };
      });

      const alias = 'added_tags';

      await tx.insert(cardTagAssignment).select(
        tx
          .select({
            userId: cast<string>(userId, 'text').as('user_id'),
            cardId: cast<string>(qualifiedColumn<string>(alias, 'cardId'), 'uuid').as('card_id'),
            tagId: cast<string>(qualifiedColumn<string>(alias, 'tagId'), 'uuid').as('tag_id'),
            slot: cast<number>(qualifiedColumn<string>(alias, 'slot'), 'integer').as('slot'),
          })
          .from(jsonbToTextRecordset(newAssignments, alias, ['cardId', 'tagId', 'slot'])),
      );
    }
  }
}

export function selectCardTags(
  resolved: Awaited<ReturnType<PostgresCardTagRepository['resolveSelections']>>,
  selections: readonly CardTagSelection[],
  mode: 'edit' | 'restore',
) {
  const tags = new Map<string, CardTag>();

  const issues: { path: (string | number)[]; message: string }[] = [];

  for (const [index, selection] of selections.entries()) {
    const tag =
      'id' in selection
        ? resolved.byId.get(selection.id.toLowerCase())
        : resolved.byName.get(tagNameKey(selection.name));

    if (tag == null) {
      issues.push({ path: ['tags', index, 'id'], message: 'Tag is unavailable' });
      continue;
    }

    if (mode === 'edit' && 'color_hex' in selection && selection.color_hex !== tag.color_hex) {
      issues.push({ path: ['tags', index, 'name'], message: 'A tag with this name already exists' });
      continue;
    }

    tags.set(tag.id, tag);
  }

  if (issues.length > 0) {
    throw new InvalidValidation(undefined, issues);
  }

  return [...tags.values()].sort((a, b) => (resolved.order.get(a.id) ?? 0) - (resolved.order.get(b.id) ?? 0));
}

export function matchesBackupTags(saved: readonly CardTag[], incoming: readonly NewCardTag[] | undefined) {
  if (incoming === undefined) {
    return true;
  }

  const names = new Set(incoming.map(tag => tagNameKey(tag.name)));

  return saved.length === names.size && saved.every(tag => names.has(tagNameKey(tag.name)));
}
