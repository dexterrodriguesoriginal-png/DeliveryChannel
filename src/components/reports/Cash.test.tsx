// @vitest-environment happy-dom
import React from 'react';
import { vi, it, expect, afterEach } from 'vitest';
import { cleanup, render, fireEvent } from '@testing-library/react';
import Cash from './Cash';
import { ReportsPage } from '../../pages/establishment/ReportsPage';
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
vi.mock('./Sales', () => ({ default: () => <p>Dados de vendas</p> }));
afterEach(() => {
  cleanup();
  rpc.mockReset();
  document.documentElement.className = '';
  auth.storePermissions = ['view_reports'];
  history.replaceState({}, '', '/');
});
const s = {
  id: '1',
  register: '1 · Loja',
  operator_name: 'Ana',
  opened_at: '2026-05-01',
  status: 'CLOSED',
  opening_float: 0,
  total: 5,
  supply: 0,
  withdrawal: 0,
  return_total: 0,
  expected: { CASH: 5 },
  events: [],
};
const data = {
  count: 1,
  sessions: [s],
  kpis: {
    balance: 5,
    inflow: 5,
    outflow: 0,
    cash_balance: 5,
    closing_difference: 0,
    sessions_pending: 1,
    shortage: 0,
    overage: 0,
    opening: 0,
  },
  delta: {},
  series: [],
  by_method: [],
};
const tab = () =>
  render(
    <Cash
      tenant="t"
      store="Loja"
      change={() => {}}
      params={new URLSearchParams('report=cash&status=PENDING')}
    />,
  );
it('loads, retries and displays empty results', async () => {
  rpc
    .mockRejectedValueOnce(Error())
    .mockResolvedValueOnce({ data: { ...data, count: 0, sessions: [] } });
  const v = tab();
  v.getByRole('status');
  fireEvent.click(await v.findByText('Tentar de novo'));
  await v.findByText(/Nenhum movimento/);
  expect(rpc.mock.calls[0][1].p_filters).toEqual({ status: 'CLOSED', page: 1 });
  expect(v.queryByText('Canal')).toBeNull();
});
for (const [status, can, denied] of [
  ['CLOSED', true, false],
  ['CLOSED', false, false],
  ['OPEN', true, false],
  ['RECONCILED', true, false],
  ['CLOSED', true, true],
] as const) {
  it('checks E17 ' + [status, can, denied], async () => {
    document.documentElement.className = can ? 'dark' : '';
    (window as unknown as import('happy-dom').Window).happyDOM.setViewport({
      width: can ? 360 : 1280,
      height: 800,
    });
    rpc
      .mockResolvedValueOnce({
        data: { ...data, sessions: [{ ...s, status }] },
      })
      .mockResolvedValueOnce({ data: { view: true, reconcile: can } })
      .mockResolvedValueOnce(
        denied
          ? { error: { message: 'FORBIDDEN' } }
          : { data: { ...s, status } },
      );
    const v = tab();
    fireEvent.click(await v.findByText('Ana'));
    v.getByRole('dialog');
    await v.findByText(
      denied ? /Detalhes indisponíveis/ : /Movimentos do turno/,
    );
    if (can && !denied && status === 'CLOSED') {
      fireEvent.click(v.getByText('Conciliar'));
      rpc
        .mockResolvedValueOnce({ data: { status: 'RECONCILED' } })
        .mockResolvedValueOnce({ data });
      fireEvent.click(v.getByText('Confirmar conciliação'));
      expect(rpc.mock.calls[3][0]).toBe('reconcile_cash_session');
      await v.findByText('Saldo do período');
    } else expect(v.queryByText('Conciliar')).toBeNull();
  });
}
it('keeps overview and sales navigation and gates reports', async () => {
  history.replaceState({}, '', '/?report=cash');
  auth.storePermissions = [];
  const v = render(<ReportsPage />);
  expect(v.queryByText('Caixa')).toBeNull();
  auth.storePermissions = ['view_reports'];
  rpc.mockResolvedValue({ data });
  v.rerender(<ReportsPage />);
  v.getByText('Visão geral');
  expect(v.getByText('Caixa').getAttribute('aria-pressed')).toBe('true');
  fireEvent.click(v.getByText('Vendas'));
  await v.findByText('Dados de vendas');
  expect(location.search).toContain('report=sales');
});
