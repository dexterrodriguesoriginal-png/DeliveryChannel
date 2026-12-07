// @vitest-environment happy-dom
import React from 'react';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  auth: {
    activeRole: 'OWNER' as string,
    activeTenant: { id: '11111111-1111-4111-8111-111111111111', name: 'Loja', slug: 'loja', businessType: 'RESTAURANTE' } as object | null,
    storePermissions: null as string[] | null,
    storeTools: { waiter: false, kitchen: true },
    refreshStoreAccess: vi.fn(async () => {}),
  },
  modules: ['delivery', 'pickup', 'pos'] as string[],
  order: null as string[] | null,
  saveOrder: vi.fn(),
  showToast: vi.fn(),
}));

vi.mock('../../../context/AuthContext', () => ({ useAuth: () => mocks.auth }));
vi.mock('../../../context/ToastContext', () => ({ useToast: () => ({ showToast: mocks.showToast }) }));
vi.mock('../../../lib/supabase', () => {
  const chain: Record<string, unknown> = {};
  chain.select = () => chain;
  chain.eq = () => chain;
  chain.then = (resolve: (v: unknown) => void) => resolve({ count: 0, error: null });
  return { supabase: { from: () => chain, rpc: vi.fn() }, isSupabaseConfigured: false };
});
vi.mock('../../../repositories/tenantModuleRepository', () => ({
  tenantModuleRepository: {
    getForTenant: async () => ({ available: true, modules: mocks.modules.map(key => ({ key, enabled: true })) }),
    setEnabled: vi.fn(),
  },
}));
vi.mock('../../../repositories/storeToolsRepository', () => ({
  storeToolsRepository: {
    getState: async () => ({ available: true, entitlements: new Map(), order: mocks.order, orderSource: mocks.order ? 'server' : 'none' }),
    saveOrder: (...args: unknown[]) => mocks.saveOrder(...args),
    setActivation: vi.fn(),
  },
}));

import { Sidebar } from '../Sidebar';

const renderSidebar = (props: Partial<React.ComponentProps<typeof Sidebar>> = {}) =>
  render(<Sidebar currentTab="est-dashboard" onSelectTab={vi.fn()} onSelectRoute={vi.fn()} {...props} />);

const myToolIds = () => within(screen.getByTestId('my-tools-list')).queryAllByRole('listitem').map(li => li.getAttribute('data-testid'));

