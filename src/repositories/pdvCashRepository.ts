import { supabase } from '../lib/supabase';
import { PdvError, toPdvError } from '../pdv/pdvErrors';

export type Kind = 'SUPPLY' | 'WITHDRAWAL';
export type Method = 'CASH' | 'CREDIT' | 'DEBIT' | 'PIX' | 'VOUCHER' | 'OTHER';
export type Count = { CASH: number } & Partial<Record<Method, number>>;
export type Reason =
  'REFORCO_TROCO' | 'COFRE' | 'DEPOSITO_BANCO' | 'PAGAMENTO_FORNECEDOR' | 'TROCO_OUTRO_CAIXA' | 'OUTRO';
export type Approval =
  | { ok: true; approval_token: string; expires_at: string; approver_name: string }
  | { ok: false; reason: 'DENIED' | 'BAD_CREDENTIALS' | 'LOCKED' | 'RATE_LIMITED' };
type Entry = { kind: Kind; amount: number; reason: string; created_at: string };
export type Movement = Entry & {
  id: string;
  operator: string;
  approved_by: string | null;
  approver: string | null;
  replayed: boolean;
};
export type Closed = { status: 'CLOSED'; closed_at: string } & (
  | { close_mode: 'BLIND'; difference_registered?: boolean }
  | { close_mode: 'OPEN'; expected: Count; counted: Count; difference: Count }
);
export type Summary = {
  operator: string;
  register: string;
  opening_float: number;
  opened_at: string;
  sale_count: number;
  sales: { number: number; created_at: string; amount?: number }[];
  movements: Entry[];
  pdv_blind_close: boolean;
  pdv_show_difference: boolean;
  pdv_withdrawal_limit: number;
  pdv_close_diff_limit: number;
};

async function call<T>(name: string, device: string, args: Record<string, unknown> = {}): Promise<T> {
  try {
    const { data, error } = await supabase.rpc(name, { p_device_token: device, ...args });
    if (error || !data) throw error;
    return data as T;
  } catch (e) {
    throw toPdvError(e);
  }
}
function reais(cents: number) {
  if (!Number.isSafeInteger(cents) || cents < 0) throw new PdvError('Confira o valor.', 'INVALID_AMOUNT');
  return cents / 100;
}
export const getMyCashSummary = (device: string) => call<Summary>('pdv_my_cash_summary', device);
export async function grantApproval(
  device: string,
  action: 'WITHDRAWAL' | 'CLOSE_DIFFERENCE' | 'RETURN',
  cents: number,
  user: string,
  pin: string,
) {
  return call<Approval>('pdv_grant_approval', device, {
    p_action: action,
    p_amount: reais(cents),
    p_approver_username: user.trim(),
    p_pin: pin,
  });
}
export async function createCashMovement(
  device: string,
  kind: Kind,
  cents: number,
  reason: Reason,
  text: string,
  key: string,
  token?: string,
) {
  return call<Movement>('pdv_cash_movement', device, {
    p_kind: kind,
    p_amount: reais(cents),
    p_reason_code: reason,
    p_reason_text: text.trim() || null,
    p_client_key: key,
    p_approval_token: token ?? null,
  });
}
export async function closeCashSession(device: string, count: Count, notes: string, token?: string) {
  return call<Closed>('pdv_close_cash_session', device, {
    p_counted: Object.fromEntries(Object.entries(count).map(([k, v]) => [k, reais(v)])),
    p_notes: notes.trim() || null,
    p_approval_token: token ?? null,
  });
}
