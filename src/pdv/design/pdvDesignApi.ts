import { supabase } from '../../lib/supabase';
import { pdvClient } from '../device/pdvDeviceApi';
import { toPdvError } from '../pdvErrors';
import type { PdvDesign } from './types';
export interface Published {
  version: number;
  design: PdvDesign;
}
interface Admin {
  version: number;
  published: PdvDesign;
  draft: PdvDesign | null;
}
type Client = Pick<typeof supabase, 'rpc'>;
async function call<T>(
  client: Client,
  name: string,
  p_tenant: string,
  args: Record<string, unknown> = {},
): Promise<T> {
  try {
    const { data, error } = await client.rpc(name, { p_tenant, ...args });
    if (error || data?.ok === false) throw error ?? data;
    return data as T;
  } catch (error) {
    throw toPdvError(error);
  }
}
export const getPublishedDesign = (tenantId: string, client: Client = pdvClient()) =>
  call<Published>(client, 'get_pdv_design', tenantId);
export const getDesignAdmin = (tenantId: string, client: Client = supabase) =>
  call<Admin>(client, 'get_pdv_design_admin', tenantId);
export const saveDraft = (tenantId: string, p_doc: PdvDesign, client: Client = supabase) =>
  call<Admin>(client, 'save_pdv_design_draft', tenantId, { p_doc });
export const publish = (
  tenantId: string,
  p_expected_version: number | null = null,
  client: Client = supabase,
) => call<Admin>(client, 'publish_pdv_design', tenantId, { p_expected_version });
export const discard = (tenantId: string, client: Client = supabase) =>
  call<Admin>(client, 'discard_pdv_design_draft', tenantId);
