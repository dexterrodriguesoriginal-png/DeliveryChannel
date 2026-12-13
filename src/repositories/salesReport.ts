import { supabase } from '../lib/supabase';
export const channels = {
  TOTEM: 'Totem',
  MESA: 'Mesa/Comanda',
  BALCAO_PDV: 'Balcão (PDV)',
  DELIVERY: 'Delivery',
  RETIRADA: 'Retirada',
  OUTROS: 'Outros',
};
export const methods = {
  CASH: 'Dinheiro',
  PIX: 'PIX',
  CREDIT_CARD: 'Crédito',
  DEBIT_CARD: 'Débito',
  MEAL_VOUCHER: 'Vale-refeição',
  OTHER: 'Outros',
};
type Channel = keyof typeof channels;
type Payment = keyof typeof methods;
export function salesChannel(
  o: Partial<
    Record<
      | 'totem_device_id'
      | 'waiter_id'
      | 'tab_id'
      | 'origin'
      | 'fulfillment_type',
      string | null
    >
  >,
): Channel {
  if (o.totem_device_id != null) return 'TOTEM';
  if (
    o.waiter_id != null ||
    o.tab_id != null ||
    o.fulfillment_type === 'DINE_IN'
  )
    return 'MESA';
  if (o.origin === 'pos') return 'BALCAO_PDV';
  return o.fulfillment_type === 'DELIVERY'
    ? 'DELIVERY'
    : o.fulfillment_type === 'PICKUP'
      ? 'RETIRADA'
      : 'OUTROS';
}
export const labels = {
  register_id: 'Caixa',
  operator_id: 'Operador',
  cash_session_id: 'Turno',
  payment_method: 'Pagamento',
  channel: 'Canal',
  category_id: 'Categoria',
  product_id: 'Produto',
};
export type Filters = Partial<Record<keyof typeof labels, string>>;
export type Query = { from: string; to: string; filters: Filters };
export const metrics = {
  revenue: 'Receita',
  orders: 'Pedidos',
  average_ticket: 'Ticket médio',
  items_per_sale: 'Itens por venda',
  returns: 'Devoluções',
  net_revenue: 'Receita líquida',
  customers: 'Clientes',
};
export type Metric = keyof typeof metrics;
export type Sale = {
  order_number: number;
  created_at: string;
  channel: Channel;
  operator: string | null;
  methods: Payment[];
  total_amount: number;
  items: { name: string; quantity: number }[] | null;
};
export interface SalesReport {
  kpis: Record<Metric, number>;
  delta: Record<Metric, number | null>;
  grain: 'hour' | 'day';
  series: { stamp: string; revenue: number }[];
  by_channel: { channel: Channel; revenue: number; orders: number }[];
  by_payment: { method: Payment; revenue: number }[];
  by_category: { name: string; revenue: number }[];
  operators: {
    staff: string;
    name: string;
    avatar: string | null;
    orders: number;
    revenue: number;
    average_ticket: number;
  }[];
  top_products: {
    name: string;
    photo: string | null;
    category: string;
    quantity: number;
    revenue: number;
  }[];
  detail: Sale[];
  options: Partial<Record<keyof Filters, Record<string, string> | null>>;
}
export const money = (n: number) =>
  n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
export const decimal = (n: number) => n.toLocaleString('pt-BR');
export const dateTime = (iso: string) =>
  new Date(iso).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' });
export const paymentNames = (s: Sale) =>
  s.methods.map((m) => methods[m] ?? methods.OTHER).join(' + ');
export async function fetchSales(
  tenant: string,
  { from, to, filters }: Query,
  page = 1,
): Promise<SalesReport> {
  const { data, error } = await supabase.rpc('report_sales', {
    p_tenant: tenant,
    p_from: from,
    p_to: to,
    p_filters: { ...filters, page },
  });
  if (error || !data) throw error ?? new Error('Sem resposta');
  return data;
}
