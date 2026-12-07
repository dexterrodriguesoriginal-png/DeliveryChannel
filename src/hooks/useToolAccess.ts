import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useAuth } from '../context/AuthContext';
import { useModules } from './useModules';
import { TOOLS_CHANGED_EVENT } from '../lib/tools/events';
import { storeToolsRepository, type StoreToolsState } from '../repositories/storeToolsRepository';
import { tenantModuleRepository } from '../repositories/tenantModuleRepository';
import { storeTeamRepository } from '../repositories/storeTeamRepository';
import { BackendError } from '../lib/backend';
import { getTool, type ToolKey } from '../lib/tools/catalog';
import {
  canUseTab as canUseTabFor, decideToolAccess, isToolActivated, type ToolAccessContext, type ToolAccessDecision,
} from '../lib/tools/access';

const EMPTY: StoreToolsState = { available: false, entitlements: new Map(), order: null, orderSource: 'none' };

export function notifyToolsChanged(): void {
  window.dispatchEvent(new Event(TOOLS_CHANGED_EVENT));
  // Garçom e Cozinha mudam papéis e permissões da equipe: o AuthContext recarrega o acesso.
  window.dispatchEvent(new Event('dc:store-access-changed'));
}

/**
 * Acesso às ferramentas da loja: junta módulos, store_tools (via AuthContext), direitos e ordem do menu,
 * e decide tudo pelo helper único lib/tools/access.
 */
export function useToolAccess() {
  const { activeTenant, activeRole, storePermissions, storeTools, refreshStoreAccess } = useAuth();
  const modulesState = useModules();
  const { available: modulesAvailable, loading: modulesLoading, modules, refresh: refreshModules } = modulesState;
  const tenantId = activeTenant?.id || null;
  const [state, setState] = useState<StoreToolsState & { tenantId: string | null }>({ ...EMPTY, tenantId: null });
  const requestRef = useRef(0);

  const reload = useCallback(async () => {
    const requestId = ++requestRef.current;
    if (!tenantId) { setState({ ...EMPTY, tenantId: null }); return; }
    try {
      const next = await storeToolsRepository.getState(tenantId);
      if (requestId === requestRef.current) setState({ ...next, tenantId });
    } catch (error) {
      if (requestId === requestRef.current) setState({ ...EMPTY, tenantId });
      console.error('[useToolAccess] Falha ao carregar as ferramentas da loja:', error);
    }
  }, [tenantId]);

  useEffect(() => { void reload(); }, [reload]);
  useEffect(() => {
    const onChange = () => { void reload(); };
    window.addEventListener(TOOLS_CHANGED_EVENT, onChange);
    return () => window.removeEventListener(TOOLS_CHANGED_EVENT, onChange);
  }, [reload]);

  const current = state.tenantId === tenantId ? state : { ...EMPTY, tenantId };

  const ctx: ToolAccessContext = useMemo(() => ({
    role: activeRole,
    permissions: storePermissions,
    modules: modulesAvailable ? modules : null,
    storeTools: storeTools || { waiter: false, kitchen: false },
    entitlements: current.available ? current.entitlements : null,
  }), [activeRole, storePermissions, modulesAvailable, modules, storeTools, current.available, current.entitlements]);

  const decide = useCallback((key: ToolKey): ToolAccessDecision => decideToolAccess(key, ctx), [ctx]);
  const canUseTab = useCallback((tab: string) => canUseTabFor(tab, ctx), [ctx]);

  /** Liga/desliga pela RPC única; em ambiente sem a migração, usa as RPCs antigas de forma coerente. */
  const setActivation = useCallback(async (key: ToolKey, enabled: boolean): Promise<{ alsoEnabled: ToolKey[] }> => {
    if (!tenantId) throw new BackendError('NO_TENANT', 'Selecione uma loja.');
    const tool = getTool(key);
    if (tool.availability !== 'ready') throw new BackendError('TOOL_SOON', 'Esta ferramenta chega em breve.');
    let result: { alsoEnabled: ToolKey[] };
    try {
      result = await storeToolsRepository.setActivation(tenantId, key, enabled);
    } catch (error) {
      if (!(error instanceof BackendError) || error.code !== 'TOOLS_UNAVAILABLE') throw error;
      result = { alsoEnabled: [] };
      if (tool.activation.kind === 'storeTool') {
        if (key === 'waiter' && enabled && !isToolActivated('dine_in', ctx)) {
          await tenantModuleRepository.setEnabled(tenantId, 'dine_in', true);
          result.alsoEnabled.push('dine_in');
        }
        await storeTeamRepository.setTool(tenantId, tool.activation.tool, enabled);
      } else if (tool.activation.kind === 'module') {
        await tenantModuleRepository.setEnabled(tenantId, tool.activation.module, enabled);
      }
    }
    await Promise.all([
      refreshModules({ silent: true }).catch(() => {}),
      refreshStoreAccess?.().catch(() => {}),
      reload(),
    ]);
    notifyToolsChanged();
    return result;
  }, [tenantId, ctx, refreshModules, refreshStoreAccess, reload]);

  /** Salva a ordem de Minhas ferramentas (otimista; desfaz se o servidor recusar). */
  const saveOrder = useCallback(async (items: string[]): Promise<'server' | 'local'> => {
    if (!tenantId) throw new BackendError('NO_TENANT', 'Selecione uma loja.');
    const previous = current.order;
    setState(prev => (prev.tenantId === tenantId ? { ...prev, order: items } : prev));
    try {
      const where = await storeToolsRepository.saveOrder(tenantId, items);
      setState(prev => (prev.tenantId === tenantId ? { ...prev, orderSource: where } : prev));
      window.dispatchEvent(new Event(TOOLS_CHANGED_EVENT));
      return where;
    } catch (error) {
      setState(prev => (prev.tenantId === tenantId ? { ...prev, order: previous } : prev));
      throw error;
    }
  }, [tenantId, current.order]);

  return {
    ctx,
    /** Módulos carregados (antes disso o menu não decide nada). */
    ready: !!tenantId && !modulesLoading,
    modulesAvailable,
    modulesLoading,
    entitlementsAvailable: current.available,
    order: current.order,
    orderSource: current.orderSource,
    decide,
    canUseTab,
    setActivation,
    saveOrder,
    reload,
    modulesState,
  };
}
