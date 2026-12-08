// Base comum dos testes PGlite do PDV v2 (E4/E5).
// Fiel ao Supabase onde há autenticação:
//  - auth.uid()/auth.role() com a definição real (lê request.jwt.claim.sub / request.jwt.claims do PostgREST);
//  - papéis anon/authenticated/service_role com SET ROLE, como o PostgREST faz;
//  - funcionários (caixas) criados pelo caminho REAL da E1/E1b: tíquete de provisão → INSERT no auth.users só com
//    provider=email + user_metadata → UPDATE do app_metadata (ordem do GoTrue) → staff_provision (service_role).
// Funções reais extraídas das migrações: _store_role_defaults/_store_tool_enabled/_store_user_permission/
// has_store_permission (Entrega 1), _rate_limit_hit, termos (garçom v3 + patch da Entrega 1), E1 e E1b inteiras.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';

const here = path.dirname(fileURLToPath(import.meta.url));
export const root = path.resolve(here, '../../..');
export const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
export const strip = (sql) => sql.replace(/NOTIFY pgrst[^;]*;/g, '');

export function extractFn(file, startMarker, endMarker = '$$;') {
  const src = read(file);
  const i = src.indexOf(startMarker);
  if (i < 0) throw new Error(`marker ${startMarker} em ${file}`);
  const body = src.indexOf('$$', i);
  const end = src.indexOf(endMarker, body + 2);
  return src.slice(i, end + endMarker.length);
}

export const IDS = {
  T: '10000000-0000-0000-0000-000000000001', O: '10000000-0000-0000-0000-000000000002', OFF: '10000000-0000-0000-0000-000000000003',
  OWNER: '90000000-0000-0000-0000-000000000001', MANAGER: '90000000-0000-0000-0000-000000000002',
  OTHER_OWNER: '90000000-0000-0000-0000-000000000004', OFF_OWNER: '90000000-0000-0000-0000-000000000008',
  // funcionários criados pelo caminho real (tíquete + GoTrue + staff_provision)
  CASHIER: 'a0000000-0000-0000-0000-000000000001', CASHIER2: 'a0000000-0000-0000-0000-000000000002',
  KITCHEN: 'a0000000-0000-0000-0000-000000000003', SUSPENDED: 'a0000000-0000-0000-0000-000000000004',
  STAFF_MANAGER: 'a0000000-0000-0000-0000-000000000005', OTHER_CASHIER: 'a0000000-0000-0000-0000-000000000006',
};

