import { parseCardSearchQuery } from '../../utils/card-search-query.ts';
import { buildCatalogQuery } from '../catalog-query.ts';
import { parseCardLanguages, normalizeCardLanguages } from '../languages.ts';
import { PricingSearchQuerySchema } from '../schemas/params.ts';
import { buildScrydexQuery } from '../scrydex/query.ts';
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
    expect(buildScrydexQuery('pokemon', 'No.059', options)).toBe('(!number:59) OR (artist:"No.059")');
    expect(buildCatalogQuery('pokemon', 'No.059').illustratorTerms).toEqual(['no', '059']);
    expect(queryKey('pokemon', 'No.059', options)).not.toBe(queryKey('pokemon', '#59', options));
  });

  it('uses the original query for the illustrator branch of Pokémon All Cards searches', () => {
    const options = { searchBy: 'all', languages: [] } as const;
    const query = "246'193";

    expect(buildScrydexQuery('pokemon', query, options)).toBe(`(!printed_number:"246/193") OR (artist:"${query}")`);
    expect(buildCatalogQuery('pokemon', query)).toMatchObject({
      terms: ['246', '193'],
      illustratorTerms: ['246193'],
    });
    expect(queryKey('pokemon', query, options)).not.toBe(queryKey('pokemon', '246/193', options));
    expect(queryKey('pokemon', query, options)).not.toBe(`pokemon|all-v1|${query}`);
  });

  it('escapes illustrator input and separates search modes in cache identities', () => {
    expect(buildScrydexQuery('pokemon', 'Mitsuhiro Arita', { searchBy: 'illustrator', languages: [] })).toBe(
      'artist:"Mitsuhiro Arita"',
    );
    expect(buildScrydexQuery('pokemon', 'Arita (Studio)', { searchBy: 'illustrator', languages: ['ja'] })).toBe(
      '(artist:"Arita \\(Studio\\)") AND (!language_code:JA)',
    );
    expect(queryKey('pokemon', 'Arita', { searchBy: 'illustrator', languages: [] })).not.toBe(
      queryKey('pokemon', 'Arita', { languages: [], searchBy: 'card' }),
    );
  });
  it('combines upstream rarity names and scopes the search key to the selected rarities', () => {
    const filtered = {
      languages: [],
      searchBy: 'card',
      rarities: ['Common', 'Super Rare'],
    } as const;

    expect(buildScrydexQuery('one_piece', 'Nami', filtered)).toBe(
      '(name:"Nami") AND (rarity:"Common" OR rarity:"Super Rare")',
    );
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

  it.each([
    ['Shiftry', ['ja'], '(name:"Shiftry") AND (!language_code:JA)'],
    [
      'sv5m 072/071',
      ['en'],
      '((!expansion.id:sv5m OR !expansion.id:sv5m_ja) AND !printed_number:"072/071") AND (!language_code:EN)',
    ],
    ['sv5m_ja 072', ['ja'], '(!expansion.id:sv5m_ja AND !number:72) AND (!language_code:JA)'],
    ['Shiftry', ['ja', 'en'], 'name:"Shiftry"'],
    [
      'Mewtwo GX 72/73',
      ['en'],
      '((name:"Mewtwo GX" OR name:"Mewtwo-GX") AND !printed_number:"72/73") AND (!language_code:EN)',
    ],
  ])('constrains the complete provider search for %s', (query, languages, expected) => {
    expect(
      buildScrydexQuery('pokemon', query, { languages: parseCardLanguages(languages.join(',')), searchBy: 'card' }),
    ).toBe(expected);
  });

  it('normalizes card names and numbers without removing hyphens', () => {
    expect(normalizeName('  Marshall.D.Teach   Alt  ')).toBe('Marshall.D.Teach Alt');
    expect(normalizeCardNumber(' op09-093 ')).toBe('OP09-093');
    expect(buildSearchQuery('  Charizard ex ', ' 199 ')).toBe('Charizard ex 199');
    expect(queryKey('pokemon', '  Charizard   EX 199 ', { languages: [], searchBy: 'card' })).toBe(
      'pokemon|v6|charizard ex 199',
    );
  });

  it('builds exact Scrydex card-number searches', () => {
    expect(buildScrydexQuery('one_piece', 'OP14-069', { languages: [], searchBy: 'card' })).toBe('!id:OP14-069');
    expect(buildScrydexQuery('pokemon', 'Charizard ex 199', { languages: [], searchBy: 'card' })).toBe(
      '(name:"Charizard ex" OR name:"Charizard-ex") AND !number:199',
    );
  });

  it.each([
    ['p-110', '!id:P-110'],
    [' P-110 ', '!id:P-110'],
    ['Monkey.D.Luffy P-110', 'name:"Monkey.D.Luffy" AND !id:P-110'],
    ['  Monkey.D.Luffy   p-110  ', 'name:"Monkey.D.Luffy" AND !id:P-110'],
    ['Nami OP01-016', 'name:"Nami" AND !id:OP01-016'],
    ['Roronoa-Zoro OP01-025', '(name:"Roronoa-Zoro" OR name:"Roronoa Zoro") AND !id:OP01-025'],
    ['Luffy (Promo) P-110', 'name:"Luffy \\(Promo\\)" AND !id:P-110'],
    ['P-110*', '!id:P\\-110\\*'],
  ])('builds safe One Piece number queries for %s', (input, expected) => {
    expect(buildScrydexQuery('one_piece', input, { languages: [], searchBy: 'card' })).toBe(expected);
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

  it('escapes reserved Scrydex search characters', () => {
    expect(buildScrydexQuery('pokemon', 'Pikachu (V)', { languages: [], searchBy: 'card' })).toBe(
      'name:"Pikachu \\(V\\)"',
    );
  });

  it.each([
    ['mewtwo gx', '(name:"mewtwo gx" OR name:"mewtwo-gx")'],
    ['Mewtwo-GX', '(name:"Mewtwo-GX" OR name:"Mewtwo GX")'],
    ['  Ho‑Oh  ', '(name:"Ho-Oh" OR name:"Ho Oh")'],
    ['Poké‐mon', '(name:"Poké-mon" OR name:"Poké mon")'],
    ['chien pao ex', '(name:"chien pao ex" OR name:"chien-pao ex" OR name:"chien pao-ex" OR name:"chien-pao-ex")'],
    ['Ho-Oh "V"', '(name:"Ho-Oh \\"V\\"" OR name:"Ho Oh \\"V\\"")'],
  ])('searches ordered card-name spellings for %s', (input, expected) => {
    expect(buildScrydexQuery('pokemon', input, { languages: [], searchBy: 'card' })).toBe(expected);
  });

  it('limits long names to eight distinct phrases', () => {
    const query = buildScrydexQuery('pokemon', 'a b c d e f g h', { languages: [], searchBy: 'card' });

    expect(query.match(/name:/g)).toHaveLength(8);
    expect(query.startsWith('(name:"a b c d e f g h" OR name:"a-b-c-d-e-f-g-h" OR name:"a-b c d e f g h"')).toBe(true);
    expect(query.endsWith('name:"a b c d e f-g h")')).toBe(true);
  });

  it('keeps the entered phrase when an alternate exceeds the encoded size limit', () => {
    const word = '猫'.repeat(65);
    const name = `${word} ${word} ${word}`;

    expect(buildScrydexQuery('pokemon', name, { languages: [], searchBy: 'card' })).toBe(`name:"${name}"`);
  });

  it.each([
    ['mep 056', '(!expansion.id:mep OR !expansion.id:mep_ja) AND !number:56'],
    [' MEP   056 ', '(!expansion.id:mep OR !expansion.id:mep_ja) AND !number:56'],
    ['mep_ja 056', '!expansion.id:mep_ja AND !number:56'],
    ['Mew 056', 'name:"Mew" AND !number:56'],
    ['sv5m 072/071', '(!expansion.id:sv5m OR !expansion.id:sv5m_ja) AND !printed_number:"072/071"'],
    ['  SV5M   072/071  ', '(!expansion.id:sv5m OR !expansion.id:sv5m_ja) AND !printed_number:"072/071"'],
    ['sv5m_ja 072', '!expansion.id:sv5m_ja AND !number:72'],
    ['sv3pt5 199', '(!expansion.id:sv3pt5 OR !expansion.id:sv3pt5_ja) AND !number:199'],
    ['base1 000', '(!expansion.id:base1 OR !expansion.id:base1_ja) AND !number:0'],
    ['Shiftry 072/071', 'name:"Shiftry" AND !printed_number:"072/071"'],
    ['ダーテング 072', 'name:"ダーテング" AND !number:72'],
    ['072/071', '!printed_number:"072/071"'],
    ['Porygon2 123', 'name:"Porygon2" AND !number:123'],
    ['Giratina VSTAR GG69', '(name:"Giratina VSTAR" OR name:"Giratina-VSTAR") AND !number:GG69'],
    ['GG69/GG70', '!printed_number:"GG69/GG70"'],
    ['  gg69/gg70  ', '!printed_number:"GG69/GG70"'],
    ['Giratina VSTAR GG69/GG70', '(name:"Giratina VSTAR" OR name:"Giratina-VSTAR") AND !printed_number:"GG69/GG70"'],
    ['Pikachu TG05/TG30', 'name:"Pikachu" AND !printed_number:"TG05/TG30"'],
    ['Charizard SV49/SV94', 'name:"Charizard" AND !printed_number:"SV49/SV94"'],
    ['RC01/RC32', '!printed_number:"RC01/RC32"'],
    ['H1/147', '!printed_number:"H1/147"'],
    [
      'swsh12pt5gg GG69/GG70',
      '(!expansion.id:swsh12pt5gg OR !expansion.id:swsh12pt5gg_ja) AND !printed_number:"GG69/GG70"',
    ],
  ])('translates Pokémon input %s into the expected provider filters', (input, expected) => {
    expect(buildScrydexQuery('pokemon', input, { languages: [], searchBy: 'card' })).toBe(expected);
  });

  it('applies language filters to prefixed printed numbers', () => {
    expect(buildScrydexQuery('pokemon', 'gg69/gg70', { languages: ['en'], searchBy: 'card' })).toBe(
      '(!printed_number:"GG69/GG70") AND (!language_code:EN)',
    );
  });

  it.each([
    ['265/S-P', [], '(!printed_number:"265/S-P" OR (!expansion.id:swshp_ja AND !number:265))'],
    ['  001/s-p  ', [], '(!printed_number:"001/S-P" OR (!expansion.id:swshp_ja AND !number:1))'],
    ['248/SM-P', [], '(!printed_number:"248/SM-P" OR (!expansion.id:smp_ja AND !number:248))'],
    ['001/SV-P', [], '(!printed_number:"001/SV-P" OR (!expansion.id:svp_ja AND !number:1))'],
    ['204/XY-P', [], '(!printed_number:"204/XY-P" OR (!expansion.id:xyp_ja AND !number:204))'],
    ['006/DPt-P', [], '(!printed_number:"006/DPT-P" OR (!expansion.id:ptp_ja AND !number:6))'],
    ['007/AB1-C', [], '!printed_number:"007/AB1-C"'],
    ['007/NEW', [], '!printed_number:"007/NEW"'],
    [
      'Pikachu VMAX 265/S-P',
      ['ja'],
      '((name:"Pikachu VMAX" OR name:"Pikachu-VMAX") AND (!printed_number:"265/S-P" OR (!expansion.id:swshp_ja AND !number:265))) AND (!language_code:JA)',
    ],
    [
      'SWSHP_JA 265/S-P',
      [],
      '!expansion.id:swshp_ja AND (!printed_number:"265/S-P" OR (!expansion.id:swshp_ja AND !number:265))',
    ],
  ])('translates Pokémon collector numbers with set suffixes for %s', (input, languages, expected) => {
    expect(
      buildScrydexQuery('pokemon', input, { languages: parseCardLanguages(languages.join(',')), searchBy: 'card' }),
    ).toBe(expected);
  });

  it('preserves standalone One Piece set-number searches with versioned cache keys', () => {
    expect(buildScrydexQuery('one_piece', 'OP14-069', { languages: [], searchBy: 'card' })).toBe('!id:OP14-069');
    expect(queryKey(CARD_GAME_MAP.ONE_PIECE, ' OP14-069 ', { languages: [], searchBy: 'card' })).toBe(
      'one_piece|v5|op14-069',
    );
  });
});
