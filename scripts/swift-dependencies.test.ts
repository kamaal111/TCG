import { forbidden } from './swift-dependencies.ts';

test.each([
  ['TCGDomain', 'TCGClient', true],
  ['TCGContracts', 'TCGDomain', false],
  ['TCGContracts', 'TCGClient', true],
  ['TCGListCore', 'TCGFeatureUI', true],
  ['TCGDesignSystem', 'TCGImageLoading', false],
  ['TCGDesignSystem', 'TCGClient', true],
  ['TCGSettings', 'TCGCards', true],
  ['TCGApp', 'TCGCards', false],
  ['TCGSearchCore', 'TCGCardDetails', true],
  ['TCGSearchCore', 'TCGListCore', false],
] as const)('checks the SwiftPM dependency from %s to %s', (target, dependency, rejected) => {
  expect(forbidden(target, dependency)).toBe(rejected);
});
