import { CARD_CONDITION_MAP, CARD_GAME_MAP } from '../types.ts';

export const CARD_PURCHASE_INPUT_EXAMPLE = {
  condition: CARD_CONDITION_MAP.NEAR_MINT,
  quantity: 2,
  purchase_price: '2.50',
  currency: 'USD',
} as const;

export const CARD_PURCHASE_EXAMPLE = {
  ...CARD_PURCHASE_INPUT_EXAMPLE,
  id: '550e8400-e29b-41d4-a716-446655440001',
  automatic_price_date: '2026-07-20',
};

export const PURCHASE_DISPLAY_PRICE_EXAMPLE = {
  amount: '2.500000',
  amount_text: '$2.50',
  currency: CARD_PURCHASE_INPUT_EXAMPLE.currency,
  conversion_unavailable: false,
};

export const IMPORT_CARD_EXAMPLE = {
  id: '550e8400-e29b-41d4-a716-446655440000',
  game: CARD_GAME_MAP.ONE_PIECE,
  name: 'Monkey D. Luffy',
  set_name: 'Romance Dawn',
  card_number: 'OP01-003',
  notes: 'Alternate art',
  created_at: '2026-07-20T10:30:00.000Z',
  updated_at: '2026-07-20T10:30:00.000Z',
  purchases: [CARD_PURCHASE_EXAMPLE],
};

export const OWNED_CARD_EXAMPLE = {
  ...IMPORT_CARD_EXAMPLE,
  purchases: [{ ...CARD_PURCHASE_EXAMPLE, display_price: PURCHASE_DISPLAY_PRICE_EXAMPLE }],
  purchase_price_change_percent: null,
};

export const OWNED_CARD_DETAILS_EXAMPLE = {
  ...OWNED_CARD_EXAMPLE,
  artwork_url:
    'https://api.example.com/app-api/images/388ea8083139de09f6374e248a853ecc948fe558f745a9262531eab57e52d11d',
};

export const UPDATE_CARD_EXAMPLE = {
  notes: IMPORT_CARD_EXAMPLE.notes,
  purchases: [CARD_PURCHASE_INPUT_EXAMPLE],
};

export const NEW_CARD_TAG_EXAMPLE = { name: 'Trade binder', color_hex: '#1A73E8' };

export const CARD_TAG_EXAMPLE = {
  ...NEW_CARD_TAG_EXAMPLE,
  id: '550e8400-e29b-41d4-a716-446655440040',
};
