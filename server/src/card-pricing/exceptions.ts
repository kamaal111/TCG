import type { PricingLockTimeout } from './exceptions/pricing-lock-timeout.ts';
import type { PricingLockUnavailable } from './exceptions/pricing-lock-unavailable.ts';
import type { PricingOperationFailed } from './exceptions/pricing-operation-failed.ts';
import type { PricingProviderUnavailable } from './exceptions/pricing-provider-unavailable.ts';

/** API exceptions returned when acquiring a pricing lock or running its protected operation fails. */
export type PricingLockError =
  | PricingLockTimeout
  | PricingLockUnavailable
  | PricingProviderUnavailable
  | PricingOperationFailed;

export { CardPriceException } from './exceptions/card-price-exception.ts';

export { CARD_PRICING_EXCEPTION_CODES } from './exceptions/pricing-exception-codes.ts';

export { PricingLockTimeout } from './exceptions/pricing-lock-timeout.ts';

export { PricingProviderUnavailable } from './exceptions/pricing-provider-unavailable.ts';

export { PricingOperationFailed } from './exceptions/pricing-operation-failed.ts';

export { PricingLockUnavailable } from './exceptions/pricing-lock-unavailable.ts';

export { PricingCatalogUnavailable } from './exceptions/pricing-catalog-unavailable.ts';
