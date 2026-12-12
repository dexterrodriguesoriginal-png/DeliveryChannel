import { supabase } from '../lib/supabase';
import { PdvError, toPdvError } from '../pdv/pdvErrors';

export type PdvCatalogItem = {
  kind?: 'PRODUCT';
  productId: string;
  quantity: number;
  soldByWeight: boolean;
  notes?: string;
  options?: Array<{ groupId: string; optionId: string; qty: number; fraction?: number | null }>;
} & ({ source?: 'catalog'; campaignItemId?: never } | { source: 'campaign'; campaignItemId: string });

export type PdvCustomItem = {
  kind: 'CUSTOM';
  name: string;
  unitPrice: number;
  quantity: number;
  notes?: string;
};

export type PdvSalePayment = { amount: number; reference?: string } & (
  | { method: 'CASH'; received?: number }
  | { method: 'PIX' | 'CREDIT_CARD' | 'DEBIT_CARD' | 'OTHER'; received?: never }
);

export interface PdvSaleInput {
  deviceToken: string;
  idempotencyKey: string;
  items: Array<PdvCatalogItem | PdvCustomItem>;
  payments: PdvSalePayment[];
  customerName?: string;
  customerPhone?: string;
  customerId?: string;
  couponCode?: string;
  notes?: string;
}

export interface PdvSaleSummary {
  order_id: string;
  order_number: number;
  subtotal: number;
  discount: number;
  delivery_fee: number;
  total_amount: number;
  status: 'DELIVERED';
  payment_status: 'PENDING' | 'PAID';
  coupon: { code: string; discount: number } | null;
  prep_time_minutes: number | null;
  items: Array<{
    product_id: string | null; quantity: number; unit_price: number; original_unit_price: number | null;
    is_promotional: boolean; discount_amount: number;
  }>;
  payment: { method: Exclude<PdvSalePayment['method'], 'OTHER'>; pix_available: boolean };
  replayed: boolean;
  cashSessionId: string;
  payments: Array<{ method: PdvSalePayment['method']; amount: number; received: number | null; change: number }>;
}

function serializeItem(item: PdvCatalogItem | PdvCustomItem) {
  const weighted = item.kind !== 'CUSTOM' && item.soldByWeight && item.source !== 'campaign';
  const qty = item.quantity;
  if (weighted ? !(qty >= 0.001 && qty <= 9999.999 && Number(qty.toFixed(3)) === qty)
    : !Number.isInteger(qty) || qty < 1 || qty > 999) {
    throw new PdvError(weighted ? 'Informe de 0,001 a 9999,999 com até três casas decimais.'
      : 'Informe uma quantidade inteira de 1 a 999.', 'INVALID_QUANTITY');
  }
  if (item.kind === 'CUSTOM') return item;
  const { kind, soldByWeight, ...line } = item;
  if (!line.options) return line;
  return { ...line, options: line.options.map(({ groupId, optionId, qty, fraction }) => ({
    group_id: groupId, option_id: optionId, qty, fraction: fraction ?? null,
  })) };
}

export async function createPdvSale(input: PdvSaleInput, client = supabase): Promise<PdvSaleSummary> {
  try {
    const { data, error } = await client.rpc('pos_sale_v3', {
      p_device_token: input.deviceToken,
      p_items: input.items.map(serializeItem),
      p_payments: input.payments,
      p_idempotency_key: input.idempotencyKey,
      p_customer_name: input.customerName ?? null,
      p_customer_phone: input.customerPhone ?? null,
      p_customer_id: input.customerId ?? null,
      p_coupon_code: input.couponCode ?? null,
      p_notes: input.notes ?? null,
    });
    if (error || !data) throw error;
    return data as PdvSaleSummary;
  } catch (error) {
    throw toPdvError(error);
  }
}
