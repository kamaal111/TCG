import type { StandardSchemaV1 } from '@standard-schema/spec';
import { z } from 'zod';

import type { ExceptionContext } from './api-exception.ts';
import { InvalidPayload } from './invalid-payload.ts';

export class InvalidValidation extends InvalidPayload<{
  validations: { code: string; path: string[]; message: string }[];
}> {
  constructor(c: ExceptionContext | undefined, validations: readonly StandardSchemaV1.Issue[]) {
    super(c, {
      context: {
        validations: validations.map(issue => ({
          code: z.object({ code: z.string().catch('validation_error') }).parse(issue).code,
          path: (issue.path ?? []).map(segment => {
            return String(segment instanceof Object && 'key' in segment ? segment.key : segment);
          }),
          message: issue.message,
        })),
      },
    });
  }
}
