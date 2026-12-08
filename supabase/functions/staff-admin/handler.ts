// Edge Function `staff-admin` — cadastro de funcionários (PDV v2 — E1) com login simples (usuário + senha).
// A SERVICE ROLE vive só aqui (servidor). A senha nunca é gravada em tabela própria nem registrada em log.
// Ações: create | update | reset_password | set_active (suspender/reativar).
// NUNCA apaga contas: se a provisão falhar depois de criar a conta, ela fica BLOQUEADA (ban) e é
// reaproveitada numa próxima tentativa com o mesmo usuário (staff_reusable_identity).
// Quem chama precisa ser OWNER/MANAGER da loja com a permissão manage_team (validado com o JWT do chamador).
// deno-lint-ignore-file no-explicit-any
import { corsHeaders, json } from '../_shared/cors.ts';
import {
  cleanStaffPhone, isAssignableStaffRole, isValidStaffPassword, isValidStaffUsername, normalizeStaffUsername, staffSyntheticEmail,
} from '../_shared/staffIdentity.ts';

type Stage = 'username_state' | 'auth_create' | 'provision' | 'quarantine';
const ACTIONS = ['create', 'update', 'reset_password', 'set_active'] as const;
const QUARANTINE_BAN = '876000h';

function logError(action: string, stage: Stage, error: any) {
  const codeValue = String(error?.code ?? '');
  const code = /^(?:P\d{4}|\d{5}|PGRST\d{3}|email_exists|user_already_exists|email_already_exists|email_address_invalid|weak_password|validation_failed|over_request_rate_limit)$/.test(codeValue) ? codeValue : 'UNKNOWN';
  const status = Number(error?.status ?? error?.statusCode);
  console.error('[staff-admin]', action, stage, code, Number.isInteger(status) && status >= 100 && status <= 599 ? status : undefined);
}

function isDuplicateIdentity(error: any): boolean {
  return /^(?:email_exists|user_already_exists|email_already_exists)$/.test(String(error?.code ?? ''))
    || /already.*(?:registered|exists)|duplicate/i.test(String(error?.message ?? ''));
}

function fail(status: number, code: string, message: string, extra: Record<string, unknown> = {}): Response {
  return json({ ok: false, code, message, ...extra }, status);
}

export interface StaffAdminEnv { url: string; anon: string; service: string }

