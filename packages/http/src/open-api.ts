import { swaggerUI } from '@hono/swagger-ui';
import { $, StandardOpenAPIHono } from '@kamaalio/hono-standard-openapi';
import type { Env, Schema } from 'hono/types';
import * as yaml from 'js-yaml';
import { z } from 'zod';

import type { HttpEnvironment } from './context.ts';
import { InvalidValidation } from './exceptions.ts';
import { MIME_TYPES } from './mime.ts';
import { CONTENTFUL_STATUS_CODES } from './status.ts';

const SPEC_NAME = '/spec';

export const OPENAPI_JSON_SPEC_PATH = `${SPEC_NAME}.json`;

export const OPENAPI_YAML_SPEC_PATH = `${SPEC_NAME}.yaml`;

const SPEC_SOURCE_OF_TRUTH_URL = OPENAPI_JSON_SPEC_PATH;

export const YAML_OPTIONS = { indent: 2, noRefs: true };

const OPENAPI_INFO = {
  openapi: '3.1.1',
  info: { version: '1.0.0', title: 'TCG API' },

  components: {
    securitySchemes: { bearerAuth: { type: 'http', scheme: 'bearer', bearerFormat: 'JWT' } as const },
  },
};

const AUTH_RESPONSE_DOCUMENTATION = {
  SignOutResponse: {
    description: 'Successful sign-out returns an empty JSON object.',
  },
  TokenResponse: {
    description: 'A bearer token for authenticating subsequent API requests.',
    example: { token: 'eyJhbGciOiJFZERTQSJ9.eyJzdWIiOiJkZW1vIn0.example-signature' },
  },
};

const OpenAPIInfoSchema = z.object({
  title: z.string(),
  version: z.string(),
  description: z.string().optional(),
});

const OpenAPIComponentsSchema = z
  .object({
    schemas: z.record(z.string(), z.object().loose()).optional(),
    securitySchemes: z.record(z.string(), z.unknown()).optional(),
  })
  .loose();

const OpenAPISpecSchema = z
  .object({
    openapi: z.string(),
    info: OpenAPIInfoSchema,
    paths: z.record(z.string(), z.record(z.string(), z.unknown())),
    components: OpenAPIComponentsSchema,
  })
  .loose();

export function openAPIRouterFactory<
  E extends { Variables: { requestId: string } } = HttpEnvironment,
>(): StandardOpenAPIHono<E> {
  return new StandardOpenAPIHono<E>({
    defaultHook: (result, c) => {
      if (!result.success) {
        throw new InvalidValidation(c, result.error);
      }
    },
  });
}

export function withOpenAPIDocumentation<E extends Env = Env, S extends Schema = Schema, BasePath extends string = '/'>(
  app: StandardOpenAPIHono<E, S, BasePath>,
  baseURL: string,
) {
  const appWithSpecs = $(
    app
      .get(OPENAPI_JSON_SPEC_PATH, c => c.json(buildSpecification(app, baseURL)))
      .get(OPENAPI_YAML_SPEC_PATH, c => {
        return c.text(renderOpenAPIYaml(app, baseURL), CONTENTFUL_STATUS_CODES.OK, {
          'Content-Type': MIME_TYPES.YAML,
        });
      }),
  );

  return $(appWithSpecs.get('/doc', swaggerUI({ url: SPEC_SOURCE_OF_TRUTH_URL })));
}

export function renderOpenAPIYaml<E extends Env, S extends Schema, BasePath extends string>(
  app: StandardOpenAPIHono<E, S, BasePath>,
  baseURL: string,
): string {
  return yaml.dump(buildSpecification(app, baseURL), YAML_OPTIONS);
}

function buildSpecification<E extends Env, S extends Schema, BasePath extends string>(
  app: StandardOpenAPIHono<E, S, BasePath>,
  baseURL: string,
) {
  const document = OpenAPISpecSchema.parse(app.getOpenAPIDocument({ ...OPENAPI_INFO, servers: [{ url: baseURL }] }));
  const schemas = document.components.schemas;

  if (schemas != null) {
    for (const [name, metadata] of Object.entries(AUTH_RESPONSE_DOCUMENTATION)) {
      const component = schemas[name];

      if (component != null) {
        schemas[name] = { ...component, ...metadata };
      }
    }
  }

  return document;
}
