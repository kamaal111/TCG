UPDATE "card_price"
SET "prices" = jsonb_set(
  "prices",
  '{englishSearchAlias}',
  to_jsonb(regexp_replace("raw" #>> '{translation,en,name}', '^[[:space:]]+|[[:space:]]+$', '', 'g'))
)
WHERE "game" = 'pokemon'
  AND "pricing_source" IN ('scrydex_real', 'scrydex_static')
  AND "prices" ->> 'englishSearchAlias' IS NULL
  AND jsonb_typeof("raw" #> '{translation,en,name}') = 'string'
  AND "raw" #>> '{translation,en,name}' ~ '[^[:space:]]';
