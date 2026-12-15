import { expect, it, vi } from 'vitest';
import { PaymentService } from '../service';
import { paymentStorageError } from '../errors';
import type { PaymentStore } from '../store';

function setup(origin = 'pos') {
  const rpc = vi.fn().mockResolvedValue(true);
  const reserve = vi
    .fn()
    .mockResolvedValue({
      payment: { tenant_id: 'store', order_id: 'order', status: 'pending' },
      claimed: false,
    });
  const service = new PaymentService(
    {
      order: async () => ({ origin, staffRole: 'CASHIER', canReceive: true }),
      rpc,
      reserve,
    } as unknown as PaymentStore,
    {},
  );
  vi.spyOn(service, 'available').mockReturnValue(true);
  return {
    rpc,
    reserve,
    create: (provider: 'manual_pix' | 'infinitepay' = 'manual_pix') =>
      service.create('user', '', 'order', provider, 'pix'),
  };
}
it('valida a venda no banco antes de reservar', async () => {
  const { rpc, reserve, create } = setup();
  await create();
  expect(rpc).toHaveBeenCalledWith('pdv_pix_ready', { p_order: 'order' });
  expect(rpc.mock.invocationCallOrder[0]).toBeLessThan(reserve.mock.invocationCallOrder[0]);
});
it('recusa divisão e link sem reservar', async () => {
  const { rpc, reserve, create } = setup();
  rpc.mockRejectedValue(
    paymentStorageError({ message: 'PIX_SPLIT_UNSUPPORTED: PIX exige pagamento integral.' }),
  );
  await expect(create()).rejects.toMatchObject({ code: 'PIX_SPLIT_UNSUPPORTED' });
  await expect(create('infinitepay')).rejects.toMatchObject({ code: 'METHOD_UNAVAILABLE' });
  expect(reserve).not.toHaveBeenCalled();
});
it('mantém o checkout do cliente', async () => {
  const { rpc, create } = setup('app');
  await create('infinitepay');
  expect(rpc).not.toHaveBeenCalled();
});

it('não libera venda cancelada durante a consulta ao provedor', async () => {
  const order = vi.fn()
    .mockResolvedValueOnce({ origin: 'pos', status: 'DELIVERED', payment_status: 'PENDING' })
    .mockResolvedValueOnce({ origin: 'pos', status: 'CANCELLED', payment_status: 'PENDING' });
  const payment = vi.fn()
    .mockResolvedValueOnce({ method: 'pix', status: 'pending' })
    .mockResolvedValueOnce({ method: 'pix', status: 'paid' });
  const service = new PaymentService({ order, payment } as unknown as PaymentStore, {});
  await expect(service.status('user', '', 'order')).resolves.toMatchObject({ status: 'cancelled', brcode: null });
});
