// Base comum dos testes PGlite do PDV v2 (E4/E5): papéis do Supabase, auth.uid() simulado, tabelas mínimas
// reais da loja e _rate_limit_hit/_sha256_hex REAIS (extraídos das migrações).
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';

const here = path.dirname(fileURLToPath(import.meta.url));
export const root = path.resolve(here, '../../..');
export const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
export const strip = (sql) => sql.replace(/NOTIFY pgrst[^;]*;/g, '');

function extractFn(file, startMarker, endMarker = '$$;') {
  const src = read(file);
  const i = src.indexOf(startMarker);
  if (i < 0) throw new Error(`marker ${startMarker} em ${file}`);
  const body = src.indexOf('$$', i);
  const end = src.indexOf(endMarker, body + 2);
  return src.slice(i, end + endMarker.length);
}

export const IDS = {
  T: '10000000-0000-0000-0000-000000000001', O: '10000000-0000-0000-0000-000000000002',
  OWNER: '90000000-0000-0000-0000-000000000001', MANAGER: '90000000-0000-0000-0000-000000000002',
  CASHIER: '90000000-0000-0000-0000-000000000003', OTHER_OWNER: '90000000-0000-0000-0000-000000000004',
  CASHIER2: '90000000-0000-0000-0000-000000000005', KITCHEN: '90000000-0000-0000-0000-000000000006',
  SUSPENDED: '90000000-0000-0000-0000-000000000007',
};

export async function createDb() {
  const db = new PGlite({ extensions: { pgcrypto } });
  const rl = fs.readdirSync(path.join(root, 'supabase/migrations')).sort()
    .filter(f => read('supabase/migrations/' + f).includes('FUNCTION public._rate_limit_hit(')).pop();
  const { T, O, OWNER, MANAGER, CASHIER, OTHER_OWNER, CASHIER2, KITCHEN, SUSPENDED } = IDS;
  await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA extensions; CREATE EXTENSION pgcrypto SCHEMA extensions;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('test.uid',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth, extensions, public TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
CREATE TABLE public.tenants(id uuid PRIMARY KEY, slug text UNIQUE NOT NULL, name text, logo_url text, status text NOT NULL DEFAULT 'ACTIVE');
CREATE TABLE public.users(id uuid PRIMARY KEY, name text, email text);
CREATE TABLE public.tenant_users(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES public.users(id), tenant_id uuid REFERENCES public.tenants(id) ON DELETE CASCADE,
  role_id text NOT NULL, status text NOT NULL DEFAULT 'ACTIVE', UNIQUE(user_id, tenant_id));
CREATE TABLE public.store_tools(tenant_id uuid, tool text, enabled boolean NOT NULL DEFAULT false, PRIMARY KEY(tenant_id, tool));
CREATE TABLE public.store_role_permissions(tenant_id uuid, role text, permission text, enabled boolean NOT NULL, PRIMARY KEY(tenant_id, role, permission));
-- staff_profiles: colunas reais da E1 que a E4/E5 usam.
CREATE TABLE public.staff_profiles(tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE, user_id uuid NOT NULL REFERENCES public.users(id),
  username text NOT NULL, display_name text NOT NULL, role text NOT NULL, source text NOT NULL DEFAULT 'STAFF', active boolean NOT NULL DEFAULT true,
  PRIMARY KEY (tenant_id, user_id));
CREATE TABLE public.orders(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  order_number int, status text NOT NULL DEFAULT 'PENDING', total numeric(12,2) NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE public.security_rate_limits(scope text, subject_key text, tenant_id uuid, window_start timestamptz, hits int, PRIMARY KEY(scope, subject_key, window_start));
CREATE FUNCTION public._sha256_hex(p_value text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public, pg_temp AS $$
  SELECT CASE WHEN p_value IS NULL THEN NULL ELSE encode(extensions.digest(p_value, 'sha256'), 'hex') END; $$;
INSERT INTO public.tenants(id, slug, name, logo_url) VALUES ('${T}','adegaze','Adega do Zé','https://x/logo.png'), ('${O}','outra','Outra',NULL);
INSERT INTO public.users(id, name) VALUES ('${OWNER}','Zé'),('${MANAGER}','Gerente Ana'),('${CASHIER}','Caixa Bia'),('${OTHER_OWNER}','Outro'),
  ('${CASHIER2}','Caixa Caio'),('${KITCHEN}','Cozinha Duda'),('${SUSPENDED}','Suspenso Edu');
INSERT INTO public.tenant_users(user_id, tenant_id, role_id, status) VALUES ('${OWNER}','${T}','OWNER','ACTIVE'), ('${MANAGER}','${T}','MANAGER','ACTIVE'),
  ('${CASHIER}','${T}','CASHIER','ACTIVE'), ('${OTHER_OWNER}','${O}','OWNER','ACTIVE'), ('${CASHIER2}','${T}','CASHIER','ACTIVE'),
  ('${KITCHEN}','${T}','KITCHEN','ACTIVE'), ('${SUSPENDED}','${T}','CASHIER','SUSPENDED');
INSERT INTO public.staff_profiles(tenant_id, user_id, username, display_name, role, active) VALUES
  ('${T}','${CASHIER}','bia','Caixa Bia','CASHIER',true), ('${T}','${CASHIER2}','caio','Caixa Caio','CASHIER',true),
  ('${T}','${SUSPENDED}','edu','Suspenso Edu','CASHIER',false);
`);
  await db.exec(extractFn('supabase/migrations/' + rl, 'CREATE OR REPLACE FUNCTION public._rate_limit_hit('));
  let failed = 0; let passed = 0;
  const ok = (name, cond, detail) => { if (cond) { passed++; console.log('PASS', name); } else { failed++; console.log('FAIL', name, detail ?? ''); } };
  const q = (sql, params = []) => db.query(sql, params);
  async function as(role, uid, fn) {
    await db.exec(`RESET ROLE; SELECT set_config('test.uid', '${uid ?? ''}', false);`);
    if (role) await db.exec(`SET ROLE ${role}`);
    try { return await fn(); } finally { await db.exec('RESET ROLE'); }
  }
  async function expectErr(name, fn, match) {
    try { await fn(); failed++; console.log('FAIL', name, '(sem erro)'); }
    catch (e) { const m = String(e.message); ok(name, !match || match.test(m), m); }
  }
  const done = () => { console.log(`\n${passed} passed, ${failed} failed`); if (failed) process.exit(1); };
  return { db, ok, q, as, expectErr, done };
}
