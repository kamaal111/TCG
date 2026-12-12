import { HTTPException } from 'hono/http-exception';

import type { ContentfulStatusCode } from '../status.ts';

export interface ExceptionContext {
  get(key: 'requestId'): string;
}

export class APIException<TContext = unknown> extends HTTPException {
  readonly context?: TContext;
  readonly code: string;

  constructor(
    c: ExceptionContext | undefined,
    statusCode: ContentfulStatusCode,
    options: {
      message: string;
      code: string;
      headers?: Headers;
      context?: TContext;
      cause?: unknown;
      diagnosticMessage?: string;
    },
  ) {
    const headers = options.headers ?? new Headers();
    headers.set('Content-Type', 'application/json');

    if (c != null) {
      headers.set('Request-Id', c.get('requestId'));
    }

    const response = new Response(
      JSON.stringify({
        message: options.message,
        code: options.code,
        context: options.context,
      }),
      { status: statusCode, headers },
    );

    super(statusCode, { res: response, message: options.diagnosticMessage ?? options.message, cause: options.cause });
    this.name = new.target.name;
    this.code = options.code;
    this.context = options.context;
  }
}