describe('Sidebar — Minhas ferramentas', () => {
  beforeEach(() => {
    localStorage.clear();
    mocks.auth.activeRole = 'OWNER';
    mocks.auth.storeTools = { waiter: false, kitchen: true };
    mocks.modules = ['delivery', 'pickup', 'pos'];
    mocks.order = null;
    mocks.saveOrder.mockReset();
    // Como o servidor: a ordem gravada é a que volta na próxima leitura.
    mocks.saveOrder.mockImplementation(async (_tenant: string, items: string[]) => { mocks.order = items; return 'server'; });
    mocks.showToast.mockReset();
  });
  afterEach(() => cleanup());

  it('fica logo abaixo do Dashboard e lista só as ferramentas ligadas, sem repetir nos grupos', async () => {
    renderSidebar();
    const section = await screen.findByTestId('my-tools-section');
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-pdv', 'my-tool-kitchen', 'my-tool-drivers']));

    const dashboard = screen.getByRole('button', { name: 'Dashboard' });
    const vendas = screen.getByText('VENDAS');
    // Ordem no documento: Dashboard → Minhas ferramentas → VENDAS
    expect(dashboard.compareDocumentPosition(section) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(section.compareDocumentPosition(vendas) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    // Nada de duplicata: Frota e Cozinha só existem em Minhas ferramentas; Ferramentas saiu de Gestão.
    expect(screen.getAllByText('Frota & Entregadores')).toHaveLength(1);
    expect(screen.getAllByText('Cozinha (KDS)')).toHaveLength(1);
    expect(screen.queryByRole('button', { name: 'Ferramentas' })).toBeNull();
    // Cardápio, Design, Financeiro e Equipe continuam nos seus grupos.
    for (const label of ['Cardápio / Produtos', 'Design do App', 'Financeiro & Taxas', 'Equipe & Permissões']) {
      expect(within(section).queryByText(label)).toBeNull();
      expect(screen.getByText(label)).toBeTruthy();
    }
    // Loja de ferramentas fixa no fim da seção.
    const store = within(section).getByTestId('my-tools-store');
    expect(myToolIds().length).toBe(3);
    expect(screen.getByTestId('my-tools-list').compareDocumentPosition(store) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('a Cozinha segue a ferramenta (store_tools), não o módulo kds', async () => {
    mocks.modules = ['pickup', 'kds'];
    mocks.auth.storeTools = { waiter: false, kitchen: false };
    renderSidebar();
    await screen.findByTestId('my-tools-section');
    await waitFor(() => expect(screen.queryByTestId('my-tools-empty')).toBeTruthy());
    expect(screen.queryByText('Cozinha (KDS)')).toBeNull();
  });

  it('respeita a ordem salva da loja', async () => {
    mocks.order = ['drivers', 'kitchen', 'pdv'];
    renderSidebar();
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-drivers', 'my-tool-kitchen', 'my-tool-pdv']));
  });

  it('estado vazio convidativo leva para a Loja de ferramentas', async () => {
    mocks.modules = ['pickup'];
    mocks.auth.storeTools = { waiter: false, kitchen: false };
    const onSelectTab = vi.fn();
    renderSidebar({ onSelectTab });
    const empty = await screen.findByTestId('my-tools-empty');
    expect(empty.textContent).toContain('Você ainda não ligou ferramentas.');
    fireEvent.click(within(empty).getByRole('button', { name: /Ver loja de ferramentas/ }));
    expect(onSelectTab).toHaveBeenCalledWith('est-modules');
  });

  it('organizar: botões de subir/descer gravam a ordem da loja (preservando itens escondidos)', async () => {
    mocks.order = ['pdv', 'totem', 'kitchen', 'drivers'];
    renderSidebar();
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-pdv', 'my-tool-kitchen', 'my-tool-drivers']));
    fireEvent.click(screen.getByTestId('my-tools-organize'));
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Mover Frota & Entregadores para cima' })); });
    expect(mocks.saveOrder).toHaveBeenCalledWith('11111111-1111-4111-8111-111111111111', ['pdv', 'drivers', 'kitchen', 'totem']);
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-pdv', 'my-tool-drivers', 'my-tool-kitchen']));
  });

  it('arrastar e soltar grava a nova ordem', async () => {
    renderSidebar();
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-pdv', 'my-tool-kitchen', 'my-tool-drivers']));
    fireEvent.click(screen.getByTestId('my-tools-organize'));
    const dataTransfer = { setData: vi.fn(), effectAllowed: '', dropEffect: '' };
    const drivers = screen.getByTestId('my-tool-drivers');
    const pdv = screen.getByTestId('my-tool-pdv');
    await act(async () => { fireEvent.dragStart(drivers, { dataTransfer }); });
    await act(async () => { fireEvent.dragOver(pdv, { dataTransfer }); });
    // Pré-visualização ao vivo antes de soltar.
    expect(myToolIds()).toEqual(['my-tool-drivers', 'my-tool-pdv', 'my-tool-kitchen']);
    await act(async () => { fireEvent.drop(pdv, { dataTransfer }); });
    expect(mocks.saveOrder).toHaveBeenCalledWith('11111111-1111-4111-8111-111111111111', ['drivers', 'pdv', 'kitchen']);
  });

  it('se o servidor recusar, a ordem volta e aparece um aviso', async () => {
    mocks.saveOrder.mockRejectedValue(new Error('negado'));
    renderSidebar();
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-pdv', 'my-tool-kitchen', 'my-tool-drivers']));
    fireEvent.click(screen.getByTestId('my-tools-organize'));
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Mover PDV / Caixa para baixo' })); });
    await waitFor(() => expect(mocks.showToast).toHaveBeenCalledWith(expect.objectContaining({ type: 'error' })));
    expect(myToolIds()).toEqual(['my-tool-pdv', 'my-tool-kitchen', 'my-tool-drivers']);
  });

  it('caixa não organiza nem vê a Loja de ferramentas', async () => {
    mocks.auth.activeRole = 'CASHIER';
    renderSidebar({ currentTab: 'est-orders' });
    await waitFor(() => expect(myToolIds()).toEqual(['my-tool-pdv']));
    expect(screen.queryByTestId('my-tools-organize')).toBeNull();
    expect(screen.queryByTestId('my-tools-store')).toBeNull();
  });
});
