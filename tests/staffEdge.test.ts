import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { createStaffAdminHandler } from '../supabase/functions/staff-admin/handler';
import { createStaffLoginHandler } from '../supabase/functions/staff-login/handler';

const TENANT = '20000000-0000-0000-0000-000000000001';
const OWNER = '20000000-0000-0000-0000-000000000002';
const STAFF = '20000000-0000-0000-0000-000000000003';
const OLD = '20000000-0000-0000-0000-000000000004';
const TICKET = '20000000-0000-0000-0000-0000000000aa';
const env = { url: 'https://supabase.test', anon: 'anon-key', service: 'service-key' };
const createInput = { action: 'create', tenantId: TENANT, name: 'Ana Caixa', phone: '(11) 98888-7777', username: 'Ana', role: 'CASHIER', password: 'senha1234', shiftLabel: 'Manhã' };

let caller: any, admin: any, factory: any, handler: ReturnType<typeof createStaffAdminHandler>;
let rpcData: Record<string, any>;
const post = (body: Record<string, unknown>, token = 'caller-jwt') => handler(new Request('https://edge.test/staff-admin', {
  method: 'POST', headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), 'Content-Type': 'application/json' }, body: JSON.stringify(body),
}));

beforeEach(() => {
  vi.spyOn(console, 'error').mockImplementation(() => {});
  rpcData = { staff_username_state: { state: 'FREE' }, staff_reusable_identity: null, auth_provision_ticket_issue: TICKET };
  caller = { auth: { getUser: vi.fn().mockResolvedValue({ data: { user: { id: OWNER } }, error: null }) }, rpc: vi.fn().mockResolvedValue({ data: true, error: null }) };
  admin = {
    auth: { admin: {
      createUser: vi.fn().mockResolvedValue({ data: { user: { id: STAFF } }, error: null }),
      deleteUser: vi.fn().mockResolvedValue({ error: null }), updateUserById: vi.fn().mockResolvedValue({ error: null }),
    } },
    rpc: vi.fn().mockImplementation((fn: string) => Promise.resolve({ data: fn in rpcData ? rpcData[fn] : true, error: null })),
    from: vi.fn().mockImplementation(() => {
      const query: any = { select: vi.fn(), eq: vi.fn(), maybeSingle: vi.fn().mockResolvedValue({ data: { slug: 'loja-a' }, error: null }) };
      query.select.mockReturnValue(query); query.eq.mockReturnValue(query); return query;
    }),
  };
  // A loja é lida com a sessão do chamador (mesmo mock de tabela do admin).
  caller.from = (...args: any[]) => admin.from(...args);
  factory = vi.fn().mockImplementation((_url: string, key: string) => key === env.anon ? caller : admin);
  handler = createStaffAdminHandler(factory, env);
});
afterEach(() => vi.restoreAllMocks());

