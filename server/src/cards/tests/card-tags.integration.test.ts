import assert from 'node:assert/strict';

import { drizzle } from 'drizzle-orm/node-postgres';

import { createCardRequest, createTestCard, ownershipPayload, validCardPayload } from './utils.ts';
import { StaticScrydexClient } from '../../card-pricing/scrydex/static-client.ts';
import { BackupSchema } from '../../collections/schemas/responses.ts';
import { appRelations } from '../../db/schema/index.ts';
import { sessionHeaders } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { ManifestSchema } from '../schemas/offline-collection.ts';
import { CardSchema, CardsListResponseSchema, OwnedCardDetailsSchema } from '../schemas/responses.ts';
import { CardTagSchema, CardTagsResponseSchema } from '../schemas/tags.ts';

const cardsPath = '/app-api/cards';
const tagsPath = '/app-api/cards/tags';
const tagDraft = { name: 'Japan trip', color_hex: '#FDE68A' };

integrationTest(
  'updates a shared tag without changing card assignments',
  async ({ app, user, authenticatedHeaders: headers }) => {
    const first = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [tagDraft] });
    const tag = first.tags?.[0];
    assert(tag != null);
    const second = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [{ id: tag.id }] });
    const manifestPath = `${cardsPath}/offline/manifest`;
    const original = ManifestSchema.parse(await (await app.request(manifestPath, { headers })).json());

    const saved = await app.request(`${tagsPath}/${tag.id}`, {
      method: 'PUT',
      headers,
      body: JSON.stringify({ name: ' Japan 2026 ', color_hex: '#1725ab' }),
    });

    expect(saved.status).toBe(200);
    const updated = CardTagSchema.parse(await saved.json());
    expect(updated).toEqual({ id: tag.id, name: 'Japan 2026', color_hex: '#1725AB' });

    const cards = await app.request(`${cardsPath}?tag_id=${tag.id}`, { headers });
    const entries = CardsListResponseSchema.parse(await cards.json()).entries;
    expect(new Set(entries.map(card => card.id))).toEqual(new Set([first.id, second.id]));
    expect(entries.map(card => card.tags)).toEqual([[updated], [updated]]);

    const found = await app.request(`${tagsPath}?query=2026`, { headers });
    expect(CardTagsResponseSchema.parse(await found.json()).entries).toEqual([updated]);
    const latest = ManifestSchema.parse(await (await app.request(manifestPath, { headers })).json());

    for (const id of [first.id, second.id]) {
      const hash = latest.entries.find(entry => entry.id === id)?.content_hash;
      expect(hash).toEqual(expect.any(String));
      expect(hash).not.toBe(original.entries.find(entry => entry.id === id)?.content_hash);
    }
  },
);

integrationTest(
  'allows editing an unassigned tag but rejects an occupied name',
  async ({ app, user, authenticatedHeaders: headers }) => {
    const otherTag = { name: 'Travel', color_hex: '#172554' };
    const card = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [tagDraft, otherTag] });
    const tag = card.tags?.find(candidate => candidate.name === tagDraft.name);
    assert(tag != null);

    const cleared = await app.request(`${cardsPath}/${card.id}/tags`, {
      method: 'PUT',
      headers,
      body: JSON.stringify({ tags: [] }),
    });

    expect(cleared.status).toBe(200);

    const update = (name: string) => {
      return app.request(`${tagsPath}/${tag.id}`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({ name, color_hex: tag.color_hex }),
      });
    };

    const caseOnly = await update('JAPAN TRIP');
    expect(caseOnly.status).toBe(200);
    const updated = { ...tag, name: 'JAPAN TRIP' };
    expect(CardTagSchema.parse(await caseOnly.json())).toEqual(updated);
    const duplicate = await update(' travel ');
    expect(duplicate.status).toBe(400);
    expect(await duplicate.json()).toMatchObject({
      code: 'INVALID_PAYLOAD',
      context: { validations: [{ code: 'duplicate_tag_name', path: ['name'] }] },
    });
    const list = await app.request(tagsPath, { headers });
    expect(CardTagsResponseSchema.parse(await list.json()).entries).toMatchObject([updated, otherTag]);
  },
);

