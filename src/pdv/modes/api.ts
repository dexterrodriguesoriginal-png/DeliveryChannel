import { pdvClient } from '../device/pdvDeviceApi';
import { changeOf, validate, type PaymentLine } from '../payment/payment';
export const modes = {
  TABLE: 'Mesa',
  TAB: 'Comanda',
  ORDER: 'Pedido',
  DELIVERY: 'Delivery',
};
export type Mode = keyof typeof modes;
export type Bill = {
  id: string;
  opened_at: string;
  status: string;
  guests: number | null;
  card_number: number | null;
  label: string;
  short_name: string | null;
  total: number;
  subtotal: number;
  pending: boolean;
  paid_pix: boolean;
  agreed: string | null;
  channel: string;
  fee: number;
  items: {
    round: number | null;
    name: string;
    quantity: number;
    amount: number;
  }[];
};
export type ReceiptPart = {
  method: 'CASH' | 'CREDIT' | 'DEBIT' | 'PIX';
  amount_cents: number;
  change_given_cents: number;
};
export type Receipt = {
  id: string;
  label: string;
  created_at: string;
  total: number;
  service_fee: number;
  payments: ReceiptPart[];
};
export type Breakdown = {
  tabs: number;
  orders: number;
  tab_total: number | null;
  order_total: number | null;
};
async function rpc<T>(
  token: string,
  name: string,
  args: Record<string, unknown> = {},
) {
  const { data, error } = await pdvClient().rpc(name, {
    p_device_token: token,
    ...args,
  });
  if (error) throw error;
  return data as T;
}
export const listBills = (token: string, mode: Mode, query = '') =>
  rpc<Bill[]>(token, 'pdv_list_receivables', {
    p_mode: mode,
    p_query: query.trim() || null,
  });
export const getReceipt = (token: string, id: string) =>
  rpc<Receipt | null>(token, 'pdv_receipt', { p_receipt: id });
export const breakdown = (token: string) =>
  rpc<Breakdown>(token, 'pdv_receipt_summary');
export function receive(
  token: string,
  bill: Bill,
  lines: PaymentLine[],
  key: string,
) {
  const check = validate(bill.total, lines);
  if (!check.ok) throw new Error(check.message);
  const tab = bill.guests !== null;
  const parts = lines.map((l): ReceiptPart => {
    if (
      bill.pending ||
      l.method === 'OTHER' ||
      (l.method === 'PIX' && (!tab || !bill.paid_pix))
    )
      throw new Error('Pagamento indisponível');
    return {
      method:
        l.method === 'CREDIT_CARD'
          ? 'CREDIT'
          : l.method === 'DEBIT_CARD'
            ? 'DEBIT'
            : l.method,
      amount_cents: l.amount,
      change_given_cents: changeOf(l),
    };
  });
  return rpc<Receipt>(token, tab ? 'pdv_receive_tab' : 'pdv_receive_order', {
    [tab ? 'p_tab' : 'p_order']: bill.id,
    p_client_key: key,
    p_payments: parts,
  });
}
