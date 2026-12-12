import type { Product } from './pdvCatalogApi';

type Category = Pick<Product, 'category' | 'categoryId' | 'categoryOrder' | 'categoryColor'>;
const keyOf = (p: Category) => p.categoryId ?? 'none';

export function buildTabs(products: Category[]) {
  const tabs = new Map<string, { key: string; label: string; count: number; order: number; color: string | null }>();
  for (const product of products) {
    const key = keyOf(product);
    const tab = tabs.get(key);
    if (tab) tab.count++;
    else tabs.set(key, {
      key, label: product.category, count: 1, order: product.categoryOrder, color: product.categoryColor,
    });
  }
  return [
    { key: '', label: 'Todos', count: products.length, color: null },
    ...Array.from(tabs.values()).sort((a, b) =>
      Number(a.key === 'none') - Number(b.key === 'none') ||
      a.order - b.order || a.label.localeCompare(b.label, 'pt-BR'),
    ),
  ];
}

export function filterByTab<T extends Category>(products: T[], key: string) {
  return key ? products.filter((p) => keyOf(p) === key) : products;
}
