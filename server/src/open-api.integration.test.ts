import { MIME_TYPES } from '@tcg/http/mime';
import { OPENAPI_JSON_SPEC_PATH, OPENAPI_YAML_SPEC_PATH } from '@tcg/http/open-api';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';
import type { Hono } from 'hono';
import * as yaml from 'js-yaml';
import { z } from 'zod';

import { SIGN_UP_ROUTE_PATH } from './auth/constants.ts';
import { ownershipPayload, postCard, validCardPayload } from './cards/tests/utils.ts';
import { MAX_BINDER_DIMENSION } from './collections/constants.ts';
import { DEFAULT_COLLECTION_POLICY } from './config.ts';
import { APP_API_ROUTE_NAME } from './constants/common.ts';
import type { HonoEnvironment } from './context.ts';
import { CURRENCY_CODES } from './forex/currencies.ts';
import { sessionHeaders } from './tests/auth.ts';
import { expectValidationIssueForFields } from './tests/auth.ts';
import { integrationTest } from './tests/fixtures.ts';
import { PopulatedExampleSchema } from './tests/openapi-examples.ts';
import { WISHLIST_ROUTE_NAME } from './wishlist/constants.ts';

const SpecificationDocumentSchema = z
  .object({
    openapi: z.string(),
    paths: z.record(z.string(), z.record(z.string(), z.json())),
    components: z.object({ schemas: z.record(z.string(), z.record(z.string(), z.json())) }).loose(),
  })
  .loose();

type SpecificationDocument = z.infer<typeof SpecificationDocumentSchema>;

