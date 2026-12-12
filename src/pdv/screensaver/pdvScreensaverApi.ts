import { supabase, supabaseUrl } from '../../lib/supabase';
import { pdvClient } from '../device/pdvDeviceApi';
import { toPdvError } from '../pdvErrors';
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
export interface Item {
  id: string;
  media_type: 'IMAGE' | 'VIDEO';
  url: string;
  duration_seconds: number | null;
  position: number;
  width_px: number | null;
  height_px: number | null;
  video_seconds: number | null;
  ends_at: string | null;
}
type Admin = {
  items: Array<
    Pick<Item, 'id' | 'media_type' | 'position' | 'duration_seconds' | 'ends_at'> & {
      asset_id: string;
      active: boolean;
      starts_at: string | null;
      title: string | null;
      asset_status: string;
      public_path: string | null;
    }
  >;
};
type Input = {
  p_id: string | null;
  p_asset: string;
  p_duration_seconds: number | null;
  p_active: boolean;
  p_starts_at: string | null;
  p_ends_at: string | null;
  p_title: string | null;
};
export async function getScreensaver(tenant: string, client: Client = pdvClient()) {
  const data = await call<{ items: Item[] }>(client, 'get_pdv_screensaver', tenant);
  return { items: data.items.map((item) => ({ ...item, url: new URL(item.url, supabaseUrl).href })) };
}
export const listAdmin = (tenant: string, client: Client = supabase) =>
  call<Admin>(client, 'list_pdv_screensaver_media_admin', tenant);
export const upsertItem = (tenant: string, input: Input, client: Client = supabase) =>
  call<Admin>(client, 'upsert_pdv_screensaver_media', tenant, input);
export const reorder = (tenant: string, p_ids: string[], client: Client = supabase) =>
  call<Admin>(client, 'reorder_pdv_screensaver_media', tenant, { p_ids });
export const deleteItem = (tenant: string, p_id: string, client: Client = supabase) =>
  call<Admin>(client, 'delete_pdv_screensaver_media', tenant, { p_id });
