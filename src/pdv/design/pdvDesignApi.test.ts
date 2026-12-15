import { it, expect, vi } from 'vitest';
import { getPublishedDesign, publish, saveDraft, discard, getDesignAdmin } from './pdvDesignApi';
const clients = vi.hoisted(() => ({ operator: { rpc: vi.fn() }, panel: { rpc: vi.fn() } }));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: () => clients.operator }));
vi.mock('../../lib/supabase', () => ({ supabase: clients.panel }));
it('separa clientes e converte erros em português', async () => {
  clients.operator.rpc.mockResolvedValue({ data: { version: 0 } });
  clients.panel.rpc.mockResolvedValue({ data: { version: 1 } });
  await getPublishedDesign('loja');
  expect(clients.operator.rpc).toHaveBeenCalledWith('get_pdv_design', { p_tenant: 'loja' });
  await getDesignAdmin('loja');
  await saveDraft('loja', { schema_version: 1, model_id: 'classico', overrides: {} });
  await discard('loja');
  expect(clients.panel.rpc).toHaveBeenCalledTimes(3);
  const client = {
    rpc: vi.fn().mockResolvedValue({ error: { message: 'VERSION_CONFLICT: Recarregue a aparência.' } }),
  };
  await expect(publish('loja', 2, client)).rejects.toMatchObject({
    name: 'PdvError',
    code: 'VERSION_CONFLICT',
    message: 'Recarregue a aparência.',
  });
  expect(client.rpc).toHaveBeenCalledWith('publish_pdv_design', { p_tenant: 'loja', p_expected_version: 2 });
});