describe('OpenAPI specification integration', () => {
  integrationTest(
    'documents every named component with a populated example when it has response data',
    async ({ app }) => {
      const { components } = await readSpecification(app);
      const schemas = Object.entries(components.schemas);

      const undocumented = schemas.filter(
        ([, schema]) => !z.string().trim().nonempty().safeParse(schema.description).success,
      );

      const invalidExamples = schemas.filter(([name, schema]) => {
        if (name === 'SignOutResponse') {
          return !z.strictObject({}).safeParse(schema.properties).success || schema.example !== undefined;
        }

        return !PopulatedExampleSchema.safeParse(schema.example).success;
      });

      expect(undocumented.map(([name]) => name)).toEqual([]);
      expect(invalidExamples.map(([name]) => name)).toEqual([]);
    },
  );

  integrationTest('shares currency definitions across purchase and import schemas', async ({ app }) => {
    const document = await readSpecification(app);

    expect(document.components.schemas.Currency).toMatchObject({ type: 'string', enum: [...CURRENCY_CODES] });
    expect(document.components.schemas.NullableCurrency).toMatchObject({
      type: ['null', 'string'],
      enum: [...CURRENCY_CODES, null],
    });
    expect(document.components.schemas.NullableCurrency).not.toHaveProperty('default');
    expect(document.components.schemas.CardPurchase).toMatchObject({
      properties: { currency: { $ref: '#/components/schemas/NullableCurrency' } },
    });
    expect(document.components.schemas.CardPurchaseInput).toMatchObject({
      properties: { currency: { $ref: '#/components/schemas/NullableCurrency' } },
    });
    expect(document.components.schemas.ImportCard).toMatchObject({
      properties: {
        notes: { type: ['null', 'string'], maxLength: 2000 },
        purchases: { items: { $ref: '#/components/schemas/ImportedCardPurchase' } },
      },
    });
    expect(document.components.schemas.ImportedCardPurchase).toMatchObject({
      properties: { currency: { $ref: '#/components/schemas/NullableCurrency', default: null } },
    });
  });

  integrationTest('downloads a specification with a valid JSON document shape', async ({ app }) => {
    const response = await sendSpecRequest(app, OPENAPI_JSON_SPEC_PATH);

    expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
    expect(response.headers.get('content-type')).toContain(MIME_TYPES.JSON);
    expectSpecificationDocument(await response.json());
  });

  integrationTest('downloads a specification with a valid YAML document shape', async ({ app }) => {
    const response = await sendSpecRequest(app, OPENAPI_YAML_SPEC_PATH);

    expect(response.status).toBe(CONTENTFUL_STATUS_CODES.OK);
    expect(response.headers.get('content-type')).toContain(MIME_TYPES.YAML);
    expectSpecificationDocument(SpecificationDocumentSchema.parse(yaml.load(await response.text())));
  });

  integrationTest('agrees between the JSON and YAML documents', async ({ app }) => {
    const jsonDocument = await readSpecification(app);
    const yamlResponse = await sendSpecRequest(app, OPENAPI_YAML_SPEC_PATH);

    expect(yaml.load(await yamlResponse.text())).toEqual(jsonDocument);
  });

  integrationTest('rejects an invalid auth payload with the same envelope cards routes use', async ({ app, user }) => {
    const authResponse = await app.request(SIGN_UP_ROUTE_PATH, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'not-an-email', password: 'password123', name: 'Test User' }),
    });

    const cardsResponse = await postCard(
      app,
      sessionHeaders(user.sessionToken),
      JSON.stringify(ownershipPayload(validCardPayload)),
    );

    await expectValidationIssueForFields(authResponse, ['email']);
    await expectValidationIssueForFields(cardsResponse, ['priced_card_id']);
  });

  integrationTest('describes both the auth routes and the standard-schema routes', async ({ app }) => {
    const document = await readSpecification(app);

    expect(Object.keys(document.paths)).toEqual([
      '/app-api/auth/sign-up/email',
      '/app-api/auth/sign-in/email',
      '/app-api/auth/sign-out',
      '/app-api/auth/session',
      '/app-api/auth/token',
      '/app-api/auth/preferences',
      '/app-api/auth/send-verification-email',
      '/app-api/forex/latest',
      '/app-api/images/{imageKey}',
      '/app-api/cards/export',
      '/app-api/cards/import',
      '/app-api/cards',
      '/app-api/cards/tags',
      '/app-api/cards/tags/{tagId}',
      '/app-api/cards/{cardId}',
      '/app-api/cards/{cardId}/tags',
      '/app-api/cards/offline/manifest',
      '/app-api/cards/offline/records',
      '/app-api/cards/offline/prepare',
      '/app-api/cards/prices',
      '/app-api/collections/import-preview',
      '/app-api/collections',
      '/app-api/collections/export',
      '/app-api/collections/import',
      '/app-api/collections/{collectionId}',
      '/app-api/collections/{collectionId}/layout',
      '/app-api/collections/{collectionId}/pages/{pageId}/slot',
      '/app-api/collections/{collectionId}/pages/{pageId}',
      '/app-api/pricing/search',
      '/app-api/sets',
      '/app-api/sets/{game}/{set_id}/cards',
      '/app-api/sets/{game}/{set_id}/cards/{number}',
      '/app-api/wishlist',
      '/app-api/wishlist/{printingKey}',
    ]);
    expect(document.paths['/app-api/collections/{collectionId}']?.get).toMatchObject({
      responses: {
        200: { content: { [MIME_TYPES.JSON]: { schema: { $ref: '#/components/schemas/CollectionRead' } } } },
      },
    });
  });

  integrationTest('documents one deletion operation with an array request', async ({ app }) => {
    const document = await readSpecification(app);
    expect(document.paths['/app-api/cards']?.delete).toMatchObject({
      requestBody: { content: { [MIME_TYPES.JSON]: { schema: { $ref: '#/components/schemas/DeleteCards' } } } },
      responses: {
        200: { content: { [MIME_TYPES.JSON]: { schema: { $ref: '#/components/schemas/DeleteCardsResponse' } } } },
      },
    });
    expect(document.paths['/app-api/cards/{cardId}']?.delete).toBeUndefined();
    expect(document.paths['/app-api/cards/bulk-delete']).toBeUndefined();
    expect(document.components.schemas.DeleteCardResponse).toBeUndefined();
  });

  integrationTest('names the components the standard-schema routes refer to', async ({ app }) => {
    const document = await readSpecification(app);

    expect(Object.keys(document.components.schemas)).toEqual(
      expect.arrayContaining([
        'Card',
        'CardWithPrice',
        'CreateCard',
        'UpdateCard',
        'DeleteCards',
        'DeleteCardsResponse',
        'PricedCard',
        'PricingSearchResponse',
      ]),
    );
    expect(document.paths['/app-api/cards']?.get).toMatchObject({
      responses: {
        200: { content: { [MIME_TYPES.JSON]: { schema: { $ref: '#/components/schemas/CardsListResponse' } } } },
      },
    });
  });

  integrationTest('documents the same page envelope for every cursor-paginated endpoint', async ({ app }) => {
    const document = await readSpecification(app);

    const page = {
      required: expect.arrayContaining(['entries', 'next_cursor']),
      properties: {
        entries: { type: 'array' },
        next_cursor: { type: ['string', 'null'] },
      },
    };

    for (const name of ['CardsListResponse', 'ExportCardsResponse', 'PricingSearchResponse']) {
      const schema = document.components.schemas[name];
      expect(schema).toMatchObject(page);
      expect(schema?.properties).not.toHaveProperty('cards');
      expect(schema?.properties).not.toHaveProperty('matches');
    }

    expect(document.paths[`${APP_API_ROUTE_NAME}${WISHLIST_ROUTE_NAME}`]?.get).toMatchObject({
      responses: {
        [CONTENTFUL_STATUS_CODES.OK]: { content: { [MIME_TYPES.JSON]: { schema: page } } },
      },
    });
  });

  integrationTest('keeps one definition of an error response shared by both halves', async ({ app }) => {
    const document = await readSpecification(app);

    expect(document.components.schemas.ErrorResponse).toEqual({
      type: 'object',
      properties: {
        message: { type: 'string', description: 'Error message' },
        code: { type: 'string', description: 'Error code' },
      },
      required: ['message'],
      title: 'Error Response',
      description: 'Error response containing error message and optional error code',
      example: { message: 'Card not found', code: 'CARD_NOT_FOUND' },
    });
  });

  integrationTest('composes an owned card with its price instead of repeating the card fields', async ({ app }) => {
    const document = await readSpecification(app);

    expect(document.components.schemas.CardWithPrice?.allOf).toEqual([
      { $ref: '#/components/schemas/Card' },
      {
        type: 'object',
        properties: { price: { $ref: '#/components/schemas/OwnedCardPrice' } },
        required: ['price'],
      },
    ]);
  });

  integrationTest(
    'shares collection summaries and binder layouts while preserving layout request limits',
    async ({ app }) => {
      const document = await readSpecification(app);
      const layoutReference = { $ref: '#/components/schemas/BinderLayout' };

      expect(document.components.schemas.CardCollection).toMatchObject({
        allOf: [{ $ref: '#/components/schemas/CardCollectionSummary' }, layoutReference],
        description: expect.any(String),
        example: expect.any(Object),
      });
      expect(document.components.schemas.CardCollection).not.toHaveProperty('properties');
      expect(document.components.schemas.CardCollectionSummary?.required).toContain('kind');
      expect(document.components.schemas.CreateCollection?.required).toContain('kind');
      expect(document.components.schemas.UpdateCollection).toMatchObject({
        required: ['name', 'revision'],
      });
      expect(document.components.schemas.BinderLayout).toMatchObject({
        properties: {
          columns: { maximum: MAX_BINDER_DIMENSION },
          rows: { maximum: MAX_BINDER_DIMENSION },
          pages: { items: { $ref: '#/components/schemas/BinderPage' } },
        },
        required: ['columns', 'rows', 'pages'],
      });
      expect(document.components.schemas.SaveBinderLayout).toMatchObject({
        allOf: [
          layoutReference,
          {
            properties: { pages: { maxItems: DEFAULT_COLLECTION_POLICY.COLLECTION_MAX_PAGES } },
            required: ['revision'],
          },
        ],
      });
    },
  );

  integrationTest('describes the update card identifier as a required path parameter', async ({ app }) => {
    const document = await readSpecification(app);

    expect(document.paths['/app-api/cards/{cardId}']?.put).toMatchObject({
      parameters: [
        {
          name: 'cardId',
          in: 'path',
          required: true,
          description: 'Unique card entry identifier',
          schema: { type: 'string', format: 'uuid' },
        },
      ],
    });
  });
});

async function sendSpecRequest(app: Hono<HonoEnvironment>, path: string) {
  return app.request(path);
}

async function readSpecification(app: Hono<HonoEnvironment>): Promise<SpecificationDocument> {
  const response = await sendSpecRequest(app, OPENAPI_JSON_SPEC_PATH);

  return SpecificationDocumentSchema.parse(await response.json());
}

function expectSpecificationDocument(document: z.input<typeof SpecificationDocumentSchema>) {
  expect(SpecificationDocumentSchema.safeParse(document).success).toBe(true);
}
