import { useState, useEffect } from 'react';
import { supabase } from '../../lib/supabase';
import { usePdvSetup } from '../usePdvSetup';
export function useAppearanceState(id?: string, role?: string | null) {
  const mode = usePdvSetup(id, role);
  const enabled = mode === 'enabled' || mode === 'preparing';
  const [result, set] = useState<{ id: string; role: string; allowed: boolean }>();
  useEffect(() => {
    let live = true;
    set(undefined);
    if (id && enabled && (role === 'OWNER' || role === 'MANAGER')) {
      void Promise.resolve(
        supabase.rpc('has_store_permission', { p_tenant: id, p_perm: 'pdv_manage_design' }),
      )
        .then(({ data, error }) => {
          if (live) set({ id, role, allowed: !error && data === true });
        })
        .catch(() => {
          if (live) set({ id, role, allowed: false });
        });
    }
    return () => {
      live = false;
    };
  }, [enabled, id, role]);
  if (
    mode === null ||
    (enabled &&
      (role === 'OWNER' || role === 'MANAGER') &&
      (!result || result.id !== id || result.role !== role))
  )
    return { allowed: null, mode };
  return {
    mode,
    allowed: enabled && result?.id === id && result?.role === role && result?.allowed === true,
  };
}

export function useAppearanceAccess(id?: string, role?: string | null) {
  return useAppearanceState(id, role).allowed;
}
