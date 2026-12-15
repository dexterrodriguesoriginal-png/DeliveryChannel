import { beforeEach, expect, it, vi } from 'vitest';
import { createPdvSale, type PdvSaleInput } from '../pdvSaleRepository';

const rpc = vi.hoisted(() => vi.fn());
vi.mock('../../lib/supabase', () => ({ supabase: { rpc } }));
beforeEach(() => rpc.mockReset());

const catalog = { productId: 'p', quantity: 0.3, soldByWeight: true };
const custom = { kind: 'CUSTOM', name: 'Avulso', unitPrice: 3, quantity: 1 } as const;
const input: PdvSaleInput = {
  deviceToken: 'pos', idempotencyKey: 'key', items: [catalog, custom],
  payments: [{ method: 'CASH', amount: 10, received: 20 }, { method: 'PIX', amount: 7.97 }],
};

it('envia as linhas sem metadados locais e preserva chave, pagamentos e resumo', async () => {
  const data = { order_id: 'order', cashSessionId: 'session', payments: input.payments };
  rpc.mockResolvedValue({ data });
  expect(await createPdvSale(input)).toEqual(data);
  expect(rpc).toHaveBeenCalledWith('pos_sale_v3', {
    p_device_token: 'pos', p_idempotency_key: 'key', p_payments: input.payments,
    p_items: [{ productId: 'p', quantity: 0.3 }, custom], p_notes: null,
    p_customer_id: null, p_customer_name: null, p_customer_phone: null, p_coupon_code: null,
  });
});

it.each([
  { ...catalog, soldByWeight: false }, { ...catalog, quantity: 0.3001 },
  { ...catalog, quantity: 0 }, { ...custom, quantity: 1.5 },
  { ...catalog, source: 'campaign' as const, campaignItemId: 'campaign' },
])('recusa quantidade inválida %j', async item => {
  await expect(createPdvSale({ ...input, items: [item] })).rejects.toMatchObject({ code: 'INVALID_QUANTITY' });
  expect(rpc).not.toHaveBeenCalled();
});

it.each(['PAYMENT_TOTAL_MISMATCH', 'CASH_SESSION_REQUIRED', 'IDEMPOTENCY_CONFLICT'])('traduz %s', async code => {
  rpc.mockResolvedValue({ error: { message: code + ': Confira a venda.' } });
  await expect(createPdvSale(input)).rejects.toMatchObject({ code, message: 'Confira a venda.' });
});
