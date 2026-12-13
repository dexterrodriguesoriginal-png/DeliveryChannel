import { expect, it, vi } from 'vitest';
import { providerFor, pixState, pollPix, validDocument } from './pix';
import { validate } from './payment';
import type { OnlinePayment, PaymentAccount } from '../../repositories/paymentRepository';
it('PIX integral e conta disponível', () => {
  const pix = { method: 'PIX' as const, amount: 100 };
  expect(validate(100, [pix]).ok).toBe(true);
  expect(validate(200, [pix, { method: 'CASH', amount: 100 }]).ok).toBe(false);
  const accounts = ['infinitepay', 'manual_pix', 'pagbank', 'mercadopago'].map(
    (provider) => ({ provider, accepts_pix: true }) as PaymentAccount,
  );
  expect(providerFor(accounts)).toBe('mercadopago');
  accounts[1].is_primary = true;
  expect(providerFor(accounts)).toBe('manual_pix');
  expect(providerFor(accounts.slice(0, 1))).toBeUndefined();
  expect(validDocument('')).toBe(false);
});
it('retoma o manual e respeita estados terminais', () => {
  const p = { brcode: 'teste', status: 'awaiting_confirmation' } as OnlinePayment;
  expect(pixState(p)).toBe('waiting');
  expect(pixState({ ...p, expiresAt: new Date(0).toISOString() })).toBe('expired');
  for (const status of ['paid', 'cancelled', 'failed']) expect(pixState({ ...p, status })).toBe(status);
});
it('pausa e aumenta intervalo após falha', async () => {
  vi.useFakeTimers();
  try {
    let hidden = true;
    const read = vi.fn().mockRejectedValueOnce(Error()).mockResolvedValue(undefined);
    const stop = pollPix(read, () => hidden);
    await vi.advanceTimersByTimeAsync(3000);
    expect(read).not.toHaveBeenCalled();
    hidden = false;
    await vi.advanceTimersByTimeAsync(8999);
    expect(read).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(read).toHaveBeenCalledTimes(2);
    stop();
  } finally {
    vi.useRealTimers();
  }
});
