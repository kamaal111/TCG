import assert from 'node:assert/strict';
import crypto from 'node:crypto';

import { createTestCollection, readCollection, saveLayout } from './utils.ts';
import { printingKey } from '../../card-pricing/utils/printing-key.ts';
import { createTestCard, seedCatalogPrinting, validCardPayload } from '../../cards/tests/utils.ts';
import { sessionHeaders } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';
import { COLLECTION_KIND_MAP } from '../domain/kinds.ts';
import { BackupSchema, BinderPageCardsSchema, CollectionReadSchema } from '../schemas/responses.ts';

integrationTest(
  'fills display references and one regular home, then clears only waiting Wishlist slots',
  async ({ app, db, user, createUser, authenticatedHeaders: headers }) => {
    const printing = await seedCatalogPrinting(db, validCardPayload, 'scrydex_static');
    const key = printingKey(printing);

    const wishlist = await app.request('/app-api/wishlist', {
      method: 'POST',
      headers,
      body: JSON.stringify({ priced_card_id: printing.id }),
    });

    expect(wishlist.status).toBe(204);

    const waiting = { row: 1, column: 1, quantity: 0, wishlist_printing_key: key, label: 'Centerpiece' };
    const home = await createTestCollection(app, headers, { name: 'Favorites', kind: COLLECTION_KIND_MAP.REGULAR });

    const first = await saveLayout(app, headers, home.id, {
      revision: home.revision,
      columns: 1,
      rows: 1,
      pages: [{ id: crypto.randomUUID(), slots: [waiting] }],
    });

    const second = await createTestCollection(app, headers, { name: 'Later', kind: COLLECTION_KIND_MAP.REGULAR });

    const later = await saveLayout(app, headers, second.id, {
      revision: second.revision,
      columns: 1,
      rows: 1,
      pages: [{ id: crypto.randomUUID(), slots: [waiting] }],
    });

    const display = await createTestCollection(app, headers, {
      kind: COLLECTION_KIND_MAP.DISPLAY,
      name: 'Diamond',
      layout: {
        columns: 2,
        rows: 3,
        pages: [
          {
            id: crypto.randomUUID(),
            slots: [
              { ...waiting, column: 2 },
              { row: 2, column: 3, quantity: 0 },
            ],
          },
        ],
      },
    });

    const secondDisplay = await createTestCollection(app, headers, {
      kind: COLLECTION_KIND_MAP.DISPLAY,
      name: 'Highlights',
      layout: { columns: 1, rows: 1, pages: [{ id: crypto.randomUUID(), slots: [waiting] }] },
    });

    const page = display.pages[0];
    assert(page);
    const pageURL = `/app-api/collections/${display.id}/pages/${page.id}`;
    const before = BinderPageCardsSchema.parse(await (await app.request(pageURL, { headers })).json());
    expect(before.wishlist).toMatchObject([{ key, name: printing.name }]);
    const directory = await app.request(`/app-api/collections/${display.id}?include_layout=false`, { headers });
    expect(directory.status).toBe(200);
    const initial = CollectionReadSchema.parse(await directory.json());
    expect(initial.pages).toEqual([{ id: page.id, slots: [] }]);
    expect(initial.initial_page).toEqual(before);

    const owned = await createTestCard(app, user.sessionToken, { ...validCardPayload, priced_card_id: printing.id });
    expect(owned.collection_id).toBe(home.id);
    expect((await readCollection(app, headers, first.id)).pages).toMatchObject([
      {
        slots: [{ id: first.pages[0]?.slots[0]?.id, card_id: owned.id, quantity: 3 }],
      },
    ]);
    expect((await readCollection(app, headers, later.id)).pages).toMatchObject([{ slots: [waiting] }]);
    const after = BinderPageCardsSchema.parse(await (await app.request(pageURL, { headers })).json());
    expect(after).toMatchObject({
      cards: [{ id: owned.id }],
      slots: [{ card_id: owned.id, quantity: 0 }, { quantity: 0 }],
      wishlist: [],
    });

    expect((await readCollection(app, headers, secondDisplay.id)).pages[0]?.slots[0]?.card_id).toBe(owned.id);

    const other = await createUser({});

    const foreign = await app.request(`${pageURL}/slot`, {
      method: 'PUT',
      headers: sessionHeaders(other.sessionToken),
      body: JSON.stringify({ revision: display.revision, slot: waiting }),
    });

    expect(foreign.status).toBe(404);

    const backup = await app.request('/app-api/collections/export', {
      method: 'POST',
      headers,
      body: JSON.stringify({ collection_ids: [display.id, later.id] }),
    });

    const data = BackupSchema.parse(await backup.json());
    expect(data.collections).toEqual(
      expect.arrayContaining([expect.objectContaining({ id: home.id, dependency_only: true })]),
    );
    expect(data.wishlist?.map(item => item.printing_key)).toEqual([key]);

    const restore = await app.request('/app-api/collections/import', {
      method: 'POST',
      headers: sessionHeaders(other.sessionToken),
      body: JSON.stringify(data),
    });

    expect(restore.status).toBe(200);

    const removed = await app.request(`/app-api/wishlist/${key}`, { method: 'DELETE', headers });
    expect(removed.status).toBe(204);
    const cleared = await readCollection(app, headers, later.id);
    expect(cleared.pages[0]?.slots[0]).toMatchObject({
      id: later.pages[0]?.slots[0]?.id,
      label: waiting.label,
      quantity: 0,
    });
    expect(cleared.pages[0]?.slots[0]?.wishlist_printing_key).toBeUndefined();
    const laterPage = later.pages[0];
    assert(laterPage);

    const stale = await app.request(`/app-api/collections/${later.id}/pages/${laterPage.id}/slot`, {
      method: 'PUT',
      headers,
      body: JSON.stringify({ revision: later.revision, slot: waiting }),
    });

    expect(stale.status).toBe(409);
    expect((await readCollection(app, headers, display.id)).pages[0]?.slots[0]?.card_id).toBe(owned.id);
  },
);

