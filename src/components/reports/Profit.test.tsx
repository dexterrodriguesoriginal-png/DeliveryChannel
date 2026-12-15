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
import Profit from './Profit';
import type { ProfitRow } from '../../repositories/profitability';
const item: ProfitRow = {
  product_id: 'p',
  photo: null,
  name: 'Café',
  quantity: 2,
  revenue: 4,
  cost: 6,
  profit: -2,
  margin_percent: -50,
  cost_coverage_percent: 100,
  origin: 'ESTIMATED',
};
const data = {
  count: 1,
  rows: [item],
  low_margin: [],
  options: {},
  series: [item],
  delta: {},
  kpis: {
    ...item,
    low_margin_count: 1,
    zero_or_missing_cost_products: 0,
    returns_revenue: 0,
    damaged_cost: 0,
    coverage_by_origin: { SALE: 0, HISTORY: 0, ESTIMATED: 4, NONE: 0 },
  },
};
afterEach(() => {
  cleanup();
  rpc.mockReset();
  auth.activeRole = 'MANAGER';
  document.documentElement.className = '';
  history.replaceState({}, '', '/');
  vi.unstubAllGlobals();
});
it('round trips profitability and isolates unrelated keys', () => {
  const p = new URLSearchParams('report=cash&status=OPEN');
  const q = updateParams(p, {
    ...switchReport(p, 'profit'),
    view: 'CUSTOMER',
    category_id: 'c',
    product_id: 'p',
    channel: 'MESA',
    low_margin: '15',
  });
  expect(readFilters(new URLSearchParams(q.toString())).query.filters).toEqual({
    view: 'CUSTOMER',
    category_id: 'c',
    product_id: 'p',
    channel: 'MESA',
    low_margin: '15',
  });
  expect(updateParams(q, switchReport(q, 'sales')).has('low_margin')).toBe(
    false,
  );
});
it.each(['MANAGER', 'OWNER'])('limits profitability for %s', async (role) => {
  auth.activeRole = role;
  history.replaceState(
    {},
    '',
    '/?report=' + (role === 'OWNER' ? 'profit' : 'stock'),
  );
  rpc.mockResolvedValue({ error: true });
  const ui = render(<ReportsPage />);
  for (const label of ['Visão geral', 'Vendas', 'Caixa', 'Comissão', 'Estoque'])
    expect(ui.getByRole('button', { name: label })).toBeTruthy();
  expect(!!ui.queryByRole('button', { name: 'Rentabilidade' })).toBe(
    role === 'OWNER',
  );
  await ui.findByText('Tentar de novo');
  expect(rpc.mock.calls[0][0]).toBe(
    role === 'OWNER' ? 'report_profitability' : 'report_stock',
  );
});
const page = () =>
  render(
    <Profit
      tenant="t"
      store="Loja"
      params={new URLSearchParams('report=profit')}
      change={vi.fn()}
    />,
  );
it('retries after errors and handles empty results', async () => {
  rpc
    .mockResolvedValueOnce({ error: true })
    .mockResolvedValue({ data: { ...data, count: 0, rows: [] } });
  const ui = page();
  expect(ui.getByRole('status')).toBeTruthy();
  fireEvent.click(await ui.findByText('Tentar de novo'));
  expect(await ui.findByText(/Sem vendas/)).toBeTruthy();
});
it.each([360, 1280])('renders cards and charts at %i', async (width) => {
  vi.stubGlobal('innerWidth', width);
  if (width === 360) document.documentElement.className = 'dark';
  const many = width > 360;
  const rows = many
    ? [
        item,
        ...Array.from({ length: 49 }, (_, i) => ({
          ...item,
          name: 'Sem foto ' + i,
          origin: 'NONE',
          profit: null,
          cost: null,
          margin_percent: null,
        })),
      ]
    : [item];
  rpc.mockResolvedValue({
    data: {
      ...data,
      count: many ? 51 : 1,
      rows,
      kpis: { ...data.kpis, cost_coverage_percent: many ? 30 : 100 },
    },
  });
  const ui = page();
  expect(
    await ui.findByRole('button', { name: 'Ver detalhes de Café' }),
  ).toBeTruthy();
  expect(ui.getByRole('img', { name: /Receita por origem/ })).toBeTruthy();
  expect(ui.getAllByText('Estimado').length).toBeGreaterThan(0);
  expect(ui.getByText(/Margem -50,0%/)).toBeTruthy();
  expect(!!ui.queryByRole('note')).toBe(many);
  if (many) {
    expect(ui.getAllByText(/Cadastre o custo/)).toHaveLength(49);
    expect(ui.getByText('Próxima')).toBeTruthy();
  }
});
it('opens sale lines and closes with Escape', async () => {
  rpc.mockResolvedValueOnce({ data }).mockResolvedValueOnce({
    data: {
      count: 1,
      totals: item,
      rows: [
        {
          ...item,
          order_number: 7,
          created_at: '2026-12-08T03:00Z',
          channel: 'MESA',
          unit_cost: 3,
          origin_label: 'Estimado pelo custo de 08/12',
          restocked: false,
        },
      ],
    },
  });
  const ui = page();
  fireEvent.click(
    await ui.findByRole('button', { name: 'Ver detalhes de Café' }),
  );
  expect(await ui.findByText(/Estimado pelo custo/)).toBeTruthy();
  fireEvent.keyDown(ui.getByRole('dialog'), { key: 'Escape' });
  expect(ui.queryByRole('dialog')).toBeNull();
});
import { profitCsv, lineCsv } from './ProfitExport';
it('exports safe pt-BR CSV for both levels', () => {
  const csv = profitCsv([{ ...item, name: '=a;"b"' }]);
  expect(csv.startsWith('\uFEFFNome;')).toBe(true);
  expect(csv).toContain('"\'=a;""b"""');
  expect(csv).toContain(';4,00;6,00;-2,00;-50,0;100,0;"Estimado"');
  const detail = lineCsv([
    {
      ...item,
      order_number: 9,
      created_at: '2026-12-08T02:59:00Z',
      channel: 'MESA',
      restocked: false,
      unit_cost: 3.125,
      origin_label: 'Estimado',
    },
  ]);
  expect(detail).toContain('07/12/2026');
  expect(detail).toContain('Devolução com avaria;2,000;4,00;3,1250');
});
