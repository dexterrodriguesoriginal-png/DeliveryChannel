import { supabase } from '../lib/supabase';
import { TOOLS_CHANGED_EVENT } from '../lib/tools/events';
import { toPdvError } from './pdvErrors';

export type StepId =
  | 'register'
  | 'device'
  | 'operators'
  | 'rules'
  | 'products'
  | 'design'
  | 'scale'
  | 'totem'
  | 'legacy'
  | 'fiscal';
export interface Checklist {
  ready: boolean;
  allowlisted: boolean;
  enabled: boolean;
  open: boolean;
  items: { id: StepId; required: boolean; status: 'ok' | 'pendente' | 'atenção'; label: string }[];
}

export async function migration(tenant: string, enabled?: boolean): Promise<Checklist> {
  try {
    const { data, error } =
      enabled === undefined
        ? await supabase.rpc('pdv_migration_checklist', { p_tenant: tenant })
        : await supabase.rpc('pdv_set_v2', { p_tenant: tenant, p_enabled: enabled });
    if (error) throw error;
    if (!Array.isArray(data?.items)) throw new Error();
    if (enabled !== undefined) window.dispatchEvent(new Event(TOOLS_CHANGED_EVENT));
    return data;
  } catch (error) {
    throw toPdvError(error);
  }
}
