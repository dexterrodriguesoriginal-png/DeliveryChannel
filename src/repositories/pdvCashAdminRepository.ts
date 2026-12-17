import { supabase } from '../lib/supabase';
import { toPdvError } from '../pdv/pdvErrors';
export interface CashAccess {
  view: boolean;
  reconcile: boolean;
}
export interface CashRules {
  pdv_blind_close: boolean;
  pdv_show_difference: boolean;
  pdv_withdrawal_limit: number;
  pdv_close_diff_limit: number;
}
type Totals = Record<string, number>;
interface Sale {
  number: string;
  at_time: string;
  amount: number;
}
export interface CashCard {
  id: string;
  register: { id: string; number: number; name: string };
  operator_name: string;
  operator_id: string;
  opened_at: string;
  closed_at: string | null;
  opening_float: number;
  status: 'OPEN' | 'CLOSED' | 'RECONCILED';
  sale_count: number;
  return_count?: number;
  return_total?: number;
  total: number;
  last_sale: Sale | null;
  expected: Totals;
  methods: Totals | null;
  withdrawal: number;
  supply: number;
  approvals: number;
  delta: number | null;
  difference: Totals | null;
}
export interface CashDetail extends CashCard {
  receipts?: import('../pdv/modes/api').Breakdown;
  returns?: import('../pdv/returns/returns').ReturnReceipt[];
  pix_reviews?: string | null;
  counted: Totals | null;
  notes: string | null;
  reconciler: string | null;
  reconciled_at: string | null;
  reconcile_note: string | null;
  events: Array<
    Partial<Sale> & {
      at_time: string;
      kind: string;
      actor?: string;
      approver?: string;
      reason?: string;
      methods?: string;
      result?: string;
    }
  >;
}
export interface CashPage {
  items: CashCard[];
  registers: Record<string, string> | null;
  operators: Record<string, string> | null;
}
export interface CashFilters {
  from: string;
  to: string;
  status: string;
  register: string;
  operator: string;
}
async function call<T>(name: string, tenant: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.rpc(name, { p_tenant: tenant, ...args });
  if (error || data == null) throw toPdvError(error);
  return data as T;
}
export const cashAdmin = {
  access: (t: string) => call<CashAccess>('pdv_cash_access', t),
  live: (t: string) => call<CashCard[]>('pdv_live_registers', t),
  history: (t: string, f: CashFilters, before?: string) =>
    call<CashPage>('pdv_cash_history', t, {
      p_from: f.from,
      p_to: f.to,
      p_status: f.status || null,
      p_register: f.register || null,
      p_operator: f.operator || null,
      p_before: before ?? null,
      p_limit: 50,
    }),
  detail: (t: string, id: string) => call<CashDetail>('pdv_receipts_detail', t, { p_session: id }),
  reconcile: (t: string, id: string, note: string) =>
    call<{ status: 'RECONCILED' }>('reconcile_cash_session', t, {
      p_session: id,
      p_note: note.trim(),
      p_expected_status: 'CLOSED',
    }),
  settings: (t: string) => call<CashRules>('pdv_get_cash_settings', t),
  save: (t: string, rules: CashRules) => call<CashRules>('pdv_save_cash_settings', t, { p_settings: rules }),
  watch(t: string, refresh: () => void, online: (status: boolean) => void) {
    const channel = supabase.channel('cash-admin-' + t);
    let timer: ReturnType<typeof setTimeout>;
    for (const table of ['pdv_cash_sessions', 'pdv_cash_movements']) {
      channel.on(
        'postgres_changes',
        { schema: 'public', table, event: '*', filter: 'tenant_id=eq.' + t },
        () => {
          clearTimeout(timer);
          timer = setTimeout(refresh, 350);
        },
      );
    }
    channel.subscribe((status) => online(status === 'SUBSCRIBED'));
    const poll = setInterval(refresh, 30000);
    return () => {
      clearInterval(poll);
      clearTimeout(timer);
      void supabase.removeChannel(channel);
    };
  },
};