export async function createDb() {
  const db = new PGlite({ extensions: { pgcrypto } });
  const E1 = 'supabase/migrations/20261103000100_entrega1.sql';
  const G3 = 'supabase/migrations/20261027005000_garcom_v3_bill_flow_and_kds_tracking.sql';
  const RL = fs.readdirSync(path.join(root, 'supabase/migrations')).sort()
    .filter(f => read('supabase/migrations/' + f).includes('FUNCTION public._rate_limit_hit(')).pop();
  const { T, O, OFF, OWNER, MANAGER, OTHER_OWNER, OFF_OWNER } = IDS;
  await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA extensions; CREATE EXTENSION pgcrypto SCHEMA extensions;
CREATE SCHEMA auth;
-- Definições reais do Supabase (GoTrue/PostgREST).
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT COALESCE(NULLIF(current_setting('request.jwt.claim.sub', true), ''), (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid $$;
CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$
  SELECT COALESCE(NULLIF(current_setting('request.jwt.claim.role', true), ''), (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'))::text $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY, email text, raw_app_meta_data jsonb NOT NULL DEFAULT '{}', raw_user_meta_data jsonb NOT NULL DEFAULT '{}');
GRANT USAGE ON SCHEMA auth, extensions, public TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid(), auth.role() TO anon, authenticated, service_role;
CREATE TABLE public.tenants(id uuid PRIMARY KEY, slug text UNIQUE NOT NULL, name text, status text NOT NULL DEFAULT 'ACTIVE');
CREATE TABLE public.users(id uuid PRIMARY KEY, name text, email text, phone text);
CREATE TABLE public.tenant_users(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES public.users(id), tenant_id uuid REFERENCES public.tenants(id),
  role_id text NOT NULL, status text NOT NULL DEFAULT 'ACTIVE', updated_at timestamptz DEFAULT now(), UNIQUE(user_id, tenant_id));
CREATE TABLE public.store_tools(tenant_id uuid, tool text, enabled boolean NOT NULL DEFAULT false, PRIMARY KEY(tenant_id, tool));
CREATE TABLE public.store_role_permissions(tenant_id uuid, role text, permission text, enabled boolean NOT NULL, PRIMARY KEY(tenant_id, role, permission));
CREATE TABLE public.waiter_profiles (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  username text NOT NULL, phone text NOT NULL, contact_email text, photo_url text,
  active boolean NOT NULL DEFAULT true, created_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, username));
CREATE TABLE public.security_rate_limits(scope text, subject_key text, tenant_id uuid, window_start timestamptz, hits int, PRIMARY KEY(scope, subject_key, window_start));
CREATE FUNCTION public._sha256_hex(p_value text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public, pg_temp AS $$
  SELECT CASE WHEN p_value IS NULL THEN NULL ELSE encode(extensions.digest(p_value, 'sha256'), 'hex') END; $$;
CREATE FUNCTION public._legal_version() RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT '2026-10' $$;
CREATE TABLE public.legal_acceptances(user_id uuid, audience text, version text, PRIMARY KEY(user_id, version));
-- Colunas reais (staging) usadas pela E4/E5.
CREATE TABLE public.tenant_modules(tenant_id uuid NOT NULL REFERENCES public.tenants(id), module_key text NOT NULL, enabled boolean NOT NULL DEFAULT false,
  config jsonb NOT NULL DEFAULT '{}'::jsonb, updated_by uuid, updated_at timestamptz DEFAULT now(), PRIMARY KEY (tenant_id, module_key));
CREATE TABLE public.tenant_themes(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tenant_id uuid UNIQUE REFERENCES public.tenants(id), store_name varchar, logo_url text);
CREATE TABLE public.orders(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL REFERENCES public.tenants(id),
  order_number int NOT NULL DEFAULT 1, status varchar NOT NULL DEFAULT 'PENDING', total_amount numeric NOT NULL DEFAULT 0,
  waiter_id uuid, totem_device_id uuid, created_at timestamptz NOT NULL DEFAULT now());
`);
  for (const fn of [
    extractFn(E1, 'CREATE FUNCTION public._store_role_defaults('),
    extractFn(E1, 'CREATE FUNCTION public._store_tool_enabled('),
    extractFn(E1, 'CREATE FUNCTION public._store_user_permission('),
    extractFn(E1, 'CREATE FUNCTION public.has_store_permission('),
    extractFn('supabase/migrations/' + RL, 'CREATE OR REPLACE FUNCTION public._rate_limit_hit('),
    extractFn(G3, 'CREATE OR REPLACE FUNCTION public._legal_signup_check()', 'END; $$;'),
    extractFn(G3, 'CREATE OR REPLACE FUNCTION public._legal_signup_record()', 'END; $$;'),
  ]) await db.exec(fn);
  {
    const src = read(E1);
    const helpers = src.slice(src.indexOf('CREATE FUNCTION pg_temp.entrega1_checked_replace('), src.indexOf('CREATE FUNCTION pg_temp.entrega1_empty_search_path('));
    const g = src.indexOf('-- Guardas também no INSERT do Auth');
    const patch = src.slice(src.indexOf('DO $patch$', g), src.indexOf('END $patch$;', g) + 'END $patch$;'.length);
    await db.exec(`CREATE FUNCTION public._team_signup_invited(p_slug text, p_email text, p_role text) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;`);
    await db.exec(helpers);
    await db.exec(patch);
  }
  await db.exec(`
GRANT EXECUTE ON FUNCTION public.has_store_permission(uuid,text) TO authenticated;
CREATE TRIGGER legal_signup_check BEFORE INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public._legal_signup_check();
CREATE TRIGGER legal_signup_record AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public._legal_signup_record();
INSERT INTO public.tenants(id, slug, name) VALUES ('${T}','adegaze','Adega do Zé'), ('${O}','outra','Outra'), ('${OFF}','semv2','Sem PDV novo');
INSERT INTO public.tenant_themes(tenant_id, store_name, logo_url) VALUES ('${T}','Adega do Zé','https://x/logo.png');
INSERT INTO public.tenant_modules(tenant_id, module_key, enabled, config) VALUES
  ('${T}','pos',true,'{"pdv_v2":true}'), ('${O}','pos',true,'{"pdv_v2":true}'), ('${OFF}','pos',true,'{"pdv_v2":"true"}');
INSERT INTO auth.users(id, email, raw_app_meta_data) VALUES
 ('${OWNER}','dono@x.com','{}'), ('${MANAGER}','ger@x.com','{}'), ('${OTHER_OWNER}','o@x.com','{}'), ('${OFF_OWNER}','off@x.com','{}');
INSERT INTO public.users(id, name, email) VALUES ('${OWNER}','Zé','dono@x.com'), ('${MANAGER}','Gerente Ana','ger@x.com'),
 ('${OTHER_OWNER}','Outro','o@x.com'), ('${OFF_OWNER}','Dono Off','off@x.com');
INSERT INTO public.tenant_users(user_id, tenant_id, role_id) VALUES ('${OWNER}','${T}','OWNER'), ('${MANAGER}','${T}','MANAGER'),
 ('${OTHER_OWNER}','${O}','OWNER'), ('${OFF_OWNER}','${OFF}','OWNER');
`);
  await db.exec(strip(read('supabase/migrations/20261208000100_pdv_e1_staff_profiles.sql')));
  await db.exec(strip(read('supabase/migrations/20261208000150_auth_provision_tickets.sql')));

  let failed = 0; let passed = 0;
  const ok = (name, cond, detail) => { if (cond) { passed++; console.log('PASS', name); } else { failed++; console.log('FAIL', name, detail ?? ''); } };
  const q = (sql, params = []) => db.query(sql, params);
  /** Como o PostgREST: claims do JWT + SET ROLE. `ip` vira o cabeçalho x-forwarded-for. */
  async function as(role, uid, fn, ip = '203.0.113.7') {
    const claims = uid ? JSON.stringify({ sub: uid, role }) : JSON.stringify({ role: role ?? 'anon' });
    const headers = JSON.stringify({ 'x-forwarded-for': `10.0.0.1, ${ip}` });
    await db.exec('RESET ROLE');
    await q(`SELECT set_config('request.jwt.claims', $1, false), set_config('request.headers', $2, false)`, [role ? claims : '', headers]);
    if (role) await db.exec(`SET ROLE ${role}`);
    try { return await fn(); } finally { await db.exec('RESET ROLE'); }
  }
  async function expectErr(name, fn, match) {
    try { await fn(); failed++; console.log('FAIL', name, '(sem erro)'); }
    catch (e) { const m = String(e.message); ok(name, !match || match.test(m), m); }
  }
  /** Funcionário pelo caminho real: tíquete (service_role) → GoTrue INSERT + UPDATE → staff_provision. */
  async function createStaff(tenant, slug, actor, id, username, name, role) {
    const email = `${username}.${slug}@staff.deliverychannel.local`;
    const ticket = (await as('service_role', null, () => q(`SELECT public.auth_provision_ticket_issue($1,'STAFF',$2,$3) id`, [tenant, email, actor]))).rows[0].id;
    await q(`INSERT INTO auth.users(id,email,raw_app_meta_data,raw_user_meta_data) VALUES ($1,$2,'{"provider":"email","providers":["email"]}',$3::jsonb)`,
      [id, email, JSON.stringify({ name, staff: true, provision_ticket: ticket })]);
    await q(`UPDATE auth.users SET raw_app_meta_data = raw_app_meta_data || $2::jsonb WHERE id=$1`, [id, JSON.stringify({ staff_tenant_id: tenant })]);
    await q(`INSERT INTO public.users(id,name,email) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING`, [id, name, email]);
    await as('service_role', null, () => q(`SELECT public.staff_provision($1,$2,$3,$4,$5,NULL,NULL,$6,$7)`, [tenant, id, name, username, role, email, actor]));
  }
  const I = IDS;
  await createStaff(T, 'adegaze', OWNER, I.CASHIER, 'bia', 'Caixa Bia', 'CASHIER');
  await createStaff(T, 'adegaze', OWNER, I.CASHIER2, 'caio', 'Caixa Caio', 'CASHIER');
  await createStaff(T, 'adegaze', OWNER, I.KITCHEN, 'duda', 'Cozinha Duda', 'KITCHEN');
  await createStaff(T, 'adegaze', OWNER, I.SUSPENDED, 'edu', 'Suspenso Edu', 'CASHIER');
  await createStaff(T, 'adegaze', OWNER, I.STAFF_MANAGER, 'gil', 'Gerente Gil', 'MANAGER');
  await createStaff(O, 'outra', OTHER_OWNER, I.OTHER_CASHIER, 'fia', 'Caixa da Outra', 'CASHIER');
  await as('service_role', null, () => q(`SELECT public.staff_set_active($1,$2,$3,false)`, [T, I.SUSPENDED, OWNER]));
  const staffCount = (await q(`SELECT count(*)::int n FROM public.staff_profiles`)).rows[0].n;
  if (staffCount !== 6) throw new Error('bootstrap: funcionários não provisionados pelo caminho real: ' + staffCount);
  const done = () => { console.log(`\n${passed} passed, ${failed} failed`); if (failed) process.exit(1); };
  return { db, ok, q, as, expectErr, done, createStaff };
}
