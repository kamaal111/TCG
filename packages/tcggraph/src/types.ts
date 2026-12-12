import type { Result } from 'neverthrow';

export const TCGGRAPH_GAME_MAP = {
  POKEMON: 'pokemon',
  ONE_PIECE: 'one-piece',
} as const;

export type TCGGraphGame = (typeof TCGGRAPH_GAME_MAP)[keyof typeof TCGGRAPH_GAME_MAP];

export const TCGGRAPH_ERROR_REASONS = {
  HTTP_ERROR: 'http_error',
  INVALID_RESPONSE: 'invalid_response',
  MISSING_CREDENTIALS: 'missing_credentials',
  NETWORK_ERROR: 'network_error',
  REQUEST_TIMEOUT: 'request_timeout',
} as const;

interface TCGGraphError {
  readonly reason: (typeof TCGGRAPH_ERROR_REASONS)[keyof typeof TCGGRAPH_ERROR_REASONS];
  readonly message: string;
  readonly statusCode?: number;
  readonly isRetryable: boolean;
}

export type TCGGraphResult<T> = Result<T, TCGGraphError>;
