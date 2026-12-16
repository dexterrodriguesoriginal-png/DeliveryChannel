import { useEffect, useState } from 'react';
import { migration } from './cutover';
import { TOOLS_CHANGED_EVENT } from '../lib/tools/events';
import { tenantModuleRepository } from '../repositories/tenantModuleRepository';
import { isPdvV2Enabled } from './flags';

type Mode = 'enabled' | 'preparing' | 'hidden';

// O checklist é restrito a dono e gerente. Outros perfis mantêm o acesso operacional da E0.
export function usePdvSetup(id?: string, role?: string | null): Mode | null {
  const manager = role === 'OWNER' || role === 'MANAGER';
  const [state, set] = useState<{ id: string; manager: boolean; mode: Mode }>();
  useEffect(() => {
    if (!id) return;
    let revision = 0;
    async function load(tenant: string) {
      const current = ++revision;
      let mode: Mode = 'hidden';
      try {
        const snapshot = await tenantModuleRepository.getForTenant(tenant);
        if (snapshot.available && snapshot.modules.some((m) => m.key === 'pos' && m.enabled)) {
          if (manager) {
            const { enabled, allowlisted } = await migration(tenant);
            if (enabled === true) mode = 'enabled';
            else if (enabled === false && allowlisted === true) mode = 'preparing';
          } else if (isPdvV2Enabled(snapshot.modules)) mode = 'enabled';
        }
      } catch {
        // Não mostrar configurações quando não for possível verificar o acesso.
      }
      if (current === revision) set({ id: tenant, manager, mode });
    }
    const refresh = () => void load(id);
    refresh();
    window.addEventListener(TOOLS_CHANGED_EVENT, refresh);
    return () => {
      revision++;
      window.removeEventListener(TOOLS_CHANGED_EVENT, refresh);
    };
  }, [id, manager]);
  if (!id) return 'hidden';
  return state?.id === id && state.manager === manager ? state.mode : null;
}

export function SetupBadge() {
  return (
    <span className="my-3 inline-flex items-center gap-2 rounded-full bg-amber-50 px-4 py-2 text-sm font-medium text-amber-900 dark:bg-amber-950 dark:text-amber-100">
      <span aria-hidden className="h-2 w-2 rounded-full bg-amber-500" />
      Preparando o PDV novo · ainda desligado
    </span>
  );
}
