import { createRoute, defineOpenAPIRoute } from '@kamaalio/hono-standard-openapi';
import { InvalidValidation } from '@tcg/http/exceptions';
import { MIME_TYPES } from '@tcg/http/mime';
import { CONTENTFUL_STATUS_CODES } from '@tcg/http/status';

import type { HonoEnvironment } from '../../../context.ts';
import { illustratorFilterIssue } from '../../../schemas/illustrator-filter.ts';
import { validateSearchSort } from '../../../schemas/search-sort.ts';
import { authenticated, setErrorResponses } from '../../route-dependencies.ts';
import { ChecklistQuerySchema, SetPathSchema } from '../../schemas/params.ts';
import { ChecklistResponseSchema } from '../../schemas/responses.ts';

const routeConfig = createRoute({
  ...authenticated,
  middleware: [...authenticated.middleware, validateSearchSort('order')] as const,
  method: 'get',
  path: '/{game}/{set_id}/cards',
  operationId: 'getAppApiSetChecklist',
  summary: 'List set checklist cards',
  request: { params: SetPathSchema, query: ChecklistQuerySchema },
  responses: {
    ...setErrorResponses,
    [CONTENTFUL_STATUS_CODES.OK]: {
      description: 'Checklist page',
      content: { [MIME_TYPES.JSON]: { schema: ChecklistResponseSchema } },
    },
  },
});

const getSetChecklistRoute = defineOpenAPIRoute<HonoEnvironment, typeof routeConfig>({
  route: routeConfig,
  handler: async c => {
    const path = c.req.valid('param');
    const query = c.req.valid('query');
    const issue = illustratorFilterIssue(path.game, query.illustrator);

    if (issue != null) {
      throw new InvalidValidation(c, [issue]);
    }

    const result = await c.get('setsService').checklist(path, query);

    return c.json(result, CONTENTFUL_STATUS_CODES.OK);
  },
});

export default getSetChecklistRoute;
