const featureScreens = new Set(['TCGSettings', 'TCGSearch', 'TCGSets', 'TCGWishlist', 'TCGCards']);

const allowed = new Map<string, readonly string[]>([
  ['TCGDomain', []],
  ['TCGContracts', ['TCGDomain']],
  ['TCGListCore', []],
  ['TCGDesignSystem', ['TCGListCore', 'TCGImageLoading', 'KamaalUI', 'KamaalExtensions', 'KamaalPopUp']],
]);

export function forbidden(target: string, dependencyName: string) {
  const permitted = allowed.get(target);

  if (permitted != null) {
    return !permitted.includes(dependencyName);
  }

  if (target !== 'TCGApp' && featureScreens.has(dependencyName)) {
    return true;
  }

  return (
    target.endsWith('Core') &&
    ['TCGFeatureUI', 'TCGDesignSystem', 'TCGCardDetails', 'KamaalUI'].includes(dependencyName)
  );
}
