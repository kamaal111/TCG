import { seedExchangeRate } from './utils.ts';
import { SEARCH_PRICING_ROUTE_PATH } from '../../card-pricing/http/routes/search-pricing.ts';
import { PricingSearchResponseSchema } from '../../card-pricing/schemas/responses.ts';
import { LIST_CARDS_ROUTE_PATH } from '../../cards/http/routes/list-cards.ts';
import { CardWithPriceSchema } from '../../cards/schemas/responses.ts';
import { createCardRequest, validCardPayload } from '../../cards/tests/utils.ts';
import { sessionHeaders, setPreferredCurrency } from '../../tests/auth.ts';
import { integrationTest } from '../../tests/fixtures.ts';

integrationTest(
  'shared market caches return separate account display currencies and reflect saved preference changes',
  async ({ app, db, pricingClient, getLogsForRequestId, createUser, authenticatedHeaders }) => {
    const second = await createUser({});
    await seedExchangeRate(db, {});
    await setPreferredCurrency(app, authenticatedHeaders, 'EUR');
    await setPreferredCurrency(app, sessionHeaders(second.sessionToken), 'JPY');
    const provider = vi.spyOn(pricingClient, 'searchCards');
    const path = `${SEARCH_PRICING_ROUTE_PATH}?search_by=card&game=pokemon&query=Giratina`;
    const eurResponse = await app.request(path, { headers: authenticatedHeaders });
    const eur = PricingSearchResponseSchema.parse(await eurResponse.json()).entries[0];
    assert(eur?.headline != null);
    expect(eur.display?.headline?.currency).toBe('EUR');
    expect(eur.display?.headline?.amount).toBeCloseTo(eur.headline.amount / 1.25, 6);
    const jpyResponse = await app.request(path, { headers: sessionHeaders(second.sessionToken) });
    const jpy = PricingSearchResponseSchema.parse(await jpyResponse.json()).entries[0];
    assert(jpy?.headline != null);
    expect(jpy.display?.headline?.currency).toBe('JPY');
    expect(jpy.display?.headline?.amount).toBeCloseTo(jpy.headline.amount * 120, 6);
    expect(jpy.headline).toEqual(eur.headline);
    expect(provider).toHaveBeenCalledTimes(1);
    await setPreferredCurrency(app, authenticatedHeaders, 'JPY');
    const changedResponse = await app.request(path, { headers: authenticatedHeaders });
    const changed = PricingSearchResponseSchema.parse(await changedResponse.json()).entries[0];
    expect(changed?.display).toEqual(jpy.display);
    expect(provider).toHaveBeenCalledTimes(1);
    expect(getLogsForRequestId(String(changedResponse.headers.get('tcg-request-id')))).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ event: 'forex.display.completed', target_currency: 'JPY', fallback_count: 0 }),
      ]),
    );
  },
);

