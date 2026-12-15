import { expect, it, vi } from 'vitest';
import { scaleApi } from './pdvScaleRepository';
const { owner, device } = vi.hoisted(() => ({ owner: vi.fn(), device: vi.fn() }));
vi.mock('../lib/supabase', () => ({ supabase: { rpc: owner } }));
vi.mock('../pdv/device/pdvDeviceApi', () => ({ pdvClient: () => ({ rpc: device }) }));
it('separa sessão do dono e do operador e salva apenas campos editáveis', async () => {
  const data = { enabled: true, prefix: '20', plu_digits: 5, value_digits: 5, value_kind: 'PRICE' };
  owner.mockResolvedValue({ data: { ...data, updated_by: 'owner' } });
  device.mockResolvedValue({ data });
  const f = await scaleApi.get('t');
  expect(f.valueDigits).toBe(5);
  await scaleApi.save('t', f);
  expect(owner).toHaveBeenLastCalledWith('pdv_save_scale_settings', { p_tenant: 't', p_settings: data });
  expect(await scaleApi.device('d')).toEqual(f);
  expect(device).toHaveBeenCalledWith('pdv_device_scale_settings', { p_device_token: 'd' });
});
