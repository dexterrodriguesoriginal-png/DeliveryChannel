// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';

const h = vi.hoisted(() => ({
  role: { v: 'OWNER' },
  modules: { v: new Set<string>(['dine_in', 'delivery', 'pickup']) },
  tools: { v: { waiter: true, kitchen: false } },
  setActivation: vi.fn(),
  setTool: vi.fn(),
  setEnabled: vi.fn(),
  showToast: vi.fn(),
}));
vi.mock('../../../lib/supabase', () => ({ isSupabaseConfigured: true, supabase: {} }));
vi.mock('../../../context/AuthContext', () => ({
  useAuth: () => ({
    activeTenant: { id: '11111111-1111-4111-8111-111111111111', slug: 'loja', name: 'Loja' }, activeRole: h.role.v,
    storePermissions: null, storeTools: h.tools.v, refreshStoreAccess: async () => {},
  }),
}));
vi.mock('../../../context/ToastContext', () => ({ useToast: () => ({ showToast: h.showToast }) }));
vi.mock('../../../hooks/useModules', () => ({
  useModules: () => ({
    available: true, loading: false, modules: h.modules.v, refresh: vi.fn(async () => {}), checkCanDisable: vi.fn(),
    isModuleEnabled: (key: string) => h.modules.v.has(key),
  }),
}));
vi.mock('../../../repositories/tenantModuleRepository', () => ({
  tenantModuleRepository: { getForTenant: async () => ({ businessType: 'BAR', modules: [] }), setEnabled: h.setEnabled, applyPreset: vi.fn() },
}));
vi.mock('../../../repositories/storeTeamRepository', () => ({ storeTeamRepository: { setTool: h.setTool } }));
vi.mock('../../../repositories/storeToolsRepository', () => ({
  storeToolsRepository: {
    getState: async () => ({ available: true, entitlements: new Map(), order: null, orderSource: 'none' }),
    setActivation: (...args: unknown[]) => h.setActivation(...args),
    saveOrder: vi.fn(),
  },
}));

import { ModulesPage } from '../ModulesPage';
import { BackendError } from '../../../lib/backend';

const TENANT = '11111111-1111-4111-8111-111111111111';
beforeEach(() => {
  h.role.v = 'OWNER';
  h.modules.v = new Set(['dine_in', 'delivery', 'pickup']);
  h.tools.v = { waiter: true, kitchen: false };
  h.setActivation.mockReset().mockResolvedValue({ alsoEnabled: [] });
  h.setTool.mockReset().mockResolvedValue(undefined);
  h.setEnabled.mockReset().mockResolvedValue(undefined);
  h.showToast.mockReset();
});
afterEach(cleanup);

const card = (key: string) => screen.getByTestId(`tool-card-${key}`);

describe('Loja de ferramentas', () => {
  it('mostra catálogo por categoria com status, descrição e preço em breve', async () => {
    const { container } = render(<ModulesPage onNavigate={vi.fn()} />);
    await screen.findByTestId('tools-page');
    expect(screen.getByRole('heading', { level: 1 }).textContent).toContain('Monte a operação da sua loja');
    expect(container.textContent).toContain('Loja de ferramentas');
    expect(container.textContent).not.toMatch(/\bM[óo]dulos?\b/i);
    for (const id of ['caixa', 'salao', 'cozinha', 'entrega', 'marketing', 'inteligencia']) expect(screen.getByTestId(`tools-group-${id}`)).toBeTruthy();

    expect(within(card('dine_in')).getByTestId('tool-status').textContent).toBe('Ativo');
    expect(within(card('totem')).getByTestId('tool-status').textContent).toBe('Disponível');
    expect(within(card('kds')).getByTestId('tool-status').textContent).toBe('Disponível');
    for (const key of ['whatsapp', 'marketplace', 'purchasing', 'reservations', 'credit_tab', 'scale_labels', 'sales_intelligence', 'fiscal']) {
      expect(within(card(key)).getByTestId('tool-status').textContent).toBe('Em breve');
      expect(within(card(key)).queryByRole('switch')).toBeNull();
    }
    expect(within(card('pos')).getByTestId('tool-price').textContent).toBe('Preço em breve');
    expect(screen.getAllByRole('heading', { name: 'Garçom' })).toHaveLength(1);
  });

  it('pacotes Salão completo e Autoatendimento completo (KDS inclui a TV de chamada)', async () => {
    render(<ModulesPage />);
    const salao = await screen.findByTestId('bundle-salao_completo');
    expect(salao.textContent).toMatch(/Mesas e QR Code/);
    expect(salao.textContent).toMatch(/Garçom/);
    expect(salao.textContent).toMatch(/Cozinha/);
    const auto = screen.getByTestId('bundle-autoatendimento_completo');
    for (const label of ['Totem', 'PDV / Caixa', 'Cozinha', 'TV de chamada']) expect(auto.textContent).toContain(label);
    expect(auto.textContent).toContain('Preço em breve');
  });

  it('ligar um pacote liga só o que falta, pela ativação única', async () => {
    render(<ModulesPage />);
    fireEvent.click(await screen.findByTestId('bundle-enable-autoatendimento_completo'));
    await waitFor(() => expect(h.setActivation).toHaveBeenCalledTimes(3));
    expect(h.setActivation.mock.calls.map(call => call[1])).toEqual(['totem', 'pos', 'kds']);
  });

  it('Habilitar a Cozinha usa a ativação única (KDS + TV)', async () => {
    render(<ModulesPage />);
    const kds = await screen.findByTestId('tool-card-kds');
    fireEvent.click(within(kds).getByRole('switch', { name: 'Ativar Cozinha (KDS)' }));
    await waitFor(() => expect(h.setActivation).toHaveBeenCalledWith(TENANT, 'kds', true));
  });

  it('sem a migração, cai nas RPCs antigas (Garçom liga Mesas junto)', async () => {
    h.modules.v = new Set(['delivery']);
    h.tools.v = { waiter: false, kitchen: false };
    h.setActivation.mockRejectedValue(new BackendError('TOOLS_UNAVAILABLE', 'sem migração'));
    render(<ModulesPage />);
    const waiter = await screen.findByTestId('tool-card-waiter');
    expect(within(waiter).getByTestId(`tool-requires-waiter`).textContent).toMatch(/Mesas e QR Code/);
    fireEvent.click(within(waiter).getByRole('switch', { name: /Ativar Garçom/ }));
    await waitFor(() => expect(h.setTool).toHaveBeenCalledWith(TENANT, 'waiter', true));
    expect(h.setEnabled).toHaveBeenCalledWith(TENANT, 'dine_in', true);
  });

  it('cartão ativo abre a ferramenta e o rótulo Habilitado fica verde', async () => {
    const onNavigate = vi.fn();
    render(<ModulesPage onNavigate={onNavigate} />);
    const dineIn = await screen.findByTestId('tool-card-dine_in');
    expect(within(dineIn).getByTestId('tool-enable-label').className).toContain('text-emerald-700');
    fireEvent.click(within(dineIn).getByTestId('tool-open-mesas-qr'));
    expect(onNavigate).toHaveBeenCalledWith('est-mesas-qr');
  });

  it('gerente vê a loja em modo leitura', async () => {
    h.role.v = 'MANAGER';
    render(<ModulesPage />);
    const waiter = await screen.findByTestId('tool-card-waiter');
    const sw = within(waiter).getByRole('switch', { name: /Desativar Garçom/ }) as HTMLButtonElement;
    expect(sw.disabled).toBe(true);
    fireEvent.click(sw);
    expect(h.setActivation).not.toHaveBeenCalled();
  });
});