integrationTest(
  'loads one indexed page in a binder with 20,000 slots',
  async ({ app, db, user, authenticatedHeaders: headers }) => {
    const collection = await createTestCollection(app, headers, {
      name: 'Large binder',
      kind: COLLECTION_KIND_MAP.REGULAR,
    });

    const result = await db.$client.query<{ id: string }>(
      `
    WITH pages AS (
      INSERT INTO binder_page (id, collection_id, position)
      SELECT gen_random_uuid(), $1::uuid, position FROM generate_series(0, 999) AS position
      RETURNING id, position
    ), slots AS (
      INSERT INTO collection_slot (page_id, "row", "column", label)
      SELECT id, 1, column_number, 'Planned' FROM pages CROSS JOIN generate_series(1, 20) AS column_number
    )
    SELECT id FROM pages WHERE position = 500
  `,
      [collection.id],
    );

    const page = result.rows[0];
    assert(page);
    await db.$client.query('ANALYZE collection_slot');

    const directory = await app.request(`/app-api/collections/${collection.id}?include_layout=false`, { headers });
    expect(directory.status).toBe(200);
    expect(CollectionReadSchema.parse(await directory.json()).initial_page).toBeUndefined();

    const response = await app.request(`/app-api/collections/${collection.id}/pages/${page.id}`, { headers });
    expect(response.status).toBe(200);
    const payload = BinderPageCardsSchema.parse(await response.json());
    expect(payload.slots).toHaveLength(20);
    expect(payload.cards).toEqual([]);

    const plan = await db.$client.query<{ 'QUERY PLAN': string }>(
      'EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM collection_slot WHERE page_id = $1 ORDER BY "row", "column"',
      [page.id],
    );

    expect(plan.rows.some(row => row['QUERY PLAN'].includes('collection_slot_position_idx'))).toBe(true);

    const wishlistPlan = await db.$client.query<{ 'QUERY PLAN': string }>(
      'EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM collection_slot WHERE wishlist_user_id = $1 AND wishlist_printing_key = $2 ORDER BY planned_at, id',
      [user.userId, 'a'.repeat(64)],
    );

    expect(wishlistPlan.rows.some(row => row['QUERY PLAN'].includes('collection_slot_wishlist_idx'))).toBe(true);
  },
);

integrationTest(
  'routes new CSV cards into waiting slots and honors an explicit home on Add Card',
  async ({ app, db, authenticatedHeaders: headers }) => {
    const printing = await seedCatalogPrinting(db, validCardPayload, 'scrydex_static');
    const key = printingKey(printing);

    const saveWish = await app.request('/app-api/wishlist', {
      method: 'POST',
      headers,
      body: JSON.stringify({ priced_card_id: printing.id }),
    });

    expect(saveWish.status).toBe(204);

    const waiting = { row: 1, column: 1, quantity: 0, wishlist_printing_key: key };

    const plan = async (name: string) => {
      const regular = await createTestCollection(app, headers, { name, kind: COLLECTION_KIND_MAP.REGULAR });

      return saveLayout(app, headers, regular.id, {
        revision: regular.revision,
        columns: 1,
        rows: 1,
        pages: [{ id: crypto.randomUUID(), slots: [waiting] }],
      });
    };

    const csvHome = await plan('CSV home');

    const display = await createTestCollection(app, headers, {
      name: 'Highlights',
      kind: COLLECTION_KIND_MAP.DISPLAY,
      layout: { columns: 1, rows: 1, pages: [{ id: crypto.randomUUID(), slots: [waiting] }] },
    });

    const csv = {
      cards: [
        {
          id: crypto.randomUUID(),
          priced_card_id: printing.id,
          created_at: '2026-07-20T10:30:00.000Z',
          updated_at: '2026-07-20T10:30:00.000Z',
          purchases: [
            {
              id: crypto.randomUUID(),
              condition: 'near_mint',
              quantity: 1,
              currency: null,
              purchase_price: null,
              automatic_price_date: null,
            },
          ],
        },
      ],
    };

    const importCSV = () => {
      return app.request('/app-api/cards/import', { method: 'POST', headers, body: JSON.stringify(csv) });
    };

    expect(await (await importCSV()).json()).toMatchObject({ imported_count: 1 });
    const home = await readCollection(app, headers, csvHome.id);
    const slot = home.pages[0]?.slots[0];
    assert(slot?.card_id);
    expect((await readCollection(app, headers, display.id)).pages[0]?.slots[0]?.card_id).toBe(slot.card_id);
    expect(await (await importCSV()).json()).toMatchObject({ imported_count: 0, skipped_count: 1 });

    const first = await plan('Older wish');
    const explicit = await plan('Explicit wish');

    const adding = await app.request('/app-api/cards', {
      method: 'POST',
      headers,
      body: JSON.stringify({
        priced_card_id: printing.id,
        collection_id: explicit.id,
        automatic_placement: false,
        purchases: [{ condition: 'near_mint', quantity: 1, currency: null, purchase_price: null }],
      }),
    });

    expect(adding.status).toBe(201);
    expect(await adding.json()).toMatchObject({ collection_id: explicit.id });
    expect((await readCollection(app, headers, first.id)).pages[0]?.slots[0]?.wishlist_printing_key).toBe(key);
    expect((await readCollection(app, headers, explicit.id)).pages[0]?.slots[0]?.wishlist_printing_key).toBeUndefined();
  },
);
