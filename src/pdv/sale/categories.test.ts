import { expect, it } from 'vitest';
import { buildTabs, filterByTab } from './categories';

const item = (categoryId: string | null, category: string, categoryOrder = 0) =>
  ({ categoryId, category, categoryOrder, categoryColor: null });

it('ordena por posição e nome, separa homônimas e deixa Sem categoria no fim', () => {
  const products = [item(null, 'Sem categoria'), item('b', 'Bolos'), item('a', 'Água'),
    item('c', 'Água', 1), item('b', 'Bolos')];
  expect(buildTabs(products).map(t => [t.key, t.count])).toEqual([
    ['', 5], ['a', 1], ['b', 2], ['c', 1], ['none', 1],
  ]);
  expect(filterByTab(products, 'c')).toEqual([products[3]]);
  expect(filterByTab(products, 'none')).toEqual([products[0]]);
  expect(filterByTab(products, '')).toEqual(products);
});

it('reflete inclusões e remoções sem manter abas vazias', () => {
  expect(buildTabs([])).toMatchObject([{ label: 'Todos', count: 0 }]);
  expect(buildTabs([item('a', 'Nova')]).map(t => t.label)).toEqual(['Todos', 'Nova']);
});
