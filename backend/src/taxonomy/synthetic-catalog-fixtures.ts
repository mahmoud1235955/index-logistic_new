const markets = ['EG', 'SA', 'AE', 'DE', 'US', 'CN'] as const;

export const syntheticCatalogFixtures = Array.from({ length: 35 }, (_, index) => {
  const categoryId = 'CAT-' + String(index + 1).padStart(2, '0');
  return {
    key: 'qc07-catalog-' + categoryId,
    categoryId,
    countryCode: markets[index % markets.length],
    sectorId: 'SEC-0' + (index % 8 + 1),
    nameEn: 'Synthetic catalog fixture ' + categoryId,
    nameAr: 'سجل كتالوج اصطناعي ' + categoryId,
    protectedImporter: index === 0,
  };
});
