import { it, expect, vi } from 'vitest';
import { grantApproval, createCashMovement, closeCashSession, getMyCashSummary } from './pdvCashRepository';
const rpc = vi.hoisted(() => vi.fn().mockResolvedValue({ data: { ok: true } }));
vi.mock('../lib/supabase', () => ({ supabase: { rpc } }));
it('converte centavos e mantém a chave', async () => {
  await createCashMovement('d', 'WITHDRAWAL', 123, 'COFRE', '', 'k');
  expect(rpc).toHaveBeenCalledWith(
    'pdv_cash_movement',
    expect.objectContaining({ p_client_key: 'k', p_amount: 1.23 }),
  );
  await expect(createCashMovement('d', 'SUPPLY', 1.2, 'OUTRO', 'abc', 'k')).rejects.toMatchObject({
    code: 'INVALID_AMOUNT',
  });
});
it('envia a contagem em reais', async () => {
  await closeCashSession('d', { CASH: 1, PIX: 222 }, '');
  expect(rpc).toHaveBeenCalledWith(
    'pdv_close_cash_session',
    expect.objectContaining({ p_counted: { CASH: 0.01, PIX: 2.22 } }),
  );
});
it('preserva recusas auditadas', async () => {
  rpc.mockResolvedValueOnce({ data: { ok: false, reason: 'DENIED' } });
  expect(await grantApproval('d', 'CLOSE_DIFFERENCE', 100, 'a', '')).toEqual({ ok: false, reason: 'DENIED' });
});
it('traduz erros', async () => {
  rpc.mockResolvedValueOnce({ error: { message: 'CASH_SESSION_CLOSED: Caixa fechado.' } });
  await expect(getMyCashSummary('d')).rejects.toMatchObject({ code: 'CASH_SESSION_CLOSED' });
});
