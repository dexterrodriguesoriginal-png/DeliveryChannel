import { supabase } from '../lib/supabase';
import type { Query, Sale } from './salesReport';
export const origins = {
  SALE: 'Custo da venda',
  HISTORY: 'Histórico',
  ESTIMATED: 'Estimado',
  NONE: 'Sem custo',
};
export const views = {
  PRODUCT: 'Produto',
  CATEGORY: 'Categoria',
  CUSTOMER: 'Cliente',
  PERIOD: 'Período',
};
export const percentage = (v: number | null) =>
  v == null
    ? '—'
    : v.toLocaleString('pt-BR', {
        minimumFractionDigits: 1,
        maximumFractionDigits: 1,
      }) + '%';
export const partialCoverage = (v: number) => v < 80;
type Amounts = {
  quantity: number;
  revenue: number;
  cost: number | null;
  profit: number | null;
  margin_percent: number | null;
};
export type ProfitRow = Amounts & {
  origin: keyof typeof origins;
  name: string;
  product_id: string | null;
  photo: string | null;
  cost_coverage_percent: number | null;
};
export type ProfitLine = Amounts &
  Pick<Sale, 'channel' | 'created_at' | 'order_number'> & {
    origin: keyof typeof origins;
    origin_label: string;
    unit_cost: number | null;
    restocked: boolean | null;
  };
export type Detail = { rows: ProfitLine[]; count: number; totals: Amounts };
export type ProfitReport = {
  count: number;
  rows: ProfitRow[];
  low_margin: ProfitRow[];
  kpis: Omit<Amounts, 'quantity'> & {
    cost_coverage_percent: number;
    low_margin_count: number;
    zero_or_missing_cost_products: number;
    revenue_without_cost: number;
    returns_revenue: number;
    damaged_cost: number;
    coverage_by_origin: Record<keyof typeof origins, number>;
  };
  delta: Record<string, number | null>;
  series: (Pick<Amounts, 'revenue' | 'cost' | 'profit'> & {
    name: string;
    stamp: string;
  })[];
  options: Record<string, Record<string, string> | null>;
};
async function call<T>(
  name: string,
  tenant: string,
  q: Query,
  args: object,
): Promise<T> {
  const { data, error } = await supabase.rpc(name, {
    p_tenant: tenant,
    p_from: q.from,
    p_to: q.to,
    ...args,
  });
  if (error || !data) throw error ?? new Error('Sem resposta');
  return data;
}
export function fetchProfit(tenant: string, q: Query, page: number) {
  const filters: { low_margin?: string } & Query['filters'] = q.filters;
  return call<ProfitReport>('report_profitability', tenant, q, {
    p_filters: {
      ...filters,
      ...(filters.low_margin != null
        ? { low_margin: Number(filters.low_margin) }
        : {}),
      page,
    },
  });
}
export const fetchProfitDetail = (
  tenant: string,
  q: Query,
  product: string,
  page: number,
) =>
  call<Detail>('report_profitability_detail', tenant, q, {
    p_product: product,
    p_page: page,
  });
