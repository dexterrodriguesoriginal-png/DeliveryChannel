import { describe, expect, it } from 'vitest';
import type { ModuleKey } from '../../modules';
import {
  BUILD_PHASE_ALL_TOOLS_FREE, canReorderTools, canToggleTools, canUseTab, decideToolAccess, isToolActivated,
  mergeToolNavOrder, moveToolNavId, orderToolNavItems, reorderToolNavIds, TOOL_NAV_TABS, visibleToolNavItems,
  type ToolAccessContext, type ToolEntitlement,
} from '../access';
import { getTool, TOOL_BUNDLES, TOOL_CATALOG, TOOL_STORE_CATEGORIES } from '../catalog';

const ctx = (over: Partial<ToolAccessContext> & { mods?: ModuleKey[] } = {}): ToolAccessContext => ({
  role: 'OWNER',
  permissions: null,
  storeTools: { waiter: false, kitchen: false },
  modules: new Set<ModuleKey>(over.mods ?? ['delivery', 'pickup', 'pos']),
  entitlements: null,
  ...over,
});

describe('catálogo da Loja de ferramentas', () => {
  it('tem as ferramentas "Em breve" pedidas e nenhuma delas pode ser ligada', () => {
    for (const key of ['whatsapp', 'marketplace', 'purchasing', 'reservations', 'credit_tab', 'scale_labels', 'sales_intelligence', 'fiscal'] as const) {
      expect(getTool(key).availability).toBe('soon');
      expect(decideToolAccess(key, ctx({ mods: ['credit_tab', 'weight', 'pos'] })).status).toBe('soon');
    }
  });

  it('Totem e Cozinha (com TV de chamada) são ferramentas reais do catálogo', () => {
    expect(getTool('totem').availability).toBe('ready');
    expect(getTool('kds').availability).toBe('ready');
    expect(getTool('kds').activation).toEqual({ kind: 'storeTool', tool: 'kitchen' });
    expect(TOOL_BUNDLES.find(b => b.id === 'autoatendimento_completo')?.extras.join(' ')).toMatch(/TV de chamada/);
  });

  it('pacotes Salão completo e Autoatendimento completo', () => {
    expect(TOOL_BUNDLES.find(b => b.id === 'salao_completo')?.tools).toEqual(['dine_in', 'waiter', 'kds']);
    expect(TOOL_BUNDLES.find(b => b.id === 'autoatendimento_completo')?.tools).toEqual(['totem', 'pos', 'kds']);
  });

  it('toda ferramenta tem categoria válida, descrição e preço ainda nulo', () => {
    const cats = new Set(TOOL_STORE_CATEGORIES.map(c => c.id));
    for (const tool of TOOL_CATALOG) {
      expect(cats.has(tool.category)).toBe(true);
      expect(tool.tagline.length).toBeGreaterThan(10);
      expect(tool.priceCents).toBeNull();
    }
  });
});

