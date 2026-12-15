// @vitest-environment happy-dom
import React from 'react';
import { vi, it, expect, afterEach } from 'vitest';
import { cleanup, render, fireEvent } from '@testing-library/react';
const { rpc, auth } = vi.hoisted(() => ({
  rpc: vi.fn(),
  auth: {
    activeTenant: { id: 't', name: 'Loja' },
    activeRole: 'MANAGER',
    storePermissions: ['view_reports'],
  },
}));
vi.mock('../../lib/supabase', () => ({
  isSupabaseConfigured: true,
  supabase: { rpc },
}));
vi.mock('../../context/AuthContext', () => ({ useAuth: () => auth }));
import { ReportsPage } from '../../pages/establishment/ReportsPage';
import { readFilters, switchReport, updateParams } from './Filters';
import { stockCsv, bookCsv } from './StockExport';
import { ProductGrid } from '../../pdv/sale/ProductGrid';
import type { Product } from '../../pdv/sale/pdvCatalogApi';
import type { Balance, Movement } from '../../repositories/stockReport';
const item: Balance = {
  id: '1',
  name: 'Café',
  location: 'Loja',
  location_id: 'a',
  unit: 'kg',
  available: 1.234,
  physical: 2,
  reserved: 0,
  blocked: 0,
  min_stock: 2,
  cost_price: 10,
  value: 20,
  sold_qty: 2,
  coverage_days: null,
  status: 'BELOW_MINIMUM',
  last_movement_at: null,
  image_url: null,
  category: null,
  sku: null,
};
const data = {
  count: 1,
  products: [item],
  critical: [],
  by_group: { SALE: 2 },
  series: [{ stamp: '2026-01-01', entries: 1, sales: 2, losses: 0 }],
  kpis: {
    active_skus: 1,
    inventory_value: 20,
    below_minimum: 1,
    out_of_stock: 0,
    entries_qty: 1,
    sales_qty: 2,
    losses_qty: 0,
    losses_value: 0,
    returns_qty: 0,
    adjustments_qty: 0,
  },
  delta: {},
  options: {},
};
afterEach(() => {
  cleanup();
  rpc.mockReset();
  auth.storePermissions = ['view_reports'];
  document.documentElement.className = '';
  history.replaceState({}, '', '/');
});
it('round trips stock URL without sending cash status', () => {
  const p = new URLSearchParams('report=cash&status=PENDING');
  const q = updateParams(p, {
    ...switchReport(p, 'stock'),
    location_id: 'l',
    movement_group: 'LOSS',
    category_id: 'c',
    product_id: 'p',
  });
  expect(readFilters(new URLSearchParams(q.toString())).query.filters).toEqual({
    location_id: 'l',
    movement_group: 'LOSS',
    category_id: 'c',
    product_id: 'p',
  });
});
it('quotes pt-BR CSV fields and protects formulas', () => {
  const csv = stockCsv([{ ...item, name: '=a;"b"' }]);
  expect(csv.startsWith('\uFEFFProduto;')).toBe(true);
  expect(csv).toContain('"\'=a;""b"""');
  expect(csv).toContain(';1,234;');
  expect(
    bookCsv([
      {
        created_at: '2026-01-01T03:00Z',
        type: 'VENDA',
        label: 'Venda',
        quantity: -2,
        previous_stock: 3,
        new_stock: 1,
        unit: 'kg',
        created_by_name: 'A',
        reason: '@x',
      } as Movement,
    ]),
  ).toContain('"\'@x"');
});
it('keeps unavailable and low weight PDV cards clickable', () => {
  const choose = vi.fn();
  const products = [0, 1.234, 3].map(
    (stock_quantity, i) =>
      ({
        stock_quantity,
        min_stock: 2,
        unit: 'kg',
        soldByWeight: true,
        name: 'Café' + i,
        id: String(i),
        codes: [],
        category: 'Bebidas',
        sku: '',
        listPriceCents: 100,
        priceCents: 100,
        categoryId: null,
        categoryImage: null,
        categoryColor: null,
        categoryOrder: 0,
        photo: null,
        groups: [],
      }) as Product,
  );
  const ui = render(
    <ProductGrid
      products={products}
      choose={choose}
      cursor={0}
      money={() => ''}
    />,
  );
  fireEvent.click(ui.getByText('Esgotado'));
  expect(choose).toHaveBeenCalledWith(products[0]);
  expect(ui.getByText('Últimas 1,234 kg')).toBeTruthy();
  expect(ui.queryByText(/Últimas 3/)).toBeNull();
});
it('hides reports without permission', () => {
  auth.storePermissions = [];
  history.replaceState({}, '', '/?report=stock');
  expect(render(<ReportsPage />).container.textContent).toBe('');
});
it.each([360, 1280])('renders stock cards and ledger at %i', async (width) => {
  Object.defineProperty(window, 'innerWidth', {
    value: width,
    configurable: true,
  });
  document.documentElement.className = width === 360 ? 'dark' : '';
  history.replaceState({}, '', '/?report=stock&status=BELOW_MINIMUM');
  rpc
    .mockResolvedValueOnce({ data })
    .mockResolvedValueOnce({ data: { rows: [], count: 0, totals: {} } });
  const ui = render(<ReportsPage />);
  expect(ui.getByRole('status')).toBeTruthy();
  fireEvent.click(await ui.findByLabelText('Ver movimentos de Café em Loja'));
  expect(await ui.findByText('Sem movimentos no período.')).toBeTruthy();
  expect(ui.queryByText('Abrir no Estoque')).toBeNull();
  expect(rpc.mock.calls[0][1].p_filters).toEqual({
    page: 1,
    status: 'BELOW_MINIMUM',
  });
});
it('retries, handles many and empty pages', async () => {
  history.replaceState({}, '', '/?report=stock');
  rpc
    .mockRejectedValueOnce(Error())
    .mockResolvedValueOnce({
      data: {
        ...data,
        count: 51,
        products: Array.from({ length: 50 }, (_, i) => ({
          ...item,
          id: String(i),
          status: 'OUT_OF_STOCK',
          available: 0,
        })),
      },
    })
    .mockResolvedValueOnce({ data: { ...data, count: 0, products: [] } });
  const ui = render(<ReportsPage />);
  fireEvent.click(await ui.findByText('Tentar de novo'));
  expect(await ui.findAllByLabelText(/Ver movimentos/)).toHaveLength(50);
  fireEvent.click(ui.getByText('Próxima'));
  expect(await ui.findByText('Nenhum produto encontrado.')).toBeTruthy();
});
