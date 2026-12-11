import type { Plugin } from '@oxlint/plugins';

import { noDefaultParameters } from './no-default-parameters.ts';
import { noIife } from './no-iife.ts';
import { persistenceRules } from './persistence.ts';
import { preferCompactMap } from './prefer-compact-map.ts';

export default {
  meta: { name: 'tcg' },
  rules: {
    'no-default-parameters': noDefaultParameters,
    'no-iife': noIife,
    'prefer-compact-map': preferCompactMap,
    ...persistenceRules,
  },
} satisfies Plugin;
