import { useCallback, useEffect, useRef, useState } from 'react';
import { useAuth } from '../context/AuthContext';
import { canDisableModule, DisableCheck, isModuleEnabled, ModuleKey } from '../lib/modules';
import { tenantModuleRepository } from '../repositories/tenantModuleRepository';
import { TOOLS_CHANGED_EVENT } from '../lib/tools/events';

export function useModules() {
  const { activeTenant, activeRole } = useAuth();
  const [available, setAvailable] = useState(false);
  const [loading, setLoading] = useState(false);
  const [modules, setModules] = useState<ReadonlySet<ModuleKey> | null>(null);
  const requestRef = useRef(0);

  /** silent: recarrega sem esvaziar o estado (evita piscar o menu depois de ligar uma ferramenta). */
  const refresh = useCallback(async (options?: { silent?: boolean }) => {
    const requestId = ++requestRef.current;
    if (!activeTenant?.id) {
      setAvailable(false);
      setModules(null);
      return;
    }
    if (!options?.silent) {
      setAvailable(false);
      setModules(null);
      setLoading(true);
    }
    try {
      const snapshot = await tenantModuleRepository.getForTenant(activeTenant.id);
      // Ignora resposta de uma loja anterior (troca de loja rápida) para não sobrescrever o estado atual.
      if (requestId !== requestRef.current) return;
      setAvailable(snapshot.available);
      setModules(snapshot.available ? new Set(snapshot.modules.filter(module => module.enabled).map(module => module.key)) : null);
    } finally {
      if (requestId === requestRef.current) setLoading(false);
    }
  }, [activeTenant?.id]);

  useEffect(() => {
    void refresh().catch(error => {
      console.error('[useModules] Falha ao carregar os módulos do estabelecimento:', error);
    });
  }, [refresh]);

  // Qualquer tela que ligar/desligar uma ferramenta avisa as demais (menu, Dashboard, rotas).
  useEffect(() => {
    const onChange = () => { void refresh({ silent: true }).catch(() => {}); };
    window.addEventListener(TOOLS_CHANGED_EVENT, onChange);
    return () => window.removeEventListener(TOOLS_CHANGED_EVENT, onChange);
  }, [refresh]);

  const enabled = useCallback((key: ModuleKey) => isModuleEnabled(modules, key), [modules]);
  const checkCanDisable = useCallback((key: ModuleKey, tenantId: string): Promise<DisableCheck> =>
    canDisableModule(key, tenantId), []);

  return {
    available,
    loading,
    modules,
    activeRole,
    isModuleEnabled: enabled,
    checkCanDisable,
    refresh,
  };
}

