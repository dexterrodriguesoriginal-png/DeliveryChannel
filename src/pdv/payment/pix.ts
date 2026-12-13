import type { OnlinePayment, PaymentAccount } from '../../repositories/paymentRepository';
import { isValidCPF, formatCPF } from '../../lib/customer/cpf';

export function providerFor(accounts: PaymentAccount[]) {
  const priority = ['mercadopago', 'pagbank', 'manual_pix'];
  return accounts
    .filter((a) => a.accepts_pix && (!a.status || a.status === 'connected') && priority.includes(a.provider))
    .sort(
      (a, b) =>
        Number(!!b.is_primary) - Number(!!a.is_primary) ||
        priority.indexOf(a.provider) - priority.indexOf(b.provider),
    )[0]?.provider;
}
export function pixState(payment?: OnlinePayment | null, now = Date.now()) {
  if (!payment || payment.status === 'creating') return 'generating';
  if (payment.status === 'paid') return 'paid';
  if (payment.status === 'cancelled') return 'cancelled';
  if (payment.status === 'expired' || (payment.expiresAt && Date.parse(payment.expiresAt) <= now))
    return 'expired';
  if (!payment.brcode || !['pending', 'awaiting_confirmation'].includes(payment.status)) return 'failed';
  return 'waiting';
}
export function pollPix(read: () => Promise<void>, hidden = () => document.hidden) {
  let active = true,
    delay = 3000;
  async function tick() {
    if (!hidden()) {
      try {
        await read();
        delay = 3000;
      } catch {
        delay = Math.min(delay * 2, 24000);
      }
    }
    if (active) timer = setTimeout(tick, delay);
  }
  let timer = setTimeout(tick, delay);
  return () => {
    active = false;
    clearTimeout(timer);
  };
}
export function validDocument(d: string) {
  if (d.length === 11) return isValidCPF(d);
  if (!/^\d{14}$/.test(d) || /^(\d)\1+$/.test(d)) return false;
  return [12, 13].every((n) => {
    const sum = [...d.slice(0, n)].reduce((s, v, i) => s + Number(v) * (((n - i - 1) % 8) + 2), 0);
    return Number(d[n]) === (sum % 11 < 2 ? 0 : 11 - (sum % 11));
  });
}
export const maskDocument = (d: string) =>
  d.length <= 11
    ? formatCPF(d)
    : d.replace(
        /^(\d{2})(\d{3})(\d{3})(\d{4})(\d*)$/,
        (_, a, b, c, e, f) => a + '.' + b + '.' + c + '/' + e + (f ? '-' + f : ''),
      );
