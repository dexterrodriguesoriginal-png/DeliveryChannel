import type { PdvSalePayment } from '../../repositories/pdvSaleRepository';
import { formatBRL } from '../pdvErrors';

export type PaymentLine = {
  method: PdvSalePayment['method'];
  amount: number;
  received?: number;
  reference?: string;
};

export const money = (cents: number) => formatBRL(cents / 100);
export const remaining = (total: number, lines: PaymentLine[]) =>
  lines.reduce((due, line) => due - line.amount, total);
export const changeOf = ({ method, amount, received }: PaymentLine) =>
  method === 'CASH' && received !== undefined ? Math.max(0, received - amount) : 0;
export const totalChange = (lines: PaymentLine[]) =>
  lines.reduce((sum, line) => sum + changeOf(line), 0);

export function parseMoney(text: string) {
  const raw = text.trim().replace(/^R\$\s*/, '');
  if (!/^(?:\d+|\d{1,3}(?:\.\d{3})+,\d{1,2}|\d+[.,]\d{1,2})$/.test(raw)) return null;
  const [whole, fraction = ''] = (raw.includes(',') ? raw.replaceAll('.', '') : raw).split(/[.,]/);
  const cents = Number(whole) * 100 + Number(fraction.padEnd(2, '0'));
  return Number.isSafeInteger(cents) ? cents : null;
}

export function quickCash(due: number) {
  return [due, ...[500, 1000, 2000, 5000, 10000, 20000].filter(note => note > due)].slice(0, 4);
}

const invalid = (message: string) => ({ ok: false as const, message });
export function validate(total: number, lines: PaymentLine[]) {
  if (!Number.isSafeInteger(total) || total <= 0) return invalid('O total precisa ser positivo.');
  if (!lines.length || lines.length > 4) return invalid('Use de uma a quatro formas de pagamento.');
  if (lines.length > 1 && lines.some(l => l.method === 'PIX')) return invalid('PIX exige pagamento integral.');
  for (const { method, amount, received, reference } of lines) {
    if (!['CASH', 'CREDIT_CARD', 'DEBIT_CARD', 'OTHER', 'PIX'].includes(method))
      return invalid('Escolha uma forma disponível.');
    if (!Number.isInteger(amount) || amount <= 0 || amount > 100_000_000)
      return invalid('Informe um valor entre R$ 0,01 e R$ 1.000.000,00.');
    if (received !== undefined) {
      if (method !== 'CASH' || !Number.isSafeInteger(received) || received > 999_999_999_999)
        return invalid('Confira o valor recebido em dinheiro.');
      if (received < amount) return invalid('O valor recebido é menor que o valor a pagar.');
    }
    if (reference !== undefined && (typeof reference !== 'string' || reference.length > 120))
      return invalid('Use até 120 caracteres na observação.');
  }
  const due = remaining(total, lines);
  if (due > 0) return invalid('Faltam ' + money(due));
  if (due < 0) return invalid('Reduza o pagamento em ' + money(-due));
  return { ok: true as const };
}

export function toPayload(lines: PaymentLine[]): PdvSalePayment[] {
  return lines.map(({ method, amount, received, reference }): PdvSalePayment => {
    const base = { amount: amount / 100, ...(reference?.trim() && { reference: reference.trim() }) };
    return method === 'CASH'
      ? { ...base, method, ...(received !== undefined && { received: received / 100 }) }
      : { ...base, method };
  });
}
