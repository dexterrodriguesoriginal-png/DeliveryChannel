import { expect, it, vi } from 'vitest';
import { returnsApi, lineCents, distribute } from './returns';
const rpc = vi.hoisted(() => vi.fn());
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: () => ({ rpc }) }));
it('fecha frações sem perder centavos', () => {
  const item = { id: 'a', name: 'A', quantity: 0.3, returned: 0, net: 13.47, allowed: true };
  expect(lineCents(item, 0.001)).toBe(4);
  expect(lineCents({ ...item, returned: 0.001 }, 0.099)).toBe(445);
  expect(lineCents({ ...item, returned: 0.1 }, 0.2)).toBe(898);
  expect(distribute(1347, { CASH: 5, CREDIT: 9 })).toEqual({ CASH: '5,00', CREDIT: '8,47' });
});
it('vincula troca e aprovação à chave e preserva erro de lote', async () => {
  rpc.mockResolvedValue({ error: { message: 'RETURN_LOT_REQUIRED: lote obrigatório' } });
  await expect(returnsApi.create('d', 'o', [], 'Troca', { CASH: 2 }, 'k', 'a')).rejects.toMatchObject({
    code: 'RETURN_LOT_REQUIRED',
  });
  expect(rpc).toHaveBeenCalledWith(
    'pdv_create_return',
    expect.objectContaining({ p_kind: 'EXCHANGE', p_client_key: 'k', p_approval_token: 'a' }),
  );
});
it('trata negativa auditada como erro sem concluir a devolução', async () => {
  rpc.mockResolvedValue({
    data: { ok: false, code: 'APPROVAL_INVALID', message: 'Solicite nova autorização.' },
  });
  await expect(returnsApi.create('d', 'o', [], 'Troca', { CASH: 2 }, 'k', 'a')).rejects.toMatchObject({
    code: 'APPROVAL_INVALID',
  });
});