describe('staff-admin', () => {
  it('preflight sem criar cliente; exige JWT antes de qualquer service role', async () => {
    expect((await handler(new Request('https://edge.test', { method: 'OPTIONS' }))).status).toBe(200);
    expect((await post(createInput, '')).status).toBe(401);
    expect(factory).not.toHaveBeenCalled();
    caller.auth.getUser.mockResolvedValueOnce({ data: { user: null }, error: { message: 'bad' } });
    expect((await post(createInput)).status).toBe(401);
    expect(factory).toHaveBeenCalledTimes(1);
  });

  it('exige OWNER/MANAGER e manage_team na loja informada', async () => {
    caller.rpc.mockResolvedValueOnce({ data: false, error: null });
    expect((await post(createInput)).status).toBe(403);
    expect(caller.rpc).toHaveBeenCalledWith('is_tenant_owner_or_manager', { p_tenant_id: TENANT });
    caller.rpc.mockResolvedValueOnce({ data: true, error: null }).mockResolvedValueOnce({ data: false, error: null });
    expect((await post(createInput)).status).toBe(403);
    expect(caller.rpc).toHaveBeenCalledWith('has_store_permission', { p_tenant: TENANT, p_perm: 'manage_team' });
    expect(admin.auth.admin.createUser).not.toHaveBeenCalled();
  });

  it('cria a conta com e-mail sintético, metadados confiáveis e provisiona na mesma loja', async () => {
    const res = await post(createInput);
    expect(await res.json()).toEqual({ ok: true, userId: STAFF, username: 'ana' });
    expect(admin.auth.admin.createUser).toHaveBeenCalledWith({
      email: 'ana.loja-a@staff.deliverychannel.local', password: 'senha1234', email_confirm: true,
      user_metadata: { name: 'Ana Caixa', staff: true, provision_ticket: TICKET }, app_metadata: { staff_tenant_id: TENANT },
    });
    expect(admin.rpc).toHaveBeenCalledWith('staff_provision', expect.objectContaining({
      p_tenant: TENANT, p_user: STAFF, p_role: 'CASHIER', p_phone: '11988887777', p_shift_label: 'Manhã', p_created_by: OWNER,
    }));
  });

  it('emite o tíquete de provisão (loja + tipo + e-mail exato) antes de criar a conta; sem tíquete não cria', async () => {
    await post(createInput);
    expect(admin.rpc).toHaveBeenCalledWith('auth_provision_ticket_issue', {
      p_tenant: TENANT, p_kind: 'STAFF', p_email: 'ana.loja-a@staff.deliverychannel.local', p_actor: OWNER,
    });
    const order = admin.rpc.mock.invocationCallOrder[admin.rpc.mock.calls.findIndex((c: any[]) => c[0] === 'auth_provision_ticket_issue')];
    expect(order).toBeLessThan(admin.auth.admin.createUser.mock.invocationCallOrder[0]);
    admin.auth.admin.createUser.mockClear();
    rpcData.auth_provision_ticket_issue = null;
    expect((await post(createInput)).status).toBe(500);
    admin.rpc.mockImplementationOnce(() => Promise.resolve({ data: { state: 'FREE' }, error: null }))
      .mockImplementationOnce(() => Promise.resolve({ data: null, error: { code: '54000', message: 'RATE_LIMITED: muitos' } }));
    expect((await post(createInput)).status).toBe(429);
    expect(admin.auth.admin.createUser).not.toHaveBeenCalled();
  });

  it('valida entrada: função de garçom não é criada aqui; senha curta; telefone ruim', async () => {
    expect((await post({ ...createInput, role: 'WAITER' })).status).toBe(400);
    expect((await post({ ...createInput, role: 'OWNER' })).status).toBe(400);
    expect((await post({ ...createInput, password: '123' })).status).toBe(400);
    expect((await post({ ...createInput, phone: '12' })).status).toBe(400);
    expect((await post({ ...createInput, username: 'a' })).status).toBe(400);
    expect(admin.auth.admin.createUser).not.toHaveBeenCalled();
  });

  it('usuário já ativo/suspenso/de garçom dá 409 explicado', async () => {
    for (const [state, code] of [['ACTIVE', 'USERNAME_ACTIVE'], ['INACTIVE', 'USERNAME_INACTIVE'], ['TAKEN', 'USERNAME_TAKEN']]) {
      rpcData.staff_username_state = { state, user_id: OLD };
      const res = await post(createInput);
      expect(res.status).toBe(409);
      expect((await res.json()).code).toBe(code);
    }
    expect(admin.auth.admin.createUser).not.toHaveBeenCalled();
  });

  it('falha na provisão NUNCA apaga a conta: bloqueia (quarentena) e devolve erro', async () => {
    admin.rpc.mockImplementation((fn: string) => Promise.resolve(fn === 'staff_provision'
      ? { data: null, error: { code: 'XX000', message: 'boom' } }
      : { data: fn in rpcData ? rpcData[fn] : true, error: null }));
    const res = await post(createInput);
    expect(res.status).toBe(500);
    expect(admin.auth.admin.updateUserById).toHaveBeenCalledWith(STAFF, { ban_duration: '876000h' });
    expect(admin.auth.admin.deleteUser).not.toHaveBeenCalled();
  });

  it('reaproveita conta em quarentena com o mesmo usuário: desbloqueia e troca a senha', async () => {
    admin.auth.admin.createUser.mockResolvedValueOnce({ data: null, error: { code: 'email_exists', message: 'already registered' } });
    rpcData.staff_reusable_identity = OLD;
    const res = await post(createInput);
    expect(await res.json()).toEqual({ ok: true, userId: OLD, username: 'ana' });
    expect(admin.auth.admin.updateUserById).toHaveBeenCalledWith(OLD, expect.objectContaining({ password: 'senha1234', ban_duration: 'none' }));
    expect(admin.rpc).toHaveBeenCalledWith('staff_provision', expect.objectContaining({ p_user: OLD }));
  });

  it('e-mail duplicado sem conta reaproveitável é 409 e não altera ninguém', async () => {
    admin.auth.admin.createUser.mockResolvedValueOnce({ data: null, error: { code: 'email_exists' } });
    expect((await post(createInput)).status).toBe(409);
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
  });

  it('update/reset/set_active só para contas desta loja (staff_assert_member)', async () => {
    rpcData.staff_assert_member = false;
    expect((await post({ action: 'reset_password', tenantId: TENANT, userId: STAFF, password: 'novaSenha1' })).status).toBe(403);
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
  });

  it('reset_password respeita a hierarquia (gerente não troca senha de gerente)', async () => {
    rpcData.staff_can_manage = false;
    expect((await post({ action: 'reset_password', tenantId: TENANT, userId: STAFF, password: 'novaSenha1' })).status).toBe(403);
    rpcData.staff_can_manage = true;
    expect((await post({ action: 'reset_password', tenantId: TENANT, userId: STAFF, password: 'novaSenha1' })).status).toBe(200);
    expect(admin.rpc).toHaveBeenCalledWith('staff_can_manage', { p_tenant: TENANT, p_user: STAFF, p_actor: OWNER });
    expect(admin.auth.admin.updateUserById).toHaveBeenCalledWith(STAFF, { password: 'novaSenha1' });
  });

  it('update e suspensão passam pelo banco; suspender nunca apaga', async () => {
    expect((await post({ action: 'update', tenantId: TENANT, userId: STAFF, name: 'Ana Souza', role: 'MANAGER', phone: '' })).status).toBe(200);
    expect(admin.rpc).toHaveBeenCalledWith('staff_update', expect.objectContaining({ p_actor: OWNER, p_role: 'MANAGER', p_phone: null }));
    expect((await post({ action: 'set_active', tenantId: TENANT, userId: STAFF, active: false })).status).toBe(200);
    expect(admin.rpc).toHaveBeenCalledWith('staff_set_active', { p_tenant: TENANT, p_user: STAFF, p_actor: OWNER, p_active: false });
    expect(admin.auth.admin.deleteUser).not.toHaveBeenCalled();
  });

  it('erros do banco não vazam SQL', async () => {
    admin.rpc.mockImplementation((fn: string) => Promise.resolve(fn === 'staff_update'
      ? { data: null, error: { code: '42501', message: 'FORBIDDEN: select * from secret' } }
      : { data: true, error: null }));
    const res = await post({ action: 'update', tenantId: TENANT, userId: STAFF, name: 'Ana', role: 'CASHIER' });
    expect(res.status).toBe(403);
    expect(JSON.stringify(await res.json())).not.toContain('select');
  });
});

