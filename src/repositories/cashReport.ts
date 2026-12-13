import { supabase } from '../lib/supabase';
import { methods, type Query, type SalesReport } from './salesReport';
export const cashMethods = {
  CASH: methods.CASH,
  PIX: methods.PIX,
  CREDIT: methods.CREDIT_CARD,
  DEBIT: methods.DEBIT_CARD,
  VOUCHER: methods.MEAL_VOUCHER,
  OTHER: methods.OTHER,
};
export const statuses = {
  OPEN: 'Aberto',
  CLOSED: 'Fechado',
  RECONCILED: 'Conciliado',
  PENDING: 'Pendente de conciliação',
};
export const indicators = {
  balance: 'Saldo do período',
  inflow: 'Entradas',
  outflow: 'Saídas',
  cash_balance: 'Dinheiro em gaveta',
  closing_difference: 'Diferença de fechamento',
  sessions_pending: 'Sessões pendentes de conciliação',
};
export type CashMetric = keyof typeof indicators;
type Amounts = Record<string, number> | null;
export const sumAmounts = (values: Amounts) =>
  values ? Object.values(values).reduce((a, b) => a + b, 0) : null;
export function signedAmount(kind: string, amount: number) {
  return ['WITHDRAWAL', 'REFUND'].includes(kind) ? -amount : amount;
}
export interface Session {
  id: string;
  register: string;
  operator_name: string;
  avatar: string | null;
  opened_at: string;
  closed_at: string | null;
  status: Exclude<keyof typeof statuses, 'PENDING'>;
  opening_float: number;
  total: number;
  withdrawal: number;
  supply: number;
  return_total: number;
  expected: Amounts;
  counted: Amounts;
  difference: Amounts;
  reconciled: boolean;
  reconciler: string | null;
}
type Flow = { inflow: number; outflow: number; balance: number };
type Metric =
  | CashMetric
  | 'opening'
  | 'sales'
  | 'supply'
  | 'adjustments'
  | 'withdrawals'
  | 'refunds'
  | 'shortage'
  | 'overage'
  | 'sessions_open'
  | 'sessions_closed'
  | 'sessions_reconciled';
export interface CashReport {
  kpis: Record<Metric, number>;
  delta: Record<Metric, number | null>;
  grain: 'hour' | 'day';
  series: (Flow & { stamp: string })[];
  by_method: (Flow & { method: keyof typeof cashMethods; label: string })[];
  by_kind: { kind: string; balance: number }[];
  sessions: Session[];
  count: number;
  options: SalesReport['options'];
}
export async function fetchCash(
  tenant: string,
  { from, to, filters }: Query,
  page = 1,
): Promise<CashReport> {
  const { status, ...rest } = filters as Query['filters'] & { status?: string };
  const { data, error } = await supabase.rpc('report_cash', {
    p_tenant: tenant,
    p_from: from,
    p_to: to,
    p_filters: {
      ...rest,
      ...(status ? { status: status === 'PENDING' ? 'CLOSED' : status } : {}),
      page,
    },
  });
  if (error || !data) throw error ?? new Error('Sem resposta');
  return data;
}