integrationTest(
  'formats the same cached headline for the requested locale and falls back for unusable language ranges',
  async ({ app, db, pricingClient, authenticatedHeaders }) => {
    await seedExchangeRate(db, {});
    await setPreferredCurrency(app, authenticatedHeaders, 'EUR');
    const provider = vi.spyOn(pricingClient, 'searchCards');
    const path = `${SEARCH_PRICING_ROUTE_PATH}?search_by=card&game=pokemon&query=Giratina`;

    const english = await app.request(path, { headers: authenticatedHeaders });
    expect(english.status).toBe(200);
    expect(english.headers.get('Vary')).toContain('Accept-Language');
    expect(english.headers.get('Vary')).toContain('TCG-Time-Zone');
    const original = PricingSearchResponseSchema.parse(await english.json());
    expect(original.entries[0]?.display?.headline_text).toBe('€117.35');

    const headers = new Headers(authenticatedHeaders);
    headers.set('Accept-Language', 'de-DE;q=0.4,nl-NL;q=0.9');
    headers.set('TCG-Time-Zone', 'Europe/Amsterdam');
    const dutch = await app.request(path, { headers });
    expect(dutch.status).toBe(200);
    expect(dutch.headers.get('Vary')).toContain('Accept-Language');
    const localized = PricingSearchResponseSchema.parse(await dutch.json()).entries[0];
    expect(localized?.headline).toEqual(original.entries[0]?.headline);
    expect(localized?.priced_on).toBe(original.entries[0]?.priced_on);
    expect(localized?.fetched_at).toBe(original.entries[0]?.fetched_at);
    expect(localized?.display).toMatchObject({
      headline: { amount: 117.352, amount_text: '€ 117,35', currency: 'EUR' },
      headline_text: '€ 117,35',
      market: { low_text: '€ 117,35' },
    });
    expect(localized?.display?.fetched_at_text).not.toBe(original.entries[0]?.display?.fetched_at_text);

    headers.set('Accept-Language', 'en-US');
    const timeZoneResponse = await app.request(path, { headers });
    expect(timeZoneResponse.status).toBe(200);
    const inAmsterdam = PricingSearchResponseSchema.parse(await timeZoneResponse.json()).entries[0];
    expect(inAmsterdam?.display?.headline_text).toBe(original.entries[0]?.display?.headline_text);
    expect(inAmsterdam?.display?.priced_on_text).toBe(original.entries[0]?.display?.priced_on_text);
    expect(inAmsterdam?.display?.fetched_at_text).not.toBe(original.entries[0]?.display?.fetched_at_text);

    headers.set('Accept-Language', 'nl_NL,en-GB;q=invalid,zz-ZZ,*;q=0.4,de-DE;q=0');
    headers.set('TCG-Time-Zone', 'Invalid/TimeZone');
    const fallback = await app.request(path, { headers });
    expect(fallback.status).toBe(200);
    expect(PricingSearchResponseSchema.parse(await fallback.json())).toEqual(original);
    expect(provider).toHaveBeenCalledTimes(1);
  },
);

integrationTest(
  'purchase display conversion preserves travel costs for editing and export',
  async ({ app, db, user, authenticatedHeaders: headers }) => {
    await setPreferredCurrency(app, headers, 'EUR');
    await seedExchangeRate(db, {});

    const response = await createCardRequest(app, user.sessionToken, {
      ...validCardPayload,
      purchases: [{ condition: 'near_mint', quantity: 2, purchase_price: '1500', currency: 'JPY' }],
    });

    expect(response.status).toBe(201);
    const created = CardWithPriceSchema.parse(await response.json());
    expect(created.purchases[0]).toMatchObject({
      purchase_price: '1500.000000',
      currency: 'JPY',
      display_price: { amount: '10.000000', amount_text: '€10.00', currency: 'EUR', conversion_unavailable: false },
    });
    const saved = await db.query.cardPurchaseBatch.findFirst({ where: { cardId: created.id } });
    expect(saved).toMatchObject({ purchasePrice: '1500.000000', currency: 'JPY' });
    const exported = await app.request(`${LIST_CARDS_ROUTE_PATH}/export`, { headers });
    expect(await exported.json()).toMatchObject({
      entries: [
        expect.objectContaining({
          purchases: [expect.objectContaining({ purchase_price: '1500.000000', currency: 'JPY' })],
        }),
      ],
    });
  },
);

integrationTest(
  'missing rates retain source prices and log display fallbacks',
  async ({ app, getLogsForRequestId, authenticatedHeaders: headers }) => {
    await setPreferredCurrency(app, headers, 'EUR');

    const response = await app.request(`${SEARCH_PRICING_ROUTE_PATH}?search_by=card&game=pokemon&query=Giratina`, {
      headers,
    });

    expect(response.status).toBe(200);
    const card = PricingSearchResponseSchema.parse(await response.json()).entries[0];
    assert(card?.headline != null);
    expect(card.display).toMatchObject({
      preferred_currency: 'EUR',
      conversion_unavailable: true,
      headline: card.headline,
    });
    expect(getLogsForRequestId(String(response.headers.get('tcg-request-id')))).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          event: 'forex.display.completed',
          target_currency: 'EUR',
          fallback_count: 1,
          level: 40,
        }),
      ]),
    );
  },
);
