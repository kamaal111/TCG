import type { Plugin } from '@oxlint/plugins';

import { noDefaultParameters } from './no-default-parameters.ts';
import { persistenceRules } from './persistence.ts';

export default {
  meta: { name: 'tcg' },
  rules: {
    'no-default-parameters': noDefaultParameters,
    ...persistenceRules,
  },
} satisfies Plugin;
