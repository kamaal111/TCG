import { parseCardSearchQuery } from '../../card-search/query.ts';
import { buildCatalogQuery } from '../catalog-query.ts';
import { parseCardLanguages, normalizeCardLanguages } from '../languages.ts';
import { PricingSearchQuerySchema } from '../schemas/params.ts';
import { CARD_GAME_MAP } from '../types.ts';
import { buildSearchQuery, normalizeCardNumber, normalizeName, queryKey } from '../utils/query.ts';

describe('card pricing query utilities', () => {
  it.each([
    ['one_piece', '02-122', 'OP02-122'],
    ['one_piece', '02 122', 'OP02-122'],
    ['one_piece', '9 69', 'OP09-069'],
    ['one_piece', '9-69', 'OP09-069'],
    ['one_piece', '9---69', 'OP09-069'],
    ['one_piece', '9 . - 69', 'OP09-069'],
    ['one_piece', '9/69', 'OP09-069'],
    ['one_piece', '9   69', 'OP09-069'],
    ['one_piece', 'Nami 1 – 16', 'Nami OP01-016'],
    ['one_piece', '9 and 69', '9 and 69'],
    ['one_piece', '9+69', '9+69'],
    ['one_piece', '9---0069', '9---0069'],
    ['one_piece', '123 456', '123 456'],
    ['one_piece', 'EB02-001', 'EB02-001'],
    ['one_piece', 'P-110', 'P-110'],
    ['pokemon', '9 69', '9/69'],
    ['pokemon', '246 193', '246/193'],
    ['pokemon', '246-193', '246/193'],
    ['pokemon', '246.193', '246/193'],
    ['pokemon', 'sv5m 072 071', 'sv5m 072/071'],
    ['pokemon', 'Porygon2 123', 'Porygon2 123'],
    ['pokemon', '246 and 193', '246 and 193'],
    ['pokemon', '265/S-P', '265/S-P'],
    ['pokemon', 'No.059', '59'],
    ['pokemon', '#59', '59'],
    ['pokemon', '№059', '59'],
    ['pokemon', 'Ｎｏ．０５９', '59'],
    ['pokemon', 'Pikachu No 025', 'Pikachu 25'],
    ['pokemon', 'sv5m_ja #072/071', 'sv5m_ja 072/071'],
    ['pokemon', 'No. 265/S-P', '265/S-P'],
    ['pokemon', '#TG05/TG30', 'TG05/TG30'],
    ['pokemon', 'ProjectNo.059', 'ProjectNo.059'],
    ['pokemon', '#rare', '#rare'],
    ['pokemon', 'No.', 'No.'],
    ['one_piece', '#OP09-069', 'OP09-069'],
    ['one_piece', '#9 69', 'OP09-069'],
    ['one_piece', '#69', '#69'],
    ['one_piece', '#Rare 9 69', '#Rare OP09-069'],
  ] as const)('interprets %s query %s as %s', (game, query, expected) => {
    expect(parseCardSearchQuery(game, query).cardQuery).toBe(expected);
  });

  it('requires an identifier for marked catalog queries and scopes their cache keys', () => {
    const options = { searchBy: 'card', languages: [] } as const;
    expect(buildCatalogQuery('pokemon', 'Pikachu No.025')).toMatchObject({
      requireIdentifier: true,
      identifiers: [{ field: 'collector', value: '25', sets: [] }],
      identifierTerms: ['pikachu'],
    });
    expect(queryKey('pokemon', 'No.025', options)).toBe(queryKey('pokemon', '#25', options));
    expect(queryKey('pokemon', 'No.025', options)).not.toBe(queryKey('pokemon', '25', options));
  });

  it('uses the marked number for card matching and the original text for illustrator matching', () => {
    const options = { searchBy: 'all', languages: [] } as const;
    expect(buildCatalogQuery('pokemon', 'No.059').illustratorTerms).toEqual(['no', '059']);
    expect(queryKey('pokemon', 'No.059', options)).not.toBe(queryKey('pokemon', '#59', options));
  });

  it('uses the original query for the illustrator branch of Pokémon All Cards searches', () => {
    const options = { searchBy: 'all', languages: [] } as const;
    const query = "246'193";

    expect(buildCatalogQuery('pokemon', query)).toMatchObject({
      terms: ['246', '193'],
      illustratorTerms: ['246193'],
    });
    expect(queryKey('pokemon', query, options)).not.toBe(queryKey('pokemon', '246/193', options));
    expect(queryKey('pokemon', query, options)).not.toBe(`pokemon|all-v1|${query}`);
  });

  it('separates search modes in cache identities', () => {
    expect(queryKey('pokemon', 'Arita', { searchBy: 'illustrator', languages: [] })).not.toBe(
      queryKey('pokemon', 'Arita', { languages: [], searchBy: 'card' }),
    );
  });
  it('scopes the search key to the selected rarities', () => {
    const filtered = {
      languages: [],
      searchBy: 'card',
      rarities: ['Common', 'Super Rare'],
    } as const;

    expect(queryKey('one_piece', 'Nami', filtered)).not.toBe(
      queryKey('one_piece', 'Nami', { languages: [], searchBy: 'card' }),
    );
    expect(
      PricingSearchQuerySchema.parse({
        game: 'one_piece',
        search_by: 'card',
        query: 'Nami',
        rarity: ['Super Rare', 'Common', 'Common'],
      }).rarity,
    ).toEqual(['Common', 'Super Rare']);
  });

  it.each([
    ['en', ['en']],
    ['ja', ['ja']],
    ['', []],
    [' ja, en,ja ', []],
    ['en,en', ['en']],
  ])('normalizes language selection %s', (value, expected) => {
    expect(normalizeCardLanguages('pokemon', parseCardLanguages(value))).toEqual(expected);
    expect(
      PricingSearchQuerySchema.safeParse({ search_by: 'card', game: 'pokemon', query: 'Shiftry', languages: value })
        .success,
    ).toBe(true);
  });

  it.each(['fr', 'EN', 'en,', 'en,unknown'])('rejects invalid language selection %s', languages => {
    expect(
      PricingSearchQuerySchema.safeParse({ search_by: 'card', game: 'pokemon', query: 'Shiftry', languages }).success,
    ).toBe(false);
  });

  it('rejects Japanese for One Piece', () => {
    expect(
      PricingSearchQuerySchema.safeParse({ search_by: 'card', game: 'one_piece', query: 'Nami', languages: 'ja' })
        .success,
    ).toBe(false);
  });

  it('shares unrestricted cache keys and isolates partial language selections', () => {
    expect(queryKey('pokemon', 'Shiftry', { languages: [], searchBy: 'card' })).toBe(
      queryKey('pokemon', 'Shiftry', { languages: [], searchBy: 'card' }),
    );
    expect(queryKey('pokemon', 'Shiftry', { languages: ['ja', 'en', 'ja'], searchBy: 'card' })).toBe(
      queryKey('pokemon', 'Shiftry', { languages: [], searchBy: 'card' }),
    );
    expect(queryKey('pokemon', 'Shiftry', { languages: ['en'], searchBy: 'card' })).not.toBe(
      queryKey('pokemon', 'Shiftry', { languages: ['ja'], searchBy: 'card' }),
    );
    expect(queryKey('pokemon', 'Shiftry', { languages: ['en', 'en'], searchBy: 'card' })).toBe(
      queryKey('pokemon', 'Shiftry', { languages: ['en'], searchBy: 'card' }),
    );
    expect(queryKey(CARD_GAME_MAP.ONE_PIECE, 'Nami', { languages: ['en'], searchBy: 'card' })).toBe(
      queryKey(CARD_GAME_MAP.ONE_PIECE, 'Nami', { languages: [], searchBy: 'card' }),
    );
  });

  it('normalizes card names and numbers without removing hyphens', () => {
    expect(normalizeName('  Marshall.D.Teach   Alt  ')).toBe('Marshall.D.Teach Alt');
    expect(normalizeCardNumber(' op09-093 ')).toBe('OP09-093');
    expect(buildSearchQuery('  Charizard ex ', ' 199 ')).toBe('Charizard ex 199');
    expect(queryKey('pokemon', '  Charizard   EX 199 ', { languages: [], searchBy: 'card' })).toBe(
      'pokemon|v6|charizard ex 199',
    );
  });

  it('versions One Piece searches while sharing normalized promo cache keys', () => {
    expect(queryKey(CARD_GAME_MAP.ONE_PIECE, 'p-110', { languages: [], searchBy: 'card' })).toBe('one_piece|v5|p-110');
    expect(queryKey(CARD_GAME_MAP.ONE_PIECE, ' P-110 ', { languages: ['en'], searchBy: 'card' })).toBe(
      queryKey(CARD_GAME_MAP.ONE_PIECE, 'p-110', { languages: [], searchBy: 'card' }),
    );
    expect(queryKey(CARD_GAME_MAP.ONE_PIECE, ' Monkey.D.Luffy   P-110 ', { languages: [], searchBy: 'card' })).toBe(
      'one_piece|v5|monkey.d.luffy p-110',
    );
  });

  it('versions unrestricted and language-filtered Pokémon promo cache keys', () => {
    expect(queryKey('pokemon', ' MEP   056 ', { languages: [], searchBy: 'card' })).toBe('pokemon|v6|mep 056');
    expect(queryKey('pokemon', 'mep 056', { languages: ['en'], searchBy: 'card' })).toBe(
      'pokemon|v6|languages-v1|en|mep 056',
    );
  });

  it('preserves standalone One Piece set-number searches with versioned cache keys', () => {
    expect(queryKey(CARD_GAME_MAP.ONE_PIECE, ' OP14-069 ', { languages: [], searchBy: 'card' })).toBe(
      'one_piece|v5|op14-069',
    );
  });
});
