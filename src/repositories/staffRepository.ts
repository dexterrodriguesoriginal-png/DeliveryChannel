import { supabase } from '../lib/supabase';
import { mapStrictRpcError } from '../lib/rpcErrors';
import { isMissingSchemaError } from './mesasQrRepository';
import type { StaffRole } from '../lib/staff/staffIdentity';

/** PDV v2 — E1 (migration 20261208000100): funcionários com login próprio, PIN e suspensão. Some sem a migration. */

export interface StaffMember {
  userId: string; username: string; name: string; role: StaffRole; phone: string | null; avatarUrl: string | null;
  shiftLabel: string | null; source: 'STAFF' | 'WAITER'; active: boolean; hasPin: boolean;
  lastLoginAt: string | null; createdAt: string | null;
}
export interface CreateStaffInput { tenantId: string; name: string; username: string; password: string; role: StaffRole; phone?: string; shiftLabel?: string }
export interface UpdateStaffInput { tenantId: string; userId: string; name: string; role: StaffRole; phone?: string; shiftLabel?: string }

export class StaffAdminError extends Error {
  constructor(message: string, readonly code: string, readonly userId?: string) { super(message); }
}

export const mapStaffRow = (r: any): StaffMember => ({
  userId: String(r.user_id), username: String(r.username ?? ''), name: String(r.display_name || r.username || 'Funcionário'),
  role: r.role as StaffRole, phone: r.phone ?? null, avatarUrl: r.avatar_url ?? null, shiftLabel: r.shift_label ?? null,
  source: r.source === 'WAITER' ? 'WAITER' : 'STAFF', active: r.active === true, hasPin: r.has_pin === true,
  lastLoginAt: r.last_login_at ?? null, createdAt: r.created_at ?? null,
});

/** Mensagem amigável a partir de erro de RPC (códigos conhecidos do banco; o resto é genérico). */
export function staffRpcMessage(error: unknown): string {
  const err = error as { code?: string; message?: string } | null;
  const msg = String(err?.message || '');
  if (/WEAK_PIN|PIN_WEAK/.test(msg) || err?.code === '22023') return 'PIN fraco. Use 4 a 6 números, sem sequências (1234) nem repetições (1111).';
  if (err?.code === '42501' || /FORBIDDEN/.test(msg)) return 'Você não tem permissão para esta alteração.';
  if (err?.code === 'P0002' || /STAFF_NOT_FOUND/.test(msg)) return 'Funcionário não encontrado nesta loja.';
  return mapStrictRpcError(err);
}

async function readInvokeError(error: any): Promise<StaffAdminError> {
  try {
    const response = error?.context;
    const body = await (typeof response?.clone === 'function' ? response.clone() : response)?.json?.();
    const message = typeof body?.message === 'string' ? body.message : '';
    if (/invalid jwt|jwt expired|missing authorization/i.test(message)) return new StaffAdminError('Sessão expirada. Entre novamente para gerenciar a equipe.', 'UNAUTHENTICATED');
    if (body?.ok === false && message) return new StaffAdminError(message, String(body.code || 'ERROR'), body.userId);
  } catch { /* corpo ilegível */ }
  if (error?.name === 'FunctionsFetchError') return new StaffAdminError('Não foi possível conectar ao servidor. Verifique sua conexão e tente novamente.', 'NETWORK');
  return new StaffAdminError('Não foi possível concluir a ação. Tente novamente em instantes.', 'ERROR');
}

async function adminCall(payload: Record<string, unknown>): Promise<{ userId?: string; username?: string }> {
  const { data, error } = await supabase.functions.invoke('staff-admin', { body: payload });
  if (error) throw await readInvokeError(error);
  const res = data as any;
  if (!res?.ok) throw new StaffAdminError(res?.message || 'Não foi possível concluir a ação.', res?.code || 'ERROR', res?.userId);
  return res;
}

export interface StaffRepository {
  /** `null` = recurso indisponível (migration não aplicada). */
  list(tenantId: string): Promise<StaffMember[] | null>;
  create(input: CreateStaffInput): Promise<{ userId?: string; username?: string }>;
  update(input: UpdateStaffInput): Promise<void>;
  resetPassword(tenantId: string, userId: string, password: string): Promise<void>;
  setActive(tenantId: string, userId: string, active: boolean): Promise<void>;
  setPin(tenantId: string, userId: string, pin: string): Promise<void>;
  clearPin(tenantId: string, userId: string): Promise<void>;
}

export const staffRepository: StaffRepository = {
  async list(tenantId) {
    const { data, error } = await supabase.rpc('staff_list', { p_tenant: tenantId });
    if (error) {
      if (isMissingSchemaError(error)) return null;
      throw new Error(staffRpcMessage(error));
    }
    return Array.isArray(data) ? data.map(mapStaffRow) : [];
  },
  create: (input) => adminCall({ action: 'create', ...input }),
  async update(input) { await adminCall({ action: 'update', ...input }); },
  async resetPassword(tenantId, userId, password) { await adminCall({ action: 'reset_password', tenantId, userId, password }); },
  async setActive(tenantId, userId, active) { await adminCall({ action: 'set_active', tenantId, userId, active }); },
  async setPin(tenantId, userId, pin) {
    const { error } = await supabase.rpc('staff_set_pin', { p_tenant: tenantId, p_user: userId, p_pin: pin });
    if (error) throw new Error(staffRpcMessage(error));
  },
  async clearPin(tenantId, userId) {
    const { error } = await supabase.rpc('staff_clear_pin', { p_tenant: tenantId, p_user: userId });
    if (error) throw new Error(staffRpcMessage(error));
  },
};
