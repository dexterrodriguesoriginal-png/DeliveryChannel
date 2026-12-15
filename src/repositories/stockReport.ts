export const movementGroups = {
  ENTRADA: 'ENTRY',
  RECEIPT: 'ENTRY',
  OPENING_BALANCE: 'ENTRY',
  VENDA: 'SALE',
  SALE: 'SALE',
  CONSUMPTION: 'SALE',
  SAIDA: 'SALE',
  PERDA: 'LOSS',
  LOSS: 'LOSS',
  DAMAGE: 'LOSS',
  EXPIRY: 'LOSS',
  ESTORNO: 'RETURN',
  CANCEL_RELEASE: 'RETURN',
  CUSTOMER_RETURN: 'RETURN',
  AJUSTE: 'ADJUSTMENT',
  COUNT_ADJUSTMENT: 'ADJUSTMENT',
  WEIGHT_CORRECTION: 'ADJUSTMENT',
  TRANSFER_IN: 'TRANSFER',
  TRANSFER_OUT: 'TRANSFER',
  RESERVATION: 'RESERVATION',
} as const;
export const movementLabels = {
  ENTRY: 'Entrada',
  SALE: 'Venda/sa\u00edda',
  LOSS: 'Perda',
  RETURN: 'Devolu\u00e7\u00e3o/estorno',
  ADJUSTMENT: 'Ajuste',
  TRANSFER: 'Transfer\u00eancia',
  RESERVATION: 'Reserva',
};
import { supabase } from '../lib/supabase';
import type { Query } from './salesReport';
export const situations = {
  BELOW_MINIMUM: 'Abaixo do mínimo',
  OUT_OF_STOCK: 'Esgotado',
  OK: 'OK',
};
export const quantity = (n: number, unit = 'kg') =>
  n.toLocaleString('pt-BR', { maximumFractionDigits: unit === 'un' ? 0 : 3 });
type Group = keyof typeof movementLabels;
export type Balance = {
  id: string;
  name: string;
  sku: string | null;
  image_url: string | null;
  category: string | null;
  location_id: string;
  location: string;
  unit: string;
  physical: number;
  reserved: number;
  blocked: number;
  available: number;
  min_stock: number;
  status: keyof typeof situations;
  cost_price: number | null;
  value: number;
  sold_qty: number;
  coverage_days: number | null;
  last_movement_at: string | null;
};
type Flow =
  | 'entries_qty'
  | 'sales_qty'
  | 'losses_qty'
  | 'returns_qty'
  | 'adjustments_qty';
export type StockReport = {
  count: number;
  kpis: Record<Flow, number> & {
    inventory_value: number;
    active_skus: number;
    below_minimum: number;
    out_of_stock: number;
    losses_value: number;
    coverage_days: number | null;
  };
  delta: Record<Flow, number | null>;
  grain: 'hour' | 'day';
  series: { stamp: string; entries: number; sales: number; losses: number }[];
  by_group: Partial<Record<Group, number>>;
  critical: Balance[];
  products: Balance[];
  options: Record<string, Record<string, string> | null>;
};
export type Movement = {
  id: string;
  created_at: string;
  type: keyof typeof movementGroups;
  label: string;
  group: Group;
  quantity: number;
  unit: string;
  previous_stock: number;
  new_stock: number;
  location: string | null;
  lot_code: string | null;
  created_by_name: string;
  order_number: number | null;
  reason: string;
};
export type Book = {
  count: number;
  totals: Partial<Record<Group, number>>;
  rows: Movement[];
};
export type Low = {
  signature: string;
  below_minimum: number;
  out_of_stock: number;
  top: Pick<
    Balance,
    'id' | 'name' | 'available' | 'unit' | 'min_stock' | 'status'
  >[];
};
async function call<T>(name: string, tenant: string, args = {}): Promise<T> {
  const { data, error } = await supabase.rpc(name, {
    p_tenant: tenant,
    ...args,
  });
  if (error || !data) throw error ?? new Error('Sem resposta');
  return data;
}
export const stockLow = (tenant: string) =>
  call<Low>('stock_low_summary', tenant);
export const fetchStock = (tenant: string, q: Query, page: number) =>
  call<StockReport>('report_stock', tenant, {
    p_from: q.from,
    p_to: q.to,
    p_filters: { ...q.filters, page },
  });
export const fetchBook = (
  tenant: string,
  q: Query,
  product: string,
  page: number,
) =>
  call<Book>('report_stock_detail', tenant, {
    p_from: q.from,
    p_to: q.to,
    p_product: product,
    p_page: page,
  });