describe('decisão de acesso (fonte única)', () => {
  it('Cozinha segue store_tools.kitchen, não o módulo kds', () => {
    expect(decideToolAccess('kds', ctx({ mods: ['kds', 'pickup'] })).usable).toBe(false);
    expect(decideToolAccess('kds', ctx({ storeTools: { waiter: false, kitchen: true } })).usable).toBe(true);
  });

  it('Garçom exige Mesas e QR ligado', () => {
    const on = { waiter: true, kitchen: false };
    expect(isToolActivated('waiter', ctx({ storeTools: on }))).toBe(false);
    expect(isToolActivated('waiter', ctx({ storeTools: on, mods: ['dine_in'] }))).toBe(true);
  });

  it('na fase de construção nada fica bloqueado: adquirida = ligada', () => {
    expect(BUILD_PHASE_ALL_TOOLS_FREE).toBe(true);
    const canceled: ToolEntitlement = { status: 'canceled', priceCentsSnapshot: null, acquiredAt: null, trialEndsAt: null, canceledAt: '2026-01-01', source: 'toggle' };
    const d = decideToolAccess('pos', ctx({ entitlements: new Map([['pos', canceled]]) }));
    expect(d).toMatchObject({ entitled: true, activated: true, acquired: true, usable: true, status: 'active', entitlement: 'canceled' });
    const off = decideToolAccess('dine_in', ctx());
    expect(off).toMatchObject({ available: true, acquired: false, usable: false, status: 'available' });
  });

  it('dados de módulos indisponíveis mantêm o comportamento legado', () => {
    expect(decideToolAccess('delivery', ctx({ modules: null })).usable).toBe(true);
    expect(decideToolAccess('dine_in', ctx({ modules: null })).usable).toBe(false);
  });

  it('telas: permissão do papel + ferramenta', () => {
    const kitchenOn = { waiter: false, kitchen: true };
    expect(canUseTab('est-kitchen', ctx())).toBe(false);
    expect(canUseTab('est-kitchen', ctx({ storeTools: kitchenOn }))).toBe(true);
    expect(canUseTab('est-kitchen', ctx({ role: 'KITCHEN', storeTools: kitchenOn }))).toBe(true);
    expect(canUseTab('est-drivers', ctx({ mods: ['pickup'] }))).toBe(false);
    expect(canUseTab('est-finance', ctx({ role: 'CASHIER' }))).toBe(false);
    expect(canUseTab('est-products', ctx({ mods: [] }))).toBe(true);
  });

  it('só o dono liga; dono e gerente organizam', () => {
    expect(canToggleTools('OWNER')).toBe(true);
    expect(canToggleTools('MANAGER')).toBe(false);
    expect(canReorderTools('MANAGER')).toBe(true);
    expect(canReorderTools('CASHIER')).toBe(false);
  });
});

describe('Minhas ferramentas: itens e ordem', () => {
  const full = ctx({ mods: ['delivery', 'pickup', 'pos', 'dine_in', 'totem'], storeTools: { waiter: true, kitchen: true } });

  it('lista só ferramentas ligadas que o papel pode abrir', () => {
    expect(visibleToolNavItems(full, { hasDiningTables: true }).map(i => i.id)).toEqual(['pdv', 'salon', 'mesas-qr', 'garcom', 'kitchen', 'drivers', 'totem']);
    expect(visibleToolNavItems(full).map(i => i.id)).not.toContain('salon');
    expect(visibleToolNavItems({ ...full, role: 'KITCHEN' }).map(i => i.id)).toEqual(['kitchen']);
    expect(visibleToolNavItems(ctx({ mods: [] })).map(i => i.id)).toEqual([]);
  });

  it('as telas das ferramentas não se repetem nos grupos', () => {
    expect([...TOOL_NAV_TABS].sort()).toEqual(['est-drivers', 'est-kitchen', 'est-mesas-qr', 'est-salon']);
  });

  it('aplica a ordem salva; novos itens entram no fim; ids desconhecidos são ignorados', () => {
    const items = [{ id: 'pdv' }, { id: 'kitchen' }, { id: 'drivers' }, { id: 'totem' }];
    expect(orderToolNavItems(items, ['totem', 'xyz', 'pdv']).map(i => i.id)).toEqual(['totem', 'pdv', 'kitchen', 'drivers']);
    expect(orderToolNavItems(items, null).map(i => i.id)).toEqual(['pdv', 'kitchen', 'drivers', 'totem']);
  });

  it('sobe/desce e arrasta', () => {
    expect(moveToolNavId(['a', 'b', 'c'], 'b', -1)).toEqual(['b', 'a', 'c']);
    expect(moveToolNavId(['a', 'b', 'c'], 'c', 1)).toEqual(['a', 'b', 'c']);
    expect(reorderToolNavIds(['a', 'b', 'c', 'd'], 'a', 'c')).toEqual(['b', 'c', 'a', 'd']);
    expect(reorderToolNavIds(['a', 'b', 'c', 'd'], 'd', 'a')).toEqual(['d', 'a', 'b', 'c']);
  });

  it('ao gravar, preserva a posição de ferramentas que hoje estão escondidas', () => {
    expect(mergeToolNavOrder(['drivers', 'pdv'], ['pdv', 'kitchen', 'drivers', 'lixo'])).toEqual(['drivers', 'pdv', 'kitchen']);
  });
});
