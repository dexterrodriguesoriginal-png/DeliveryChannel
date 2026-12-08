// Edge Function `staff-login` — login do funcionário (PDV v2 — E1) por loja + usuário + senha.
// Serve para funcionários (staff) e garçons (mesma tabela staff_profiles). Rate limit 5/min por usuário+IP
// e 20/10 min por usuário (staff_login_check). Falha é sempre genérica. A senha nunca é registrada em log.
// deno-lint-ignore-file no-explicit-any
import { corsHeaders, json } from '../_shared/cors.ts';
import { isValidStaffLoginPassword, normalizeStaffUsername } from '../_shared/staffIdentity.ts';

export interface StaffLoginEnv { url: string; anon: string; service: string; ipSalt: string }

async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(buf)).map(b => b.toString(16).padStart(2, '0')).join('');
}

export function createStaffLoginHandler(createClient: (...args: any[]) => any, env: StaffLoginEnv) {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
    if (req.method !== 'POST') return json({ ok: false, code: 'METHOD_NOT_ALLOWED' }, 405);
    if (!env.url || !env.anon || !env.service) return json({ ok: false, code: 'NOT_CONFIGURED', message: 'Login indisponível. Tente novamente em instantes.' }, 503);
    let body: any;
    try { body = await req.json(); } catch { return json({ ok: false, code: 'INVALID_INPUT', message: 'Requisição inválida.' }, 400); }

    const slug = String(body?.slug ?? '').trim().toLowerCase();
    const username = normalizeStaffUsername(body?.username);
    const password = body?.password;
    const GENERIC = { ok: false, code: 'INVALID_CREDENTIALS', message: 'Usuário ou senha incorretos.' };
    if (!/^[a-z0-9][a-z0-9-]{0,63}$/.test(slug) || !username || !isValidStaffLoginPassword(password)) return json(GENERIC, 401);

    const admin = createClient(env.url, env.service, { auth: { persistSession: false, autoRefreshToken: false } });
    const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim();
    const ipHash = ip ? await sha256(`${env.ipSalt}|${ip}`) : null;

    const { data: check, error: checkError } = await admin.rpc('staff_login_check', { p_slug: slug, p_username: username, p_ip_hash: ipHash });
    if (checkError) return json({ ok: false, code: 'UNAVAILABLE', message: 'Login indisponível. Tente novamente em instantes.' }, 503);
    if (check?.reason === 'RATE_LIMITED') return json({ ok: false, code: 'RATE_LIMITED', message: 'Muitas tentativas. Aguarde um minuto e tente de novo.' }, 429);
    if (check?.allowed !== true || typeof check?.email !== 'string') return json(GENERIC, 401);

    const client = createClient(env.url, env.anon, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await client.auth.signInWithPassword({ email: check.email, password: String(password) });
    if (error || !data?.session) return json(GENERIC, 401);
    try { await admin.rpc('staff_mark_login', { p_tenant: check.tenant_id, p_user: check.user_id }); } catch { /* último acesso é informativo */ }
    return json({ ok: true, session: { access_token: data.session.access_token, refresh_token: data.session.refresh_token } });
  };
}
