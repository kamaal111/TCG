import type { anyOf, cast, compareRows, jsonbToTextRecordset, jsonType } from 'drizzle-extensions/postgres';
import type { SQL } from 'drizzle-orm';

test('offers supported cast and array element types', () => {
  expectTypeOf<typeof cast>()
    .parameter(1)
    .toEqualTypeOf<'text' | 'uuid' | 'integer' | 'numeric' | 'jsonb' | 'date' | 'timestamp'>();
  expectTypeOf<typeof anyOf>().parameter(2).toEqualTypeOf<'text' | 'uuid'>();
});

test('requires a right row with the same number of operands as the left row', () => {
  type RightRow = Parameters<typeof compareRows<readonly [number, string]>>[2];

  expectTypeOf<readonly [number, string]>().toExtend<RightRow>();
  expectTypeOf<readonly [number]>().not.toExtend<RightRow>();
  expectTypeOf<readonly [number, string, string]>().not.toExtend<RightRow>();
});

test('preserves known record keys in the column type and accepts additional named columns', () => {
  type RecordsetRow = { card_id: string } | { display_name: string };

  type Columns = Parameters<typeof jsonbToTextRecordset<readonly RecordsetRow[]>>[2];

  expectTypeOf<Columns[number]>().toEqualTypeOf<'card_id' | 'display_name' | (string & Record<never, never>)>();
  expectTypeOf<readonly ['card_id', 'extra_field']>().toExtend<Columns>();
  expectTypeOf<readonly []>().not.toExtend<Columns>();
});

test('distinguishes the JSON null type name from SQL null', () => {
  expectTypeOf<typeof jsonType>().returns.toEqualTypeOf<
    SQL<'array' | 'boolean' | 'null' | 'number' | 'object' | 'string' | null>
  >();
});
