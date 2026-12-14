import { supabase } from '../lib/supabase';
import {
  decimal,
  type Query,
  type SalesReport,
  type channels,
} from './salesReport';
export const pct = (value: number) => decimal(value) + '%';
export type Target = { name: string; avatar?: string | null };
export type Draft = {
  scope: 'DEFAULT' | 'ROLE' | 'STAFF';
  scope_ref: string | null;
  percent: number;
  base: 'NET_SALES' | 'GROSS';
  include_delivery_fee: boolean;
  valid_from: string;
};
export type Rule = Draft & Target & { id: string; valid_to: string | null };
export type Rules = {
  rules: Rule[];
  history: Rule[];
  roles: { id: string; name: string }[];
  staff: (Target & { user_id: string; role: string })[];
};
export const cards = {
  commission: 'Comissão total',
  base: 'Base comissionável',
  effective_percent: '% efetivo',
  returns_commission: 'Devoluções abatidas',
  unassigned_sales: 'Vendas sem funcionário',
};
type Totals = {
  orders: number;
  base: number;
  commission: number;
  returns_commission: number;
  gross_commission: number;
  effective_percent: number;
};
export type Member = Target &
  Totals & { user_id: string; role: string | null; rule_label: string };
export type CommissionReport = {
  kpis: Totals & {
    staff_count: number;
    returns: number;
    unassigned_sales: number;
    unassigned_orders: number;
  };
  delta: Record<keyof typeof cards, number | null>;
  grain: 'hour' | 'day';
  series: { stamp: string; commission: number }[];
  by_staff: Member[];
  by_role: {
    role: string | null;
    orders: number;
    base: number;
    commission: number;
  }[];
  options: SalesReport['options'] & { role?: Record<string, string> | null };
  has_rules: boolean;
};
export type Entry = {
  type: 'SALE' | 'RETURN';
  order_number: number;
  created_at: string;
  channel: keyof typeof channels;
  base: number;
  percent: number;
  commission: number;
};
export type Detail = { count: number; rows: Entry[] };
async function call<T>(
  name: string,
  tenant: string,
  args: Record<string, unknown> = {},
): Promise<T> {
  const { data, error } = await supabase.rpc(name, {
    p_tenant: tenant,
    ...args,
  });
  if (error || !data) throw error ?? new Error('Sem resposta');
  return data;
}
export const listRules = (tenant: string) =>
  call<Rules>('list_commission_rules', tenant);
export const saveRule = (tenant: string, d: Draft) =>
  call<Draft>(
    'save_commission_rule',
    tenant,
    Object.fromEntries(
      Object.entries(d).map(([key, value]) => ['p_' + key, value]),
    ),
  );
export const endRule = (tenant: string, id: string, date: string) =>
  call('end_commission_rule', tenant, { p_rule: id, p_valid_to: date });
export const fetchCommission = (
  tenant: string,
  { from, to, filters }: Query,
  page = 1,
) =>
  call<CommissionReport>('report_commission', tenant, {
    p_from: from,
    p_to: to,
    p_filters: { ...filters, page },
  });
export const fetchDetail = (
  tenant: string,
  { from, to }: Query,
  staff: string,
  page = 1,
) =>
  call<Detail>('report_commission_detail', tenant, {
    p_from: from,
    p_to: to,
    p_staff: staff,
    p_page: page,
  });