integrationTest(
  'validates tag updates and hides foreign tags',
  async ({ app, user, createUser, authenticatedHeaders: headers }) => {
    const card = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [tagDraft] });
    const tag = card.tags?.[0];
    assert(tag != null);
    const other = await createUser({});
    const path = `${tagsPath}/${tag.id}`;

    const update = (url: string, requestHeaders: HeadersInit, body: typeof tagDraft) => {
      return app.request(url, { method: 'PUT', headers: requestHeaders, body: JSON.stringify(body) });
    };

    const invalidFields = await update(path, headers, { name: ' ', color_hex: 'blue' });
    expect(invalidFields.status).toBe(400);
    expect((await update(`${tagsPath}/bad-id`, headers, tagDraft)).status).toBe(400);
    const anonymous = await update(path, { 'Content-Type': 'application/json' }, tagDraft);
    expect(anonymous.status).toBe(401);
    expect(await anonymous.json()).toMatchObject({ code: 'SESSION_NOT_FOUND' });

    const foreign = await update(path, sessionHeaders(other.sessionToken), tagDraft);
    const missing = await update(`${tagsPath}/${crypto.randomUUID()}`, headers, tagDraft);

    for (const response of [foreign, missing]) {
      expect(response.status).toBe(404);
      expect(await response.json()).toMatchObject({ code: 'CARD_TAG_NOT_FOUND', message: 'Tag not found' });
    }
  },
);

integrationTest('replaces only tags and rejects writes from a different account', async ({ app, user, createUser }) => {
  const owned = await createTestCard(app, user.sessionToken, { ...validCardPayload, notes: 'Keep these notes' });
  const url = `${cardsPath}/${owned.id}/tags`;
  const other = await createUser({});
  const body = JSON.stringify({ tags: [tagDraft] });

  const foreign = await app.request(url, { method: 'PUT', headers: sessionHeaders(other.sessionToken), body });
  expect(foreign.status).toBe(404);

  const headers = sessionHeaders(user.sessionToken);
  const saved = await app.request(url, { method: 'PUT', headers, body });
  expect(saved.status).toBe(200);
  const details = OwnedCardDetailsSchema.parse(await saved.json());
  expect(details.notes).toBe(owned.notes);
  expect(details.collection_id).toBe(owned.collection_id);
  expect(new Map(details.purchases.map(({ id, quantity }) => [id, quantity]))).toEqual(
    new Map(owned.purchases.map(({ id, quantity }) => [id, quantity])),
  );
  expect(details.tags).toMatchObject([tagDraft]);

  const cleared = await app.request(url, { method: 'PUT', headers, body: JSON.stringify({ tags: [] }) });
  expect(cleared.status).toBe(200);
  expect(OwnedCardDetailsSchema.parse(await cleared.json()).tags ?? []).toEqual([]);
});

integrationTest(
  'enforces 20 tag slots in PostgreSQL and reuses a slot on replacement',
  async ({ app, user, db, authenticatedHeaders: headers }) => {
    const tags = Array.from({ length: 20 }, (_, index) => ({ ...tagDraft, name: `Tag ${index + 1}` }));
    const full = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags });
    const spare = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [tagDraft] });
    const tag = spare.tags?.[0];
    assert(tag != null);
    expect(full.tags).toHaveLength(20);

    const insertAssignment = (slot: number) => {
      return db.$client.query(
        'insert into card_tag_assignment (user_id, card_id, tag_id, slot) values ($1, $2, $3, $4)',
        [user.userId, full.id, tag.id, slot],
      );
    };

    await expect(insertAssignment(21)).rejects.toMatchObject({
      code: '23514',
      constraint: 'card_tag_assignment_slot_check',
    });
    await expect(insertAssignment(1)).rejects.toMatchObject({
      code: '23505',
      constraint: 'card_tag_assignment_card_slot_idx',
    });

    const rejected = await createCardRequest(app, user.sessionToken, {
      ...validCardPayload,
      tags: [...tags, tagDraft],
    });

    expect(rejected.status).toBe(400);

    const replacement = await app.request(`${cardsPath}/${full.id}`, {
      method: 'PUT',
      headers,
      body: JSON.stringify({ ...ownershipPayload(validCardPayload), tags: [...tags.slice(1), { id: tag.id }] }),
    });

    expect(replacement.status).toBe(200);
    const updated = CardSchema.parse(await replacement.json());

    expect(new Set(updated.tags?.map(({ name }) => name))).toEqual(
      new Set([...tags.slice(1).map(({ name }) => name), tag.name]),
    );
  },
);

