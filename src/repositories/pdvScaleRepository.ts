import { supabase } from '../lib/supabase';
import { pdvClient } from '../pdv/device/pdvDeviceApi';
import { toPdvError } from '../pdv/pdvErrors';
import { normalizePlu, type ScaleFormat } from '../pdv/sale/scaleLabel';

async function request(
  client: typeof supabase,
  name: string,
  args: Record<string, unknown>,
): Promise<ScaleFormat> {
  const { data, error } = await client.rpc(name, args);
  if (error || !data) throw toPdvError(error);
  return {
    enabled: data.enabled,
    prefix: data.prefix,
    pluDigits: data.plu_digits,
    valueDigits: data.value_digits,
    valueKind: data.value_kind,
  };
}

export const scaleApi = {
  get: (tenant: string) => request(supabase, 'pdv_get_scale_settings', { p_tenant: tenant }),
  save: (tenant: string, f: ScaleFormat) =>
    request(supabase, 'pdv_save_scale_settings', {
      p_tenant: tenant,
      p_settings: {
        enabled: f.enabled,
        prefix: f.prefix,
        plu_digits: f.pluDigits,
        value_digits: f.valueDigits,
        value_kind: f.valueKind,
      },
    }),
  device: async (token: string) =>
    request(pdvClient(), 'pdv_device_scale_settings', { p_device_token: token }),
  async products(tenant: string, plu: string) {
    const key = normalizePlu(plu);
    const { data, error } = await supabase
      .from('products')
      .select('name,scale_plu,sold_by_weight,price,promotional_price')
      .eq('tenant_id', tenant)
      .eq('is_active', true)
      .eq('carousel_only', false)
      .in(
        'scale_plu',
        [4, 5, 6].map((n) => key.padStart(n, '0')),
      );
    if (error) throw toPdvError(error);
    return data.map((row) => ({
      name: row.name,
      scalePlu: row.scale_plu,
      soldByWeight: row.sold_by_weight,
      priceCents: Math.round(
        100 *
          (row.promotional_price > 0 && row.promotional_price < row.price
            ? row.promotional_price
            : row.price),
      ),
    }));
  },
};
