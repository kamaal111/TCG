import assert from 'node:assert/strict';

import { eq } from 'drizzle-orm';
import { drizzle } from 'drizzle-orm/node-postgres';
import { z } from 'zod';

import { createTestCard, ownershipPayload, validCardPayload } from './utils.ts';
import { CARD_GAME_MAP } from '../../card-pricing/types.ts';
import { COLLECTION_KIND_MAP } from '../../collections/domain/kinds.ts';
import { CollectionSchema } from '../../collections/schemas/responses.ts';
import { cardPrice } from '../../db/schema/card-pricing.ts';
import { card, cardTag } from '../../db/schema/cards.ts';
import { appRelations } from '../../db/schema/index.ts';
import { PostgresOfflineCollectionRepository } from '../../persistence/postgres/offline-collection.ts';
import { sessionHeaders } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { ManifestSchema, RecordsSchema } from '../schemas/offline-collection.ts';

const path = '/app-api/cards/offline';

describe('Offline collection integration', () => {
  integrationTest(
    'invalidates browsing cache reuse when a tag changes',
    async ({ app, db, user, authenticatedHeaders }) => {
      const owned = await createTestCard(app, user.sessionToken, {
        ...validCardPayload,
        tags: [{ name: 'Japan trip', color_hex: '#FDE68A' }],
      });

      const tag = owned.tags?.[0];
      assert(tag != null);
      const first = await app.request(`${path}/manifest`, { headers: authenticatedHeaders });
      expect(first.status).toBe(200);
      const initial = ManifestSchema.parse(await first.json());
      const cachedHash = initial.entries.find(entry => entry.id === owned.id)?.content_hash;
      expect(cachedHash).toEqual(expect.any(String));

      await db.update(cardTag).set({ colorHex: '#172554' }).where(eq(cardTag.id, tag.id));

      const latest = await app.request(`${path}/manifest`, { headers: authenticatedHeaders });
      expect(latest.status).toBe(200);
      const manifest = ManifestSchema.parse(await latest.json());
      const currentHash = manifest.entries.find(entry => entry.id === owned.id)?.content_hash;
      expect(currentHash).toEqual(expect.any(String));
      expect(currentHash).not.toBe(cachedHash);

      const detail = await app.request(`/app-api/cards/${owned.id}`, { headers: authenticatedHeaders });
      expect(detail.status).toBe(200);
      expect(await detail.json()).toMatchObject({
        content_hash: currentHash,
        tags: [{ ...tag, color_hex: '#172554' }],
      });

      const records = await app.request(`${path}/records`, {
        method: 'POST',
        headers: authenticatedHeaders,
        body: JSON.stringify({ entries: manifest.entries }),
      });

      expect(records.status).toBe(200);
      expect(RecordsSchema.parse(await records.json()).cards).toMatchObject([
        { id: owned.id, tags: [{ ...tag, color_hex: '#172554' }] },
      ]);
    },
  );

  integrationTest(
    'downloads a cached alias for an unopened page and updates the incremental manifest',
    async ({ app, db, user, authenticatedHeaders, pricingClient }) => {
      const printing = {
        game: CARD_GAME_MAP.POKEMON,
        name: 'ダーテング',
        cardNumber: '072/071',
        pricingSource: 'scrydex_static',
        pricingCardId: 'sv5m_ja-72',
      } as const;

      const [owned] = await db
        .insert(card)
        .values({ ...printing, userId: user.userId, setName: 'Cyber Judge' })
        .returning();

      const [price] = await db
        .insert(cardPrice)
        .values({ ...printing, prices: {}, pricedOn: '2026-01-01' })
        .returning();

      assert(owned != null && price != null);

      const search = vi.spyOn(pricingClient, 'searchCards');
      const lookup = vi.spyOn(pricingClient, 'getCardById');
      const first = await app.request(`${path}/manifest`, { headers: authenticatedHeaders });

      expect(first.status).toBe(200);
      const initial = ManifestSchema.parse(await first.json());
      const previousETag = z.string().parse(first.headers.get('ETag'));

      await db
        .update(cardPrice)
        .set({ raw: { translation: { en: { name: 'Shiftry' } } } })
        .where(eq(cardPrice.id, price.id));
      const headers = new Headers(authenticatedHeaders);

      headers.set('If-None-Match', previousETag);
      const latest = await app.request(`${path}/manifest`, { headers });

      expect(latest.status).toBe(200);
      expect(latest.headers.get('ETag')).not.toBe(previousETag);
      const manifest = ManifestSchema.parse(await latest.json());

      expect(manifest.entries).not.toEqual(initial.entries);

      const records = await app.request(`${path}/records`, {
        method: 'POST',
        headers: authenticatedHeaders,
        body: JSON.stringify({ entries: manifest.entries }),
      });

      expect(records.status).toBe(200);
      expect(RecordsSchema.parse(await records.json()).cards).toMatchObject([
        { id: owned.id, name: 'ダーテング', english_search_alias: 'Shiftry' },
      ]);
      expect(await db.query.cardMetadata.findMany()).toEqual([]);
      expect(search).not.toHaveBeenCalled();
      expect(lookup).not.toHaveBeenCalled();
    },
  );

  integrationTest(
    'checks unchanged collections without a response body or provider requests',
    async ({ app, user, authenticatedHeaders, pricingClient }) => {
      const owned = await createTestCard(app, user.sessionToken, {
        ...validCardPayload,
        name: 'One Piece Card',
        card_number: 'OP14-069',
      });

      const search = vi.spyOn(pricingClient, 'searchCards');
      const lookup = vi.spyOn(pricingClient, 'getCardById');

      const first = await app.request(`${path}/manifest`, { headers: authenticatedHeaders });

      expect(first.status).toBe(200);
      const manifest = ManifestSchema.parse(await first.json());
      expect(manifest.entries).toContainEqual(
        expect.objectContaining({ kind: 'card', id: owned.id, hash: expect.any(String) }),
      );
      const detail = await app.request(`/app-api/cards/${owned.id}`, { headers: authenticatedHeaders });
      expect(detail.status).toBe(200);
      const detailHash = z.object({ content_hash: z.hash('sha256') }).parse(await detail.json()).content_hash;
      expect(manifest.entries.find(entry => entry.id === owned.id)?.content_hash).toBe(detailHash);
      const etag = z.string().parse(first.headers.get('ETag'));
      const conditionalHeaders = new Headers(authenticatedHeaders);
      conditionalHeaders.set('If-None-Match', etag);

      const unchanged = await app.request(`${path}/manifest`, { headers: conditionalHeaders });

      expect(unchanged.status).toBe(304);
      expect(await unchanged.text()).toBe('');
      expect(search).not.toHaveBeenCalled();
      expect(lookup).not.toHaveBeenCalled();

      const records = await app.request(`${path}/records`, {
        method: 'POST',
        headers: authenticatedHeaders,
        body: JSON.stringify({ entries: manifest.entries }),
      });

      expect(records.status).toBe(200);

      const payload = RecordsSchema.parse(await records.json());

      expect(payload.cards).toMatchObject([
        {
          id: owned.id,
          price: {
            priced_card: {
              image_url: expect.any(String),
              priced_on: expect.any(String),
              display: { priced_on_text: expect.any(String), fetched_at_text: expect.any(String) },
            },
            valuation: { amount: 38.7518, amount_text: '$38.75', currency: 'USD', estimated: true },
          },
        },
      ]);
      const localizedHeaders = new Headers(conditionalHeaders);
      localizedHeaders.set('Accept-Language', 'nl-NL');
      const localizedManifest = await app.request(`${path}/manifest`, { headers: localizedHeaders });

      expect(localizedManifest.status).toBe(200);
      expect(localizedManifest.headers.get('Vary')).toContain('Accept-Language');
      expect(localizedManifest.headers.get('ETag')).not.toBe(etag);
      const localized = ManifestSchema.parse(await localizedManifest.json());
      expect(localized.entries.find(entry => entry.id === owned.id)?.content_hash).toBe(detailHash);

      const localizedRecords = await app.request(`${path}/records`, {
        method: 'POST',
        headers: localizedHeaders,
        body: JSON.stringify({ entries: localized.entries }),
      });

      expect(localizedRecords.status).toBe(200);
      expect(RecordsSchema.parse(await localizedRecords.json()).cards).toMatchObject([
        { id: owned.id, price: { valuation: { amount: 38.7518, amount_text: 'US$ 38,75' } } },
      ]);
      expect(search).not.toHaveBeenCalled();
      expect(lookup).not.toHaveBeenCalled();
    },
  );

  integrationTest(
    'scopes records to the caller and rejects deleted or superseded entries',
    async ({ app, user, authenticatedHeaders, createUser }) => {
      const edited = await createTestCard(app, user.sessionToken, validCardPayload);
      const deleted = await createTestCard(app, user.sessionToken, { ...validCardPayload, card_number: 'OP01-004' });
      const first = await app.request(`${path}/manifest`, { headers: authenticatedHeaders });
      expect(first.status).toBe(200);
      const initial = ManifestSchema.parse(await first.json());
      const other = await createUser({});

      const foreign = await app.request(`${path}/records`, {
        method: 'POST',
        headers: sessionHeaders(other.sessionToken),
        body: JSON.stringify({ entries: initial.entries }),
      });

      expect(foreign.status).toBe(409);

      const edit = await app.request(`/app-api/cards/${edited.id}`, {
        method: 'PUT',
        headers: authenticatedHeaders,
        body: JSON.stringify({ ...ownershipPayload(validCardPayload), notes: 'Offline update' }),
      });

      expect(edit.status).toBe(200);

      const deletion = await app.request('/app-api/cards', {
        method: 'DELETE',
        headers: authenticatedHeaders,
        body: JSON.stringify({ card_ids: [deleted.id] }),
      });

      expect(deletion.status).toBe(200);

      const second = await app.request(`${path}/manifest`, { headers: authenticatedHeaders });
      expect(second.status).toBe(200);
      const changed = ManifestSchema.parse(await second.json());

      expect(changed.entries.filter(entry => entry.kind === 'card').map(entry => entry.id)).toEqual([edited.id]);
      expect(changed.entries.find(entry => entry.id === edited.id)?.content_hash).not.toBe(
        initial.entries.find(entry => entry.id === edited.id)?.content_hash,
      );

      const stale = await app.request(`${path}/records`, {
        method: 'POST',
        headers: authenticatedHeaders,
        body: JSON.stringify({ entries: initial.entries }),
      });

      expect(stale.status).toBe(409);
    },
  );

  integrationTest(
    'sends a changed binder layout with its slots and empty pages',
    async ({ app, user, authenticatedHeaders: headers }) => {
      const created = await app.request('/app-api/collections', {
        method: 'POST',
        headers,
        body: JSON.stringify({ name: 'Trip binder', kind: COLLECTION_KIND_MAP.REGULAR }),
      });

      expect(created.status).toBe(201);
      const binder = CollectionSchema.parse(await created.json());
      const owned = await createTestCard(app, user.sessionToken, { ...validCardPayload, collection_id: binder.id });
      const collectionPath = `/app-api/collections/${binder.id}`;
      const latest = await app.request(collectionPath, { headers });
      expect(latest.status).toBe(200);
      const { revision } = CollectionSchema.parse(await latest.json());

      const first = await app.request(`${path}/manifest`, { headers });
      expect(first.status).toBe(200);
      const initial = ManifestSchema.parse(await first.json());

      const pages = [
        { id: '00000000-0000-4000-8000-000000000001', slots: [{ row: 2, column: 1, card_id: owned.id, quantity: 2 }] },
        { id: '00000000-0000-4000-8000-000000000002', slots: [] },
      ];

      const layout = await app.request(`${collectionPath}/layout`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({ revision, columns: 1, rows: 2, pages }),
      });

      expect(layout.status).toBe(200);

      const updated = await app.request(`${path}/manifest`, { headers });
      expect(updated.status).toBe(200);
      const manifest = ManifestSchema.parse(await updated.json());
      const entries = manifest.entries.filter(entry => entry.id === binder.id);
      expect(entries).toHaveLength(1);
      expect(entries).not.toEqual(initial.entries.filter(entry => entry.id === binder.id));

      const records = await app.request(`${path}/records`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ entries }),
      });

      expect(records.status).toBe(200);
      expect(await records.json()).toMatchObject({ cards: [], collections: [{ id: binder.id, pages }] });
    },
  );

  integrationTest(
    'reads a full snapshot in two selects and a card-only batch in one statement',
    async ({ app, db, user }) => {
      const owned = await createTestCard(app, user.sessionToken, {
        ...validCardPayload,
        tags: [{ name: 'Japan trip', color_hex: '#FDE68A' }],
      });

      const logQuery = vi.fn<(query: string, parameters: unknown[]) => void>();
      const loggedDB = drizzle({ client: db.$client, relations: appRelations, logger: { logQuery } });
      const repository = new PostgresOfflineCollectionRepository(loggedDB, { requireUserId: () => user.userId });

      const snapshot = await repository.read(undefined);

      expect(snapshot.cards.map(({ owned }) => owned.id)).toContain(owned.id);
      expect(logQuery.mock.calls.filter(([query]) => query.startsWith('select'))).toHaveLength(2);
      logQuery.mockClear();

      const batch = await repository.read({ cards: [owned.id], collections: [] });

      expect(batch.cards.map(({ owned }) => owned.id)).toEqual([owned.id]);
      expect(batch.cards[0]?.owned.tags).toEqual(owned.tags);
      expect(batch.collections).toEqual([]);
      expect(logQuery).toHaveBeenCalledTimes(1);
    },
  );
});
