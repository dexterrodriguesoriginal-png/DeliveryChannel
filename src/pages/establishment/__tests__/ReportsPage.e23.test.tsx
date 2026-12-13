// @vitest-environment happy-dom
import React from 'react';
import { render, cleanup, fireEvent, screen } from '@testing-library/react';
import { it, expect, vi, afterEach } from 'vitest';
import { ReportsPage } from '../ReportsPage';
const h = vi.hoisted(() => ({
  auth: {
    activeTenant: { id: 't', name: 'Loja' },
    activeRole: 'MANAGER',
    storePermissions: ['view_reports'],
  },
  rpc: vi.fn(),
  summary: vi.fn().mockResolvedValue(null),
}));
vi.mock('../../../lib/supabase', () => ({ supabase: { rpc: h.rpc } }));
vi.mock('../../../context/AuthContext', () => ({ useAuth: () => h.auth }));
vi.mock('../../../context/ToastContext', () => ({ useToast: () => ({}) }));
vi.mock('../../../repositories/orderRepository', () => ({
  orderRepository: { subscribeToOrders: vi.fn() },
}));
vi.mock('../../../repositories/reportsRepository', () => ({
  reportsRepository: { getReportsSummary: h.summary },
}));
vi.mock(
  '../../../components/establishment/waiter/WaiterPerformanceReport',
  () => ({ WaiterPerformanceReport: () => null }),
);
afterEach(() => {
  cleanup();
  history.replaceState(null, '', '/');
  document.documentElement.className = '';
  h.auth.activeRole = 'MANAGER';
  h.auth.storePermissions = ['view_reports'];
});
it('keeps overview as default', async () => {
  render(<ReportsPage />);
  screen.getByText('Relatórios & Inteligência de Vendas');
  expect(h.summary).toHaveBeenCalled();
  expect(h.rpc).not.toHaveBeenCalled();
});
it.each(['CASHIER', 'MANAGER'])('hides for %s without permission', (role) => {
  history.replaceState(null, '', '/?report=sales');
  h.auth.activeRole = role;
  h.auth.storePermissions = [];
  render(<ReportsPage />);
  expect(screen.queryByText('Vendas')).toBeNull();
  expect(h.rpc).not.toHaveBeenCalled();
});
const data = {
  kpis: {
    revenue: 15,
    orders: 1,
    average_ticket: 15,
    items_per_sale: 1,
    returns: 0,
    net_revenue: 15,
    customers: 0,
  },
  delta: {},
  series: [{ stamp: '2026-05-01', revenue: 15 }],
  by_category: [],
  by_payment: [],
  by_channel: [],
  top_products: [],
  operators: [],
  detail: [],
};
it('loads, retries, shows empty and refreshes on history', async () => {
  history.replaceState(null, '', '/?report=sales');
  let reject!: () => void;
  h.rpc
    .mockImplementationOnce(
      () =>
        new Promise((_, fail) => {
          reject = () => fail(new Error());
        }),
    )
    .mockResolvedValueOnce({ data: { ...data, kpis: { orders: 0 } } })
    .mockResolvedValueOnce({ data });
  render(<ReportsPage />);
  await screen.findByLabelText('Carregando vendas');
  reject();
  fireEvent.click(await screen.findByText('Tentar de novo'));
  await screen.findByText('Nenhuma venda neste período');
  history.pushState(null, '', '/?report=sales&period=today');
  fireEvent.popState(window);
  await screen.findByText('Ver detalhes');
});
it.each([
  [360, 'dark'],
  [1440, ''],
] as const)('renders sales at %i', async (width, theme) => {
  Object.defineProperty(window, 'innerWidth', {
    configurable: true,
    value: width,
  });
  document.documentElement.className = theme;
  h.rpc.mockResolvedValue({ data });
  render(<ReportsPage />);
  fireEvent.click(screen.getByText('Vendas'));
  await screen.findByText('Receita líquida');
  screen.getByRole('img', { name: /Receita/ });
  expect(screen.queryByRole('table')).toBeNull();
  expect(location.search).toContain('report=sales');
});
it('exports every filtered page and opens browser print', async () => {
  history.replaceState(null, '', '/?report=sales&channel=MESA');
  const sale = (order_number: number) => ({
    order_number,
    created_at: '2026-04-01T00:00Z',
    operator: null,
    methods: ['PIX'],
    channel: 'MESA',
    total_amount: 1,
  });
  const result = { ...data, kpis: { ...data.kpis, orders: 51, revenue: 51 } };
  h.rpc
    .mockResolvedValueOnce({
      data: {
        ...result,
        detail: Array.from({ length: 50 }, (_, i) => sale(i + 1)),
      },
    })
    .mockResolvedValueOnce({ data: { ...result, detail: [sale(51)] } });
  const blob = vi.spyOn(URL, 'createObjectURL').mockReturnValue('blob:test');
  const click = vi
    .spyOn(HTMLAnchorElement.prototype, 'click')
    .mockImplementation(() => {});
  const print = vi.fn();
  vi.stubGlobal('print', print);
  try {
    render(<ReportsPage />);
    fireEvent.click(await screen.findByText('Exportar CSV'));
    await vi.waitFor(() => expect(click).toHaveBeenCalled());
    expect(h.rpc).toHaveBeenLastCalledWith(
      'report_sales',
      expect.objectContaining({ p_filters: { page: 2, channel: 'MESA' } }),
    );
    expect(
      (await (blob.mock.calls[0][0] as Blob).text()).split('\r\n'),
    ).toHaveLength(52);
    fireEvent.click(screen.getByText('Imprimir / Salvar como PDF'));
    expect(print).toHaveBeenCalled();
  } finally {
    blob.mockRestore();
    click.mockRestore();
    vi.unstubAllGlobals();
  }
});
