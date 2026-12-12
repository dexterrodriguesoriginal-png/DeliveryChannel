import { useState, useEffect } from 'react';
import { supabase } from '../../lib/supabase';
import { usePdvV2Status } from '../usePdvV2';
export function useAppearanceAccess(id?: string, role?: string | null) {
  const enabled = usePdvV2Status(id);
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
    enabled === null ||
    (enabled &&
      (role === 'OWNER' || role === 'MANAGER') &&
      (!result || result.id !== id || result.role !== role))
  )
    return null;
  return enabled && result?.id === id && result?.role === role && result?.allowed === true;
}