integrationTest(
  'creates and reuses tags, filters before pagination, and clears assignments explicitly',
  async ({ app, authenticatedHeaders: headers, user, db, createApp, storageClient }) => {
    const first = await createTestCard(app, user.sessionToken, {
      ...validCardPayload,
      tags: [tagDraft, { name: 'Travel', color_hex: '#172554' }],
    });

    const tag = first.tags?.find(candidate => candidate.name === tagDraft.name);
    expect(tag).toMatchObject(tagDraft);
    assert(tag != null);
    const second = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [{ id: tag.id }] });
    await createTestCard(app, user.sessionToken, validCardPayload);

    const observedQueries: string[] = [];

    const observedDB = drizzle({
      client: db.$client,
      relations: appRelations,
      logger: { logQuery: query => observedQueries.push(query) },
    });

    const observed = createApp({ db: observedDB, pricingClient: new StaticScrydexClient(), storageClient });
    const url = `${cardsPath}?tag_id=${tag.id}&game=one_piece`;

    const larger = await observed.request(`${url}&limit=10`, { headers });
    expect(larger.status).toBe(200);
    expect(CardsListResponseSchema.parse(await larger.json()).entries.map(entry => entry.id)).toEqual([
      second.id,
      first.id,
    ]);
    expect(observedQueries.filter(query => query.includes('from "card_tag_assignment"'))).toHaveLength(2);
    observedQueries.length = 0;

    const response = await observed.request(`${url}&limit=1`, { headers });
    const page = CardsListResponseSchema.parse(await response.json());
    expect(page.entries.map(entry => entry.id)).toEqual([second.id]);
    expect(observedQueries.filter(query => query.includes('from "card_tag_assignment"'))).toHaveLength(2);
    expect(observedQueries.some(query => query.includes('select distinct "set_name"'))).toBe(true);
    expect(observedQueries.some(query => query.includes('owned_identities'))).toBe(true);
    assert(page.next_cursor != null);

    observedQueries.length = 0;

    const after = await observed.request(`${url}&limit=1&cursor=${page.next_cursor}&include_filter_options=false`, {
      headers,
    });

    expect(after.status).toBe(200);
    const continuation = CardsListResponseSchema.parse(await after.json());
    expect(continuation.entries.map(entry => entry.id)).toEqual([first.id]);
    expect(continuation.available_set_names).toEqual([]);
    expect(continuation.available_illustrators).toEqual([]);
    expect(continuation.available_rarities).toEqual([]);
    expect(page.available_set_names.length).toBeGreaterThan(0);
    expect(observedQueries.some(query => query.includes('select distinct "set_name"'))).toBe(false);
    expect(observedQueries.some(query => query.includes('owned_identities'))).toBe(false);
    const mismatchedCursor = await app.request(`${cardsPath}?cursor=${page.next_cursor}`, { headers });
    expect(mismatchedCursor.status).toBe(400);

    const sortedURL = `${url}&sort=name_asc&limit=1`;
    const sorted = await app.request(sortedURL, { headers });
    const sortedPage = CardsListResponseSchema.parse(await sorted.json());
    assert(sortedPage.next_cursor != null);
    const sortedAfter = await app.request(`${sortedURL}&cursor=${sortedPage.next_cursor}`, { headers });
    const sortedNext = CardsListResponseSchema.parse(await sortedAfter.json());
    expect(new Set([...sortedPage.entries, ...sortedNext.entries].map(entry => entry.id))).toEqual(
      new Set([first.id, second.id]),
    );

    const unchanged = await app.request(`${cardsPath}/${first.id}`, {
      method: 'PUT',
      headers,
      body: JSON.stringify(ownershipPayload(validCardPayload)),
    });

    expect(CardSchema.parse(await unchanged.json()).tags).toEqual(first.tags);

    const cleared = await app.request(`${cardsPath}/${first.id}`, {
      method: 'PUT',
      headers,
      body: JSON.stringify({ ...ownershipPayload(validCardPayload), tags: [] }),
    });

    expect(cleared.status).toBe(200);
    expect(CardSchema.parse(await cleared.json()).tags ?? []).toEqual([]);
    const available = await app.request(`${tagsPath}?query=JAPAN&limit=1`, { headers });
    expect(CardTagsResponseSchema.parse(await available.json())).toEqual({ entries: [tag], next_cursor: null });
  },
);

