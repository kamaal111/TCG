import { CARD_PURCHASE_EXAMPLE, CARD_PURCHASE_INPUT_EXAMPLE } from '../schemas/examples.ts';
import { UpdateCardSchema } from '../schemas/payloads.ts';

describe('Owned purchase payloads', () => {
  const purchase = { ...CARD_PURCHASE_INPUT_EXAMPLE, id: CARD_PURCHASE_EXAMPLE.id };

  test('keeps existing purchase IDs and accepts multiple new batches without IDs', () => {
    const purchases = [CARD_PURCHASE_INPUT_EXAMPLE, purchase, CARD_PURCHASE_INPUT_EXAMPLE];

    expect(UpdateCardSchema.parse({ purchases }).purchases).toEqual(purchases);
  });

  test('rejects repeated IDs even when new batches are present', () => {
    const { error } = UpdateCardSchema.safeParse({ purchases: [purchase, CARD_PURCHASE_INPUT_EXAMPLE, purchase] });

    expect(error?.issues).toContainEqual(expect.objectContaining({ message: 'Purchase IDs must be unique' }));
  });
});
