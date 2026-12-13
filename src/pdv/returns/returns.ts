import { pdvClient } from '../device/pdvDeviceApi';
import { toPdvError } from '../pdvErrors';

export type Amounts = Record<string, number>;
export interface Line {
  id: string;
  name: string;
  photo?: string;
  quantity: number;
  returned: number;
  net: number;
  allowed: boolean;
}
interface Summary {
  number: number;
  created_at: string;
  operator: string;
  total: number;
  id: string;
}
export interface Sale extends Summary {
  items: Line[];
  payments: Amounts;
  self: boolean;
}
export interface ReturnReceipt extends Summary {
  items: { name: string; quantity: number; amount: number; restocked: boolean }[];
  refunds: Amounts;
  reason: string;
  approver: string;
}
export interface Selection {
  id: string;
  quantity: number;
  damaged: boolean;
}
export const methods: Record<string, string> = {
  CASH: 'Dinheiro',
  PIX: 'PIX',
  CREDIT: 'Crédito',
  DEBIT: 'Débito',
  OTHER: 'Outros',
  VOUCHER: 'Vale',
};
async function call<T>(device: string, name: string, args = {}) {
  try {
    const { data, error } = await pdvClient().rpc(name, { p_device_token: device, ...args });
    if (error || data == null || data.ok === false) throw error ?? data;
    return data as T;
  } catch (e) {
    throw toPdvError(e);
  }
}
export const returnsApi = {
  find: (device: string, query: string) => call<Sale>(device, 'pdv_find_sale_for_return', { p_query: query }),
  list: (device: string) => call<ReturnReceipt[]>(device, 'pdv_list_returns'),
  create: (
    device: string,
    order: string,
    items: Selection[],
    reason: string,
    refunds: Amounts,
    key: string,
    token?: string,
  ) =>
    call<ReturnReceipt>(device, 'pdv_create_return', {
      p_order: order,
      p_items: items,
      p_kind: reason === 'Troca' ? 'EXCHANGE' : 'RETURN',
      p_reason: reason,
      p_refunds: refunds,
      p_client_key: key,
      p_approval_token: token ?? null,
    }),
};
export const cents = (n: number) => Math.round(n * 100);
export const milli = (n: number) => Math.round(n * 1000);
// Arredondamento positivo exato, inclusive no meio centavo.
export function lineCents(line: Line, quantity: number) {
  const sold = BigInt(milli(line.quantity));
  const accumulated = (qty: number) =>
    Number((2n * BigInt(cents(line.net)) * BigInt(qty) + sold) / (2n * sold));
  return accumulated(milli(line.returned) + milli(quantity)) - accumulated(milli(line.returned));
}
export function distribute(total: number, balances: Amounts) {
  return Object.fromEntries(
    Object.entries(balances).map(([method, available]) => {
      const amount = Math.min(total, cents(available));
      total -= amount;
      return [method, (amount / 100).toFixed(2).replace('.', ',')];
    }),
  );
}