integrationTest(
  'isolates tag ownership and rolls back a rejected assignment',
  async ({ app, user, createUser, authenticatedHeaders: headers }) => {
    const other = await createUser({});
    const otherHeaders = sessionHeaders(other.sessionToken);
    const card = await createTestCard(app, user.sessionToken, { ...validCardPayload, tags: [tagDraft] });
    const tag = card.tags?.[0];
    assert(tag != null);

    expect((await app.request(tagsPath)).status).toBe(401);
    const invisible = await app.request(`${cardsPath}?tag_id=${tag.id}`, { headers: otherHeaders });
    expect(CardsListResponseSchema.parse(await invisible.json()).entries).toEqual([]);

    const mixed = await createCardRequest(app, other.sessionToken, {
      ...validCardPayload,
      tags: [{ name: 'Temporary', color_hex: '#172554' }, { id: tag.id }],
    });

    expect(mixed.status).toBe(400);
    expect(await mixed.json()).toMatchObject({ code: 'INVALID_PAYLOAD' });
    const tagList = await app.request(tagsPath, { headers: otherHeaders });
    expect(CardTagsResponseSchema.parse(await tagList.json()).entries).toEqual([]);

    const invalid = await createCardRequest(app, user.sessionToken, {
      ...validCardPayload,
      tags: [{ name: 'Invalid', color_hex: '#12XZ90' }],
    });

    expect(invalid.status).toBe(400);

    const separate = await createTestCard(app, other.sessionToken, { ...validCardPayload, tags: [tagDraft] });
    expect(separate.tags?.[0]?.id).not.toBe(tag.id);
    const adminTags = await app.request(tagsPath, { headers });
    expect(CardTagsResponseSchema.parse(await adminTags.json()).entries).toEqual([tag]);
  },
);

integrationTest(
  'deduplicates concurrent normalized names and round-trips assignments through a backup',
  async ({ app, user, authenticatedHeaders: headers, createUser, db }) => {
    const [first, second] = await Promise.all([
      createTestCard(app, user.sessionToken, {
        ...validCardPayload,
        tags: [{ name: ' Café ', color_hex: '#fde68a' }],
      }),
      createTestCard(app, user.sessionToken, {
        ...validCardPayload,
        tags: [{ name: 'CAFE\u0301', color_hex: '#FDE68A' }],
      }),
    ]);

    const tag = first.tags?.[0];
    expect(tag?.color_hex).toBe('#FDE68A');
    expect(second.tags?.[0]).toEqual(tag);
    assert(tag != null);

    const conflict = await createCardRequest(app, user.sessionToken, {
      ...validCardPayload,
      tags: [{ name: 'café', color_hex: '#172554' }],
    });

    expect(conflict.status).toBe(400);

    const exported = await app.request('/app-api/collections/export', {
      method: 'POST',
      headers,
      body: '{}',
    });

    expect(exported.status).toBe(200);
    const backup = BackupSchema.parse(await exported.json());
    expect(backup.cards.map(card => card.tags)).toEqual([
      [{ name: tag.name, color_hex: tag.color_hex }],
      [{ name: tag.name, color_hex: tag.color_hex }],
    ]);

    const other = await createUser({});
    const otherHeaders = sessionHeaders(other.sessionToken);

    const restored = await app.request('/app-api/collections/import', {
      method: 'POST',
      headers: otherHeaders,
      body: JSON.stringify(backup),
    });

    expect(restored.status).toBe(200);

    const owned = await app.request(cardsPath, { headers: otherHeaders });
    const entries = CardsListResponseSchema.parse(await owned.json()).entries;
    expect(entries).toHaveLength(2);
    expect(entries[0]?.tags).toEqual(entries[1]?.tags);
    expect(entries[0]?.tags?.[0]).toMatchObject({ name: tag.name, color_hex: tag.color_hex });
    expect(entries[0]?.tags?.[0]?.id).not.toBe(tag.id);

    const tagless = { ...backup, cards: backup.cards.map(card => ({ ...card, tags: [] })) };

    const preview = await app.request('/app-api/collections/import-preview', {
      method: 'POST',
      headers: otherHeaders,
      body: JSON.stringify(tagless),
    });

    expect(preview.status).toBe(200);
    expect(await preview.json()).toMatchObject({ updated_card_count: 2 });

    const removed = await app.request('/app-api/collections/import', {
      method: 'POST',
      headers: otherHeaders,
      body: JSON.stringify(tagless),
    });

    expect(removed.status).toBe(200);
    const afterRemoval = await app.request(cardsPath, { headers: otherHeaders });
    expect(CardsListResponseSchema.parse(await afterRemoval.json()).entries.every(entry => !entry.tags?.length)).toBe(
      true,
    );

    const plan = await db.$client.query<{ 'QUERY PLAN': string }>(
      'explain select card_id from card_tag_assignment where tag_id = $1 and user_id = $2',
      [tag.id, user.userId],
    );

    expect(plan.rows.some(row => row['QUERY PLAN'].includes('card_tag_assignment_tag_user_card_idx'))).toBe(true);
  },
);
