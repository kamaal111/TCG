import type { Plugin } from '@oxlint/plugins';

import { noDefaultParameters } from './no-default-parameters.ts';
import { persistenceRules } from './persistence.ts';
import { preferCompactMap } from './prefer-compact-map.ts';

export default {
  meta: { name: 'tcg' },
  rules: {
    'no-default-parameters': noDefaultParameters,
    'prefer-compact-map': preferCompactMap,
    ...persistenceRules,
  },
} satisfies Plugin;