export function createStaffAdminHandler(createClient: (...args: any[]) => any, env: StaffAdminEnv) {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
    if (req.method !== 'POST') return fail(405, 'METHOD_NOT_ALLOWED', 'Método não permitido.');
    const { url, anon, service } = env;
    if (!url || !anon || !service) return fail(503, 'NOT_CONFIGURED', 'O cadastro de funcionários está indisponível. Verifique a configuração do servidor.');
    const authHeader = req.headers.get('Authorization') ?? '';
    if (!authHeader.startsWith('Bearer ')) return fail(401, 'UNAUTHENTICATED', 'Entre na sua conta para continuar.');

    let body: any;
    try { body = await req.json(); } catch { return fail(400, 'INVALID_INPUT', 'Requisição inválida.'); }
    const action = String(body?.action ?? '');
    const tenantId = String(body?.tenantId ?? '');
    const validId = (v: string) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
    if (!validId(tenantId)) return fail(400, 'INVALID_INPUT', 'Loja inválida.');
    if (!(ACTIONS as readonly string[]).includes(action)) return fail(400, 'INVALID_INPUT', 'Ação desconhecida.');

    let stage: Stage = 'username_state';
    try {
      const caller = createClient(url, anon, { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false } });
      const { data: who } = await caller.auth.getUser();
      if (!who?.user) return fail(401, 'UNAUTHENTICATED', 'Sessão expirada. Entre novamente.');
      const { data: allowed, error: permissionError } = await caller.rpc('is_tenant_owner_or_manager', { p_tenant_id: tenantId });
      if (permissionError) return serverError(permissionError, action, stage);
      if (allowed !== true) return fail(403, 'FORBIDDEN', 'Apenas o dono ou o gerente podem gerenciar funcionários.');
      const { data: canManageTeam, error: teamError } = await caller.rpc('has_store_permission', { p_tenant: tenantId, p_perm: 'manage_team' });
      if (teamError) return serverError(teamError, action, stage);
      if (canManageTeam !== true) return fail(403, 'FORBIDDEN', 'Você não tem permissão para gerenciar a equipe desta loja.');

      const actorId = String(who.user.id);
      const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
      // A loja é lida com a sessão do dono/gerente (já autorizado acima): não depende de grants
      // de tabela do service_role, que variam entre ambientes. Fallback para o cliente admin.
      let { data: tenant } = await caller.from('tenants').select('slug').eq('id', tenantId).maybeSingle();
      if (!tenant?.slug) ({ data: tenant } = await admin.from('tenants').select('slug').eq('id', tenantId).maybeSingle());
      if (!tenant?.slug) return fail(404, 'NOT_FOUND', 'Loja não encontrada.');
      const userId = String(body?.userId ?? '');

      if (action === 'create') {
        const username = normalizeStaffUsername(body?.username);
        const name = String(body?.name ?? '').trim();
        const role = String(body?.role ?? '');
        const phone = cleanStaffPhone(body?.phone);
        const shiftLabel = String(body?.shiftLabel ?? '').trim().slice(0, 40) || null;
        if (name.length < 2 || name.length > 120) return fail(400, 'INVALID_INPUT', 'Informe o nome do funcionário (2 a 120 caracteres).');
        if (!isAssignableStaffRole(role)) return fail(400, 'INVALID_INPUT', 'Escolha a função: caixa, gerente, estoque ou cozinha.');
        if (phone === false) return fail(400, 'INVALID_INPUT', 'Telefone inválido. Use DDD + número, ou deixe em branco.');
        if (!isValidStaffUsername(username)) return fail(400, 'INVALID_INPUT', 'Usuário: 3 a 32 caracteres (letras, números, ponto, hífen ou _).');
        if (!isValidStaffPassword(body?.password)) return fail(400, 'INVALID_INPUT', 'A senha precisa ter de 8 a 72 caracteres.');

        const { data: state, error: stateError } = await admin.rpc('staff_username_state', { p_tenant: tenantId, p_username: username });
        if (stateError) return serverError(stateError, action, stage);
        if (state?.state === 'ACTIVE') return fail(409, 'USERNAME_ACTIVE', `O usuário "${username}" já faz parte da equipe. Escolha outro usuário.`);
        if (state?.state === 'INACTIVE') return fail(409, 'USERNAME_INACTIVE', `O usuário "${username}" já existe, mas está suspenso. Reative-o na lista.`, { userId: state.user_id });
        if (state?.state === 'TAKEN') return fail(409, 'USERNAME_TAKEN', `O usuário "${username}" já é usado por um garçom desta loja. Escolha outro.`);

        const email = staffSyntheticEmail(username, tenant.slug);
        stage = 'auth_create';
        // Tíquete de uso único (2 min) preso a loja + tipo + e-mail: o Auth insere o usuário antes de gravar o
        // app_metadata, então o gatilho de termos reconhece a conta criada pelo dono por este tíquete.
        const { data: ticket, error: ticketError } = await admin.rpc('auth_provision_ticket_issue', {
          p_tenant: tenantId, p_kind: 'STAFF', p_email: email, p_actor: actorId,
        });
        if (ticketError) return serverError(ticketError, action, stage);
        if (typeof ticket !== 'string' || !validId(ticket)) return serverError(new Error('PROVISION_TICKET_MISSING'), action, stage);
        const created = await admin.auth.admin.createUser({
          email, password: String(body.password), email_confirm: true,
          user_metadata: { name, staff: true, provision_ticket: ticket }, app_metadata: { staff_tenant_id: tenantId },
        });
        let newId = created.data?.user?.id as string | undefined;
        let newlyCreated = !created.error && !!newId;
        if (created.error || !newId) {
          if (!isDuplicateIdentity(created.error)) return serverError(created.error, action, stage);
          stage = 'username_state';
          const { data: reusableId, error: reuseError } = await admin.rpc('staff_reusable_identity', { p_tenant: tenantId, p_username: username });
          if (reuseError) return serverError(reuseError, action, stage);
          if (typeof reusableId !== 'string' || !validId(reusableId)) return fail(409, 'USERNAME_TAKEN', 'O usuário já existe. Tente outro nome de usuário.');
          newId = reusableId;
          newlyCreated = false;
        }
        try {
          if (!newlyCreated) {
            stage = 'auth_create';
            const { error: resetError } = await admin.auth.admin.updateUserById(newId, {
              password: String(body.password), ban_duration: 'none', app_metadata: { staff_tenant_id: tenantId },
            });
            if (resetError) throw resetError;
          }
          stage = 'provision';
          const { error } = await admin.rpc('staff_provision', {
            p_tenant: tenantId, p_user: newId, p_name: name, p_username: username, p_role: role,
            p_phone: phone, p_shift_label: shiftLabel, p_synthetic_email: email, p_created_by: actorId,
          });
          if (error) throw error;
        } catch (e) {
          // Nunca apagar: a conta nova fica bloqueada até uma nova tentativa com o mesmo usuário.
          if (newlyCreated) {
            try {
              const q = await admin.auth.admin.updateUserById(newId, { ban_duration: QUARANTINE_BAN });
              if (q?.error) logError(action, 'quarantine', q.error);
            } catch (qe) { logError(action, 'quarantine', qe); }
          }
          return serverError(e, action, stage);
        }
        return json({ ok: true, userId: newId, username });
      }

      // Demais ações: só contas criadas por este fluxo, desta loja.
      if (!validId(userId)) return fail(400, 'INVALID_INPUT', 'Funcionário inválido.');
      const { data: member, error: assertError } = await admin.rpc('staff_assert_member', { p_tenant: tenantId, p_user: userId });
      if (assertError) return serverError(assertError, action, stage);
      if (member !== true) return fail(403, 'IDENTITY_NOT_MANAGED', 'Esta conta não pode ser alterada pelo cadastro de funcionários desta loja.');

      if (action === 'update') {
        const name = String(body?.name ?? '').trim();
        const role = String(body?.role ?? '');
        const phone = cleanStaffPhone(body?.phone);
        if (name.length < 2 || name.length > 120) return fail(400, 'INVALID_INPUT', 'Informe o nome do funcionário (2 a 120 caracteres).');
        if (!isAssignableStaffRole(role)) return fail(400, 'INVALID_INPUT', 'Função inválida.');
        if (phone === false) return fail(400, 'INVALID_INPUT', 'Telefone inválido. Use DDD + número, ou deixe em branco.');
        stage = 'provision';
        const { error } = await admin.rpc('staff_update', {
          p_tenant: tenantId, p_user: userId, p_actor: actorId, p_name: name, p_role: role, p_phone: phone,
          p_shift_label: String(body?.shiftLabel ?? '').trim().slice(0, 40) || null,
        });
        if (error) return serverError(error, action, stage);
        return json({ ok: true });
      }
      if (action === 'reset_password') {
        if (!isValidStaffPassword(body?.password)) return fail(400, 'INVALID_INPUT', 'A senha precisa ter de 8 a 72 caracteres.');
        // Mesma regra de hierarquia do banco: gerente não mexe na senha de outro gerente.
        const { data: canRole, error: roleError } = await admin.rpc('staff_can_manage', { p_tenant: tenantId, p_user: userId, p_actor: actorId });
        if (roleError) return serverError(roleError, action, stage);
        if (canRole !== true) return fail(403, 'FORBIDDEN', 'Você não pode redefinir a senha deste funcionário.');
        stage = 'auth_create';
        const { error } = await admin.auth.admin.updateUserById(userId, { password: String(body.password) });
        if (error) return serverError(error, action, stage);
        return json({ ok: true });
      }
      // set_active
      const active = body?.active === true;
      stage = 'provision';
      const { error: activeError } = await admin.rpc('staff_set_active', { p_tenant: tenantId, p_user: userId, p_actor: actorId, p_active: active });
      if (activeError) return serverError(activeError, action, stage);
      if (active) {
        // Remove um eventual bloqueio de quarentena; suspensão em si é controlada pelo banco (não é ban global).
        const { error: unbanError } = await admin.auth.admin.updateUserById(userId, { ban_duration: 'none' });
        if (unbanError) logError(action, 'auth_create', unbanError);
      }
      return json({ ok: true });
    } catch (e) {
      return serverError(e, action, stage);
    }
  };
}

