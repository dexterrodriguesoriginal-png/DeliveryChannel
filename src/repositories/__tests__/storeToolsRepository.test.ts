// @vitest-environment happy-dom
import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  rpc: vi.fn(),
  tables: {} as Record<string, { data: unknown; error: { code?: string; message?: string } | null }>,
}));

vi.mock('../../lib/supabase', () => ({
  isSupabaseConfigured: true,
  supabase: {
    rpc: (...args: unknown[]) => mocks.rpc(...args),
    from: (table: string) => {
      const result = () => mocks.tables[table] ?? { data: null, error: null };
      const chain: Record<string, unknown> = {};
      chain.select = () => chain;
      chain.eq = () => chain;
      chain.maybeSingle = async () => result();
      chain.then = (resolve: (v: unknown) => void) => resolve(result());
      return chain;
    },
  },
}));

import { sanitizeToolOrder, storeToolsRepository } from '../storeToolsRepository';

const TENANT = '11111111-1111-4111-8111-111111111111';
const missing = { code: 'PGRST205', message: 'relation does not exist' };

describe('storeToolsRepository — ordem de Minhas ferramentas', () => {
  beforeEach(() => {
    localStorage.clear();
    mocks.rpc.mockReset();
    mocks.tables = {};
  });

  it('limpa ids inválidos e repetidos', () => {
    expect(sanitizeToolOrder(['pdv', 'pdv', 'Bad Id', 7, 'kitchen'])).toEqual(['pdv', 'kitchen']);
    expect(sanitizeToolOrder('x')).toBeNull();
  });

  it('grava no servidor pela RPC (vale para a loja toda)', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: null });
    await expect(storeToolsRepository.saveOrder(TENANT, ['kitchen', 'pdv', 'kitchen'])).resolves.toBe('server');
    expect(mocks.rpc).toHaveBeenCalledWith('set_store_tool_menu_order', { p_tenant: TENANT, p_items: ['kitchen', 'pdv'] });
  });

  it('sem a migração, guarda neste navegador e lê de volta', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: missing });
    await expect(storeToolsRepository.saveOrder(TENANT, ['drivers', 'pdv'])).resolves.toBe('local');
    mocks.tables.store_tool_entitlements = { data: null, error: missing };
    mocks.tables.store_tool_menu_order = { data: null, error: missing };
    const state = await storeToolsRepository.getState(TENANT);
    expect(state).toMatchObject({ available: false, order: ['drivers', 'pdv'], orderSource: 'local' });
  });

  it('erro de permissão não é engolido (a tela desfaz a ordem)', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { code: '42501', message: 'TOOL_ORDER_FORBIDDEN' } });
    await expect(storeToolsRepository.saveOrder(TENANT, ['pdv'])).rejects.toBeTruthy();
    expect(localStorage.length).toBe(0);
  });

  it('lê direitos e ordem do servidor', async () => {
    mocks.tables.store_tool_entitlements = {
      data: [{ tool_key: 'kds', status: 'active', price_cents_snapshot: null, acquired_at: '2026-12-01T00:00:00Z', trial_ends_at: null, canceled_at: null, source: 'migration' },
        { tool_key: 'nao_existe', status: 'active' }],
      error: null,
    };
    mocks.tables.store_tool_menu_order = { data: { items: ['kitchen', 'pdv'] }, error: null };
    const state = await storeToolsRepository.getState(TENANT);
    expect(state.available).toBe(true);
    expect(state.order).toEqual(['kitchen', 'pdv']);
    expect(state.orderSource).toBe('server');
    expect([...state.entitlements.keys()]).toEqual(['kds']);
    expect(state.entitlements.get('kds')).toMatchObject({ status: 'active', priceCentsSnapshot: null, source: 'migration' });
  });

  it('ativação: RPC ausente vira TOOLS_UNAVAILABLE (o app usa o caminho antigo)', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'not found' } });
    await expect(storeToolsRepository.setActivation(TENANT, 'kds', true)).rejects.toMatchObject({ code: 'TOOLS_UNAVAILABLE' });
    mocks.rpc.mockResolvedValue({ data: { tool: 'waiter', enabled: true, alsoEnabled: ['dine_in'] }, error: null });
    await expect(storeToolsRepository.setActivation(TENANT, 'waiter', true)).resolves.toEqual({ alsoEnabled: ['dine_in'] });
  });
});
