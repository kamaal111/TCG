import type { Currency } from '../../forex/currencies.ts';
import type { UserPreferencesRepository } from '../repository.ts';

export function saveCurrencyPreference(
  repository: Pick<UserPreferencesRepository, 'initializePreferredCurrency' | 'updatePreferredCurrency'>,
  action: 'initialize' | 'update',
  currency: Currency,
) {
  return action === 'initialize'
    ? repository.initializePreferredCurrency(currency)
    : repository.updatePreferredCurrency(currency);
}
