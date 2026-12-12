import { RETRY_AFTER_SECONDS } from '../../constants/time.ts';

export function retryHeaders() {
  return new Headers({ 'Retry-After': String(RETRY_AFTER_SECONDS) });
}
