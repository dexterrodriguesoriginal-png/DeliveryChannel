import type { Product } from './pdvCatalogApi';
const normalize = (text: string) =>
  text
    .trim()
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');
export function indexCatalog(products: Product[]) {
  const codes = new Map<string, Product>(),
    skus = new Map<string, Product | null>();
  const records = products.map((product) => {
    for (const code of product.codes) codes.set(normalize(code), product);
    const sku = normalize(product.sku);
    if (sku) skus.set(sku, skus.has(sku) ? null : product);
    return { product, terms: normalize([product.name, product.sku, ...product.codes].join(' ')) };
  });
  return (input: string, category = '') => {
    const star = input.indexOf('*');
    const prefix = star < 0 ? undefined : input.slice(0, star).trim();
    const term = normalize(input.slice(star + 1));
    const matches = records
      .filter((r) => (!category || r.product.category === category) && r.terms.includes(term))
      .map((r) => r.product);
    const exact = codes.get(term) ?? skus.get(term);
    return { prefix, term, matches, exact, ambiguous: exact === null };
  };
}
