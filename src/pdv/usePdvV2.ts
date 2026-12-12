import { useEffect, useState } from 'react';
import { tenantModuleRepository } from '../repositories/tenantModuleRepository';
import { TOOLS_CHANGED_EVENT } from '../lib/tools/events';
import { isPdvV2Enabled } from './flags';

/** Interruptor `pdv_v2` da loja (E0). Começa desligado e fica desligado em qualquer erro. */
export function usePdvV2(tenantId: string | null | undefined): boolean {
  return usePdvV2Status(tenantId) === true;
}

export function usePdvV2Status(tenantId: string | null | undefined): boolean | null {
  const [state, setState] = useState<{ tenantId: string | null; enabled: boolean }>({ tenantId: null, enabled: false });
  useEffect(() => {
    let alive = true;
    const load = async () => {
      if (!tenantId) { if (alive) setState({ tenantId: null, enabled: false }); return; }
      try {
        const snapshot = await tenantModuleRepository.getForTenant(tenantId);
        if (alive) setState({ tenantId, enabled: snapshot.available && isPdvV2Enabled(snapshot.modules) });
      } catch {
        if (alive) setState({ tenantId, enabled: false });
      }
    };
    void load();
    const onChange = () => { void load(); };
    window.addEventListener(TOOLS_CHANGED_EVENT, onChange);
    return () => { alive = false; window.removeEventListener(TOOLS_CHANGED_EVENT, onChange); };
  }, [tenantId]);
  return state.tenantId === (tenantId ?? null) ? state.enabled : null;
}