describe('staff-login', () => {
  const lenv = { ...env, ipSalt: 'sal' };
  let svc: any, anonClient: any, login: ReturnType<typeof createStaffLoginHandler>;
  const send = (body: Record<string, unknown>) => login(new Request('https://edge.test/staff-login', {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'x-forwarded-for': '1.2.3.4, 10.0.0.1' }, body: JSON.stringify(body),
  }));
  beforeEach(() => {
    svc = { rpc: vi.fn().mockImplementation((fn: string) => Promise.resolve(fn === 'staff_login_check'
      ? { data: { allowed: true, tenant_id: TENANT, user_id: STAFF, email: 'ana.loja-a@staff.deliverychannel.local' }, error: null }
      : { data: null, error: null })) };
    anonClient = { auth: { signInWithPassword: vi.fn().mockResolvedValue({ data: { session: { access_token: 'a', refresh_token: 'r' } }, error: null }) } };
    login = createStaffLoginHandler((_u: string, key: string) => key === env.service ? svc : anonClient, lenv);
  });

  it('entra com loja + usuário + senha e marca o último acesso', async () => {
    const res = await send({ slug: 'Loja-A', username: ' Ana ', password: 'senha1234' });
    expect(await res.json()).toEqual({ ok: true, session: { access_token: 'a', refresh_token: 'r' } });
    const args = svc.rpc.mock.calls[0][1];
    expect(args).toMatchObject({ p_slug: 'loja-a', p_username: 'ana' });
    expect(args.p_ip_hash).toMatch(/^[0-9a-f]{64}$/);
    expect(args.p_ip_hash).not.toContain('1.2.3.4');
    expect(svc.rpc).toHaveBeenCalledWith('staff_mark_login', { p_tenant: TENANT, p_user: STAFF });
  });

  it('falha genérica para usuário inexistente e senha errada (não revela qual)', async () => {
    svc.rpc.mockResolvedValueOnce({ data: { allowed: false }, error: null });
    const a = await send({ slug: 'loja-a', username: 'zz', password: 'senha1234' });
    anonClient.auth.signInWithPassword.mockResolvedValueOnce({ data: null, error: { message: 'Invalid login' } });
    const b = await send({ slug: 'loja-a', username: 'ana', password: 'errada99' });
    expect(a.status).toBe(401); expect(b.status).toBe(401);
    expect(await a.json()).toEqual(await b.json());
  });

  it('rate limit vira 429 sem tentar a senha', async () => {
    svc.rpc.mockResolvedValueOnce({ data: { allowed: false, reason: 'RATE_LIMITED' }, error: null });
    expect((await send({ slug: 'loja-a', username: 'ana', password: 'senha1234' })).status).toBe(429);
    expect(anonClient.auth.signInWithPassword).not.toHaveBeenCalled();
  });

  it('entrada inválida é 401 sem tocar no banco', async () => {
    expect((await send({ slug: '../x', username: 'ana', password: 'senha1234' })).status).toBe(401);
    expect((await send({ slug: 'loja-a', username: 'ana', password: '1' })).status).toBe(401);
    expect(svc.rpc).not.toHaveBeenCalled();
  });
});
