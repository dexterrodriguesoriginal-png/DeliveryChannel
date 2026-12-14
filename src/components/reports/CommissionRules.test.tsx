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
import { CommissionRules } from './CommissionRules';
afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  rpc.mockReset();
});
it('oculta regras do gerente', () => {
  auth.activeRole = 'MANAGER';
  expect(render(<CommissionRules />).container.textContent).toBe('');
  expect(rpc).not.toHaveBeenCalled();
});
it('valida e confirma o percentual antes de salvar', async () => {
  auth.activeRole = 'OWNER';
  rpc
    .mockResolvedValueOnce({
      data: { rules: [], staff: [], roles: [], history: [] },
    })
    .mockResolvedValueOnce({ error: {} });
  const confirm = vi.fn().mockReturnValueOnce(false).mockReturnValue(true);
  vi.stubGlobal('confirm', confirm);
  const v = render(<CommissionRules />);
  fireEvent.click(await v.findByText('Padrão da loja'));
  expect(v.getByText(/não altera comissões passadas/)).toBeTruthy();
  const input = v.getByLabelText(/Percentual/);
  const save = v.getByText('Salvar regra') as HTMLButtonElement;
  fireEvent.change(input, { target: { value: '101' } });
  expect(save.disabled).toBe(true);
  fireEvent.change(input, { target: { value: '5,5' } });
  fireEvent.click(save);
  expect(confirm).toHaveBeenCalled();
  expect(rpc).toHaveBeenCalledTimes(1);
  fireEvent.click(save);
  expect(await v.findByRole('alert')).toBeTruthy();
  expect(rpc).toHaveBeenLastCalledWith(
    'save_commission_rule',
    expect.objectContaining({ p_percent: 5.5, p_include_delivery_fee: false }),
  );
});