/** Expõe causas acionáveis, nunca SQL, tokens, stack traces ou dados de outra loja. */
function serverError(error: any, action: string, stage: Stage): Response {
  logError(action, stage, error);
  const code = String(error?.code || '');
  const message = String(error?.message || '');
  if (['PGRST202', '42883'].includes(code)) return fail(503, 'STAFF_SETUP_REQUIRED', 'O cadastro de funcionários precisa de uma atualização no servidor. Solicite ao suporte.', { stage });
  if (code === 'P0412' || code === '23505' || isDuplicateIdentity(error)) return fail(409, 'USERNAME_TAKEN', 'O usuário já existe nesta loja. Escolha outro nome de usuário.', { stage });
  if (code === '54000' || /RATE_LIMITED/.test(message)) return fail(429, 'RATE_LIMITED', 'Muitos cadastros em andamento. Tente novamente em instantes.', { stage });
  if (code === '42501' || /FORBIDDEN/.test(message)) return fail(403, 'FORBIDDEN', 'Você não tem permissão para esta alteração.', { stage });
  if (code === 'P0002' || /STAFF_NOT_FOUND/.test(message)) return fail(404, 'NOT_FOUND', 'Funcionário não encontrado nesta loja.', { stage });
  if (stage === 'auth_create' && (/weak_password/.test(code) || /password.*(?:weak|short|least|length)/i.test(message))) return fail(400, 'INVALID_INPUT', 'A senha não atende aos requisitos de segurança. Escolha uma senha mais forte.', { stage });
  if (code === '22023' || code === '23514' || code === '22001') return fail(400, 'INVALID_INPUT', 'Confira nome, usuário e telefone.', { stage });
  return fail(500, 'INTERNAL', 'Não foi possível concluir a ação. Tente novamente em instantes.', { stage });
}
