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
import Commission from './Commission';
import { commissionCsv, detailCsv } from './CommissionExport';
const person = {
  user_id: '1',
  name: 'Ana',
  role: 'MANAGER',
  rule_label: '5,5% · por pessoa',
  orders: 0,
  base: -10,
  commission: -0.55,
  gross_commission: 0,
  returns_commission: 0.55,
  effective_percent: 5.5,
};
const result = {
  kpis: {
    ...person,
    staff_count: 1,
    unassigned_sales: 0,
    unassigned_orders: 0,
  },
  delta: {},
  grain: 'day',
  series: [{ stamp: '2026-01-01', commission: -0.55 }],
  by_staff: [person],
  options: { role: { MANAGER: 'Gerente' } },
  has_rules: true,
};
const entry = {
  order_number: 42,
  type: 'RETURN' as const,
  channel: 'MESA' as const,
  created_at: '2026-01-01T04:00Z',
  base: -10,
  commission: -0.55,
  percent: 5.5,
};
afterEach(() => {
  cleanup();
  rpc.mockReset();
  auth.activeRole = 'MANAGER';
  auth.storePermissions = ['view_reports'];
  document.documentElement.className = '';
  history.replaceState({}, '', '/');
});
it('protege as células e exporta valores locais', () => {
  const csv = commissionCsv([{ ...person, name: '=x"y' }]);
  expect(csv.startsWith('\uFEFFFuncionário;')).toBe(true);
  expect(csv).toContain(`"'=x""y"`);
  expect(csv).toContain('0,55;-0,55;5,50');
  expect(detailCsv([entry])).toContain('-10,00;5,50;-0,55');
});
it('recusa acesso sem permissão', () => {
  auth.storePermissions = [];
  history.replaceState({}, '', '/?report=commission');
  expect(render(<ReportsPage />).container.textContent).toBe('');
  expect(rpc).not.toHaveBeenCalled();
});
it.each(['OWNER', 'MANAGER'])(
  'mostra detalhes e limita o atalho para %s',
  async (role) => {
    auth.activeRole = role;
    history.replaceState({}, '', '/?report=commission');
    rpc
      .mockResolvedValueOnce({ data: result })
      .mockResolvedValueOnce({ data: { count: 1, rows: [entry] } });
    const v = render(<ReportsPage onConfigure={() => {}} />);
    const card = await v.findByLabelText('Ver detalhes de Ana');
    expect(Boolean(v.queryByText('Configurar regras'))).toBe(role === 'OWNER');
    expect(card.textContent).toContain('5,5% · por pessoa');
    expect(card.textContent).toContain('-R$');
    fireEvent.click(card);
    expect(await v.findByText('Devolução #42')).toBeTruthy();
    fireEvent.click(v.getByText('Fechar'));
    expect(v.queryByRole('dialog')).toBeNull();
  },
);
const view = () =>
  render(
    <Commission
      tenant="t"
      store="L"
      params={new URLSearchParams('report=commission')}
      change={() => {}}
    />,
  );
it('carrega, tenta de novo e explica o vazio', async () => {
  rpc
    .mockResolvedValueOnce({ error: {} })
    .mockResolvedValueOnce({
      data: {
        ...result,
        kpis: { ...result.kpis, staff_count: 0 },
        by_staff: [],
        has_rules: false,
      },
    });
  const v = view();
  expect(v.getByLabelText('Carregando comissão')).toBeTruthy();
  fireEvent.click(await v.findByText('Tentar de novo'));
  expect(await v.findByText('Nenhuma comissão neste período')).toBeTruthy();
});
it.each([360, 1280])(
  'lista uma página de funcionários em %i',
  async (width) => {
    Object.defineProperty(window, 'innerWidth', {
      value: width,
      configurable: true,
    });
    document.documentElement.className = width === 360 ? 'dark' : '';
    rpc.mockResolvedValue({
      data: {
        ...result,
        kpis: { ...result.kpis, staff_count: 51 },
        by_staff: Array.from({ length: 50 }, (_, i) => ({
          ...person,
          user_id: String(i),
        })),
      },
    });
    const v = view();
    expect(await v.findByText('Próxima')).toBeTruthy();
    expect(v.getAllByLabelText('Ver detalhes de Ana')).toHaveLength(50);
  },
);
