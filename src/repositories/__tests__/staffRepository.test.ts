import { beforeEach, describe, expect, it, vi } from 'vitest';

const h = vi.hoisted(() => ({ rpc: vi.fn(), invoke: vi.fn() }));
vi.mock('../../lib/supabase', () => ({ supabase: { rpc: h.rpc, functions: { invoke: h.invoke } }, isSupabaseConfigured: true }));
import { mapStaffRow, staffRepository, staffRpcMessage } from '../staffRepository';

beforeEach(() => { h.rpc.mockReset(); h.invoke.mockReset(); });

describe('staffRepository', () => {
  it('mapeia linhas do staff_list', () => {
    expect(mapStaffRow({ user_id: 'u1', username: 'ana', display_name: 'Ana', role: 'CASHIER', source: 'STAFF', active: true, has_pin: true, last_login_at: null }))
      .toMatchObject({ userId: 'u1', username: 'ana', name: 'Ana', role: 'CASHIER', source: 'STAFF', active: true, hasPin: true, lastLoginAt: null });
  });
  it('lista; sem migration devolve null (recurso escondido)', async () => {
    h.rpc.mockResolvedValueOnce({ data: [{ user_id: 'u1', username: 'ana', role: 'CASHIER' }], error: null });
    expect(await staffRepository.list('t')).toHaveLength(1);
    expect(h.rpc).toHaveBeenCalledWith('staff_list', { p_tenant: 't' });
    h.rpc.mockResolvedValueOnce({ data: null, error: { code: 'PGRST202', message: 'Could not find the function' } });
    expect(await staffRepository.list('t')).toBeNull();
  });
  it('ações de conta vão para a Edge Function staff-admin e erros de negócio viram mensagem', async () => {
    h.invoke.mockResolvedValueOnce({ data: { ok: true }, error: null });
    await staffRepository.setActive('t', 'u', false);
    expect(h.invoke).toHaveBeenCalledWith('staff-admin', { body: { action: 'set_active', tenantId: 't', userId: 'u', active: false } });
    h.invoke.mockResolvedValueOnce({ data: null, error: { context: new Response(JSON.stringify({ ok: false, code: 'USERNAME_ACTIVE', message: 'Já existe.' }), { status: 409 }) } });
    await expect(staffRepository.create({ tenantId: 't', name: 'A', username: 'ana', password: 'x'.repeat(8), role: 'CASHIER' })).rejects.toMatchObject({ code: 'USERNAME_ACTIVE', message: 'Já existe.' });
  });
  it('PIN fraco e falta de permissão têm mensagens claras', () => {
    expect(staffRpcMessage({ code: '22023', message: 'WEAK_PIN: x' })).toMatch(/PIN fraco/);
    expect(staffRpcMessage({ code: '42501', message: 'FORBIDDEN: x' })).toMatch(/permissão/);
  });
});
