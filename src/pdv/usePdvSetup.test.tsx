// @vitest-environment happy-dom
import { afterEach, expect, it, vi } from 'vitest';
import { cleanup, render, renderHook, screen, waitFor } from '@testing-library/react';
import { usePdvSetup } from './usePdvSetup';
import { PdvRegistersSection } from '../components/establishment/pdv/PdvRegistersSection';
import { useAppearanceAccess } from './appearance/access';

const migration = vi.hoisted(() => vi.fn());
vi.mock('./cutover', () => ({ migration }));
vi.mock('../lib/supabase', () => ({ supabase: { rpc: async () => ({ data: true }) } }));
vi.mock('../repositories/tenantModuleRepository', () => ({
  tenantModuleRepository: {
    getForTenant: async () => ({ available: true, modules: [{ key: 'pos', enabled: true }] }),
  },
}));
vi.mock('../context/ToastContext', () => ({ useToast: () => ({}) }));
vi.mock('../components/establishment/pdv/CashAdmin', () => ({ CashAdmin: () => 'Histórico' }));
vi.mock('../components/establishment/pdv/CashRulesPanel', () => ({
  CashRulesPanel: () => <div>Regras</div>,
}));
vi.mock('../components/establishment/pdv/ScalePanel', () => ({ ScalePanel: () => <div>Balança</div> }));
vi.mock('../components/establishment/pdv/PdvRegistersPanel', () => ({
  PdvRegistersPanel: () => <div>Aparelhos</div>,
}));
afterEach(cleanup);

it.each(['enabled', 'preparing', 'hidden', 'error'])('acesso em %s', async (mode) => {
  if (mode === 'error') migration.mockRejectedValue(new Error());
  else migration.mockResolvedValue({ enabled: mode === 'enabled', allowlisted: mode === 'preparing' });
  const hook = renderHook(() => usePdvSetup('a', 'OWNER'));
  const appearance = renderHook(() => useAppearanceAccess('a', 'MANAGER'));
  render(<PdvRegistersSection tenantId="a" role="MANAGER" />);
  const visible = mode === 'preparing' || mode === 'enabled';
  await waitFor(() => {
    expect(hook.result.current).toBe(visible ? mode : 'hidden');
    expect(appearance.result.current).toBe(visible);
  });
  expect(Boolean(screen.queryByText('Aparelhos'))).toBe(visible);
  expect(Boolean(screen.queryByText(/Histórico/))).toBe(mode === 'enabled');
  for (const label of [/Preparando o PDV novo/, /^Regras$/, /Balança/])
    expect(Boolean(screen.queryByText(label))).toBe(mode === 'preparing');
});
