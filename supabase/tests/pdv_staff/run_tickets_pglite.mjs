// PDV v2 — E1b (20261208000150_auth_provision_tickets): tíquete de provisão, na ORDEM REAL do GoTrue
// (INSERT só com provider=email + user_metadata; depois UPDATE do app_metadata). Base: E1 aplicada por cima
// das funções reais de termos com o patch da Entrega 1.
// Usa as definições REAIS de _store_role_defaults/_store_user_permission/_store_tool_enabled/has_store_permission
// (20261103000100), _rate_limit_hit e as funções de termos de 20261027005000, extraídas dos arquivos.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../../..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const strip = (sql) => sql.replace(/NOTIFY pgrst[^;]*;/g, '');
const UP = strip(read('supabase/migrations/20261208000100_pdv_e1_staff_profiles.sql'));
const DOWN = strip(read('supabase/rollback/20261208000100_pdv_e1_staff_profiles_down.sql'));

function extractFn(file, startMarker, endMarker = '$$;') {
  const src = read(file);
  const i = src.indexOf(startMarker);
  assert.ok(i >= 0, `marker ${startMarker} em ${file}`);
  const body = src.indexOf('$$', i);
  const end = src.indexOf(endMarker, body + 2);
  return src.slice(i, end + endMarker.length);
}
const E1 = 'supabase/migrations/20261103000100_entrega1.sql';
const G3 = 'supabase/migrations/20261027005000_garcom_v3_bill_flow_and_kds_tracking.sql';
const RL = fs.readdirSync(path.join(root, 'supabase/migrations')).sort()
  .filter(f => read('supabase/migrations/' + f).includes('FUNCTION public._rate_limit_hit(')).pop();
const realFns = [
  extractFn(E1, 'CREATE FUNCTION public._store_role_defaults('),
  extractFn(E1, 'CREATE FUNCTION public._store_tool_enabled('),
  extractFn(E1, 'CREATE FUNCTION public._store_user_permission('),
  extractFn(E1, 'CREATE FUNCTION public.has_store_permission('),
  extractFn('supabase/migrations/' + RL, 'CREATE OR REPLACE FUNCTION public._rate_limit_hit('),
  extractFn(G3, 'CREATE OR REPLACE FUNCTION public._legal_signup_check()', 'END; $$;'),
  extractFn(G3, 'CREATE OR REPLACE FUNCTION public._legal_signup_record()', 'END; $$;'),
];

const T = '10000000-0000-0000-0000-000000000001';
const O = '10000000-0000-0000-0000-000000000002';
const OWNER = '90000000-0000-0000-0000-000000000001';
const MANAGER = '90000000-0000-0000-0000-000000000002';
const CASHIER_OLD = '90000000-0000-0000-0000-000000000003';
const OTHER_OWNER = '90000000-0000-0000-0000-000000000004';
const WAITER1 = '90000000-0000-0000-0000-000000000005';
const WAITER2 = '90000000-0000-0000-0000-000000000006';
const S1 = 'a0000000-0000-0000-0000-000000000001'; // caixa novo (staff)
const S2 = 'a0000000-0000-0000-0000-000000000002'; // gerente novo
const S3 = 'a0000000-0000-0000-0000-000000000003'; // e-mail que não confere
const S4 = 'a0000000-0000-0000-0000-000000000004'; // conta com vínculo em outra loja
const S5 = 'a0000000-0000-0000-0000-000000000005'; // cozinha

const db = new PGlite({ extensions: { pgcrypto } });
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

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA extensions; CREATE EXTENSION pgcrypto SCHEMA extensions;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('test.uid',true),'')::uuid $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY, email text, raw_app_meta_data jsonb NOT NULL DEFAULT '{}', raw_user_meta_data jsonb NOT NULL DEFAULT '{}');
GRANT USAGE ON SCHEMA auth, extensions, public TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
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
`);
for (const fn of realFns) await db.exec(fn);
// Igual à produção/staging: a Entrega 1 (20261103000100) aplica um patch dinâmico (guarda de convite) sobre as
// funções de termos de 20261027005000. A migração E1 precisa preservar esse patch e o rollback devolver byte a byte.
{
  const src = read(E1);
  const helpers = src.slice(src.indexOf('CREATE FUNCTION pg_temp.entrega1_checked_replace('), src.indexOf('CREATE FUNCTION pg_temp.entrega1_empty_search_path('));
  const g = src.indexOf('-- Guardas também no INSERT do Auth');
  const patch = src.slice(src.indexOf('DO $patch$', g), src.indexOf('END $patch$;', g) + 'END $patch$;'.length);
  await db.exec(`CREATE FUNCTION public._team_signup_invited(p_slug text, p_email text, p_role text) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;`);
  await db.exec(helpers);
  await db.exec(patch);
}
const legalHash = async () => (await q(`SELECT md5(string_agg(pg_get_functiondef(p.oid),'|' ORDER BY p.oid::regprocedure::text)) h FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('_legal_signup_check','_legal_signup_record')`)).rows[0].h;
const LEGAL_BEFORE = await legalHash();
ok('baseline de termos tem a guarda de convite da Entrega 1', (await q(`SELECT pg_get_functiondef('public._legal_signup_check()'::regprocedure) d`)).rows[0].d.includes('INVITE_REQUIRED'));
await db.exec(`
GRANT EXECUTE ON FUNCTION public.has_store_permission(uuid,text) TO authenticated;
CREATE TRIGGER legal_signup_check BEFORE INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public._legal_signup_check();
CREATE TRIGGER legal_signup_record AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public._legal_signup_record();
INSERT INTO public.tenants(id, slug, name) VALUES ('${T}','adegaze','Adega do Zé'), ('${O}','outra','Outra');
INSERT INTO auth.users(id, email, raw_app_meta_data) VALUES
 ('${OWNER}','dono@x.com','{}'), ('${MANAGER}','ger@x.com','{}'), ('${CASHIER_OLD}','caixa@x.com','{}'), ('${OTHER_OWNER}','o@x.com','{}'),
 ('${WAITER1}','joao.adegaze@garcom.deliverychannel.local','{"waiter_tenant_id":"${T}","provider":"email"}');
INSERT INTO public.users(id, name, email) VALUES ('${OWNER}','Zé','dono@x.com'), ('${MANAGER}','Gerente Ana','ger@x.com'),
 ('${CASHIER_OLD}','Caixa Antigo','caixa@x.com'), ('${OTHER_OWNER}','Outro','o@x.com'), ('${WAITER1}','João Garçom','j');
INSERT INTO public.tenant_users(user_id, tenant_id, role_id) VALUES ('${OWNER}','${T}','OWNER'), ('${MANAGER}','${T}','MANAGER'),
 ('${CASHIER_OLD}','${T}','CASHIER'), ('${OTHER_OWNER}','${O}','OWNER'), ('${WAITER1}','${T}','WAITER');
INSERT INTO public.store_tools(tenant_id, tool, enabled) VALUES ('${T}','waiter',true);
INSERT INTO public.waiter_profiles(user_id, tenant_id, username, phone) VALUES ('${WAITER1}','${T}','joao','11999990000');
`);
const UP_B = strip(read('supabase/migrations/20261208000150_auth_provision_tickets.sql'));
const DOWN_B = strip(read('supabase/rollback/20261208000150_auth_provision_tickets_down.sql'));
await db.exec(UP);
const LEGAL_E1 = await legalHash();
await db.exec(UP_B);
ok('E1b aplica por cima da E1', true);
{
  const d = (await q(`SELECT pg_get_functiondef('public._legal_signup_check()'::regprocedure) c, pg_get_functiondef('public._legal_signup_record()'::regprocedure) r`)).rows[0];
  ok('patch preserva convite, staff e garçom e adiciona o tíquete', d.c.includes('INVITE_REQUIRED') && d.c.includes('staff_tenant_id') && d.c.includes('waiter_tenant_id') && d.c.includes('_auth_provision_ticket_consume') && d.r.includes('auth_provision_tickets'));
}

// GoTrue real: INSERT com app_metadata só {provider, providers}; app_metadata personalizado vem num UPDATE.
async function gotrueCreate(id, email, userMeta, appMeta) {
  await q(`INSERT INTO auth.users(id,email,raw_app_meta_data,raw_user_meta_data) VALUES ($1,$2,'{"provider":"email","providers":["email"]}',$3::jsonb)`, [id, email, JSON.stringify(userMeta)]);
  await q(`UPDATE auth.users SET raw_app_meta_data = raw_app_meta_data || $2::jsonb WHERE id=$1`, [id, JSON.stringify(appMeta)]);
}
const issue = (kind, email, actor = OWNER, tenant = T) => as('service_role', null, () =>
  q(`SELECT public.auth_provision_ticket_issue($1,$2,$3,$4) id`, [tenant, kind, email, actor])).then(x => x.rows[0].id);
const sEmail = (u, slug = 'adegaze') => `${u}.${slug}@staff.deliverychannel.local`;
const wEmail = (u, slug = 'adegaze') => `${u}.${slug}@garcom.deliverychannel.local`;
const uid = (n) => `b0000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const acceptances = async (id) => (await q(`SELECT count(*)::int n FROM public.legal_acceptances WHERE user_id=$1`, [id])).rows[0].n;

// 1) Sem tíquete, a ordem real do GoTrue reproduz o bug (prova que o teste é fiel).
await expectErr('sem tíquete: staff na ordem do GoTrue exige termos (bug reproduzido)', () => gotrueCreate(uid(1), sEmail('semticket'), { name: 'X', staff: true }, { staff_tenant_id: T }), /Aceite/);
await expectErr('sem tíquete: garçom na ordem do GoTrue exige termos (bug reproduzido)', () => gotrueCreate(uid(2), wEmail('semticket'), { name: 'X', waiter: true }, { waiter_tenant_id: T }), /Aceite/);

// 2) Tíquete válido: funcionário e garçom criados, sem gravar aceite de termos.
let tk = await issue('STAFF', sEmail('caixa1'));
await gotrueCreate(uid(3), sEmail('caixa1'), { name: 'Caixa 1', staff: true, provision_ticket: tk }, { staff_tenant_id: T });
ok('funcionário com tíquete é criado na ordem real do GoTrue', true);
ok('funcionário por tíquete não grava aceite de termos', (await acceptances(uid(3))) === 0);
let r = await q(`SELECT used_by, used_at IS NOT NULL u FROM public.auth_provision_tickets WHERE id=$1`, [tk]);
ok('tíquete fica marcado como usado por esta conta', r.rows[0].used_by === uid(3) && r.rows[0].u === true);
const tkW = await issue('WAITER', wEmail('garcom1'), MANAGER);
await gotrueCreate(uid(4), wEmail('garcom1'), { name: 'Garçom 1', waiter: true, provision_ticket: tkW }, { waiter_tenant_id: T });
ok('garçom com tíquete (emitido pelo gerente) é criado', (await acceptances(uid(4))) === 0);

// 3) Tíquete usado não serve de novo.
await expectErr('tíquete já usado é recusado', () => gotrueCreate(uid(5), sEmail('caixa1'), { provision_ticket: tk }, {}), /Aceite|duplicate|unique/);
{
  // mesmo e-mail não existe (PK diferente, e-mail igual permitido na tabela de teste): força a prova pela regra de termos
  const tk2 = await issue('STAFF', sEmail('reuso'));
  await gotrueCreate(uid(6), sEmail('reuso'), { provision_ticket: tk2 }, { staff_tenant_id: T });
  await expectErr('reusar o mesmo tíquete numa segunda conta é recusado', () => gotrueCreate(uid(7), sEmail('reuso'), { provision_ticket: tk2 }, {}), /Aceite/);
}
// 4) Tíquete expirado.
{
  const tk3 = await issue('STAFF', sEmail('expirado'));
  await q(`UPDATE public.auth_provision_tickets SET expires_at = now() - interval '1 second' WHERE id=$1`, [tk3]);
  await expectErr('tíquete expirado é recusado', () => gotrueCreate(uid(8), sEmail('expirado'), { provision_ticket: tk3 }, {}), /Aceite/);
  r = await q(`SELECT used_at FROM public.auth_provision_tickets WHERE id=$1`, [tk3]);
  ok('tíquete expirado continua sem uso', r.rows[0].used_at === null);
}
// 5) Loja errada / e-mail errado.
await expectErr('tíquete para e-mail de outra loja é recusado na emissão', () => issue('STAFF', sEmail('x', 'outra')), /IDENTITY_CONFLICT/);
await expectErr('dono de outra loja não emite tíquete aqui', () => issue('STAFF', sEmail('x'), OTHER_OWNER), /FORBIDDEN/);
await expectErr('caixa não emite tíquete', () => issue('STAFF', sEmail('x'), CASHIER_OLD), /FORBIDDEN/);
await expectErr('tipo errado (domínio de garçom num tíquete STAFF) é recusado', () => issue('STAFF', wEmail('x')), /IDENTITY_CONFLICT/);
await expectErr('tipo desconhecido é recusado', () => issue('OWNER', sEmail('x')), /INVALID_INPUT/);
await expectErr('e-mail comum não recebe tíquete', () => issue('STAFF', 'alguem@gmail.com'), /IDENTITY_CONFLICT/);
{
  const tk4 = await issue('STAFF', sEmail('certo'));
  await expectErr('tíquete válido não isenta conta com outro e-mail', () => gotrueCreate(uid(9), sEmail('outro'), { provision_ticket: tk4 }, {}), /Aceite/);
  await expectErr('tíquete válido não isenta conta de outra loja', () => gotrueCreate(uid(10), sEmail('certo', 'outra'), { provision_ticket: tk4 }, {}), /Aceite/);
  await expectErr('tíquete inventado é recusado', () => gotrueCreate(uid(11), sEmail('certo'), { provision_ticket: '11111111-1111-1111-1111-111111111111' }, {}), /Aceite/);
  await expectErr('tíquete malformado é recusado', () => gotrueCreate(uid(12), sEmail('certo'), { provision_ticket: "x' OR true --" }, {}), /Aceite/);
}
// 6) Cadastro público continua exigindo termos; com aceite válido continua funcionando e gravando aceite.
await expectErr('cadastro público sem aceite continua barrado', () => gotrueCreate(uid(13), 'cliente@x.com', { name: 'Cliente' }, {}), /Aceite/);
await gotrueCreate(uid(14), 'cliente2@x.com', { name: 'Cliente', legal_accepted: 'true', legal_version: '2026-10', legal_audience: 'customer' }, {});
ok('cadastro público com aceite segue funcionando e grava aceite', (await acceptances(uid(14))) === 1);
await expectErr('convite falso continua barrado', () => gotrueCreate(uid(15), 'x@x.com', { waiter_signup_slug: 'adegaze' }, {}), /INVITE_REQUIRED/);
// 7) Privilégios.
await expectErr('authenticated não emite tíquete', () => as('authenticated', OWNER, () => q(`SELECT public.auth_provision_ticket_issue($1,'STAFF',$2,$3)`, [T, sEmail('y'), OWNER])), /permission denied/);
await expectErr('anon não emite tíquete', () => as('anon', null, () => q(`SELECT public.auth_provision_ticket_issue($1,'STAFF',$2,$3)`, [T, sEmail('y'), OWNER])), /permission denied/);
await expectErr('service_role não consome tíquete direto', () => as('service_role', null, () => q(`SELECT public._auth_provision_ticket_consume($1,$2,'{}')`, [uid(16), sEmail('y')])), /permission denied/);
await expectErr('authenticated não lê tíquetes', () => as('authenticated', OWNER, () => q(`SELECT * FROM public.auth_provision_tickets`)), /permission denied/);
await expectErr('service_role não lê tíquetes direto', () => as('service_role', null, () => q(`SELECT * FROM public.auth_provision_tickets`)), /permission denied/);
// 8) Limite de tíquetes abertos.
for (let i = 0; i < 20; i++) { try { await issue('STAFF', sEmail('lote' + i)); } catch { break; } }
await expectErr('no máximo 20 tíquetes abertos por loja', () => issue('STAFF', sEmail('lote99')), /RATE_LIMITED/);
await q(`UPDATE public.auth_provision_tickets SET expires_at = now() - interval '1 second' WHERE used_at IS NULL`);
// 9) Provisão completa do funcionário criado por tíquete (staff_provision confere app_metadata pós-UPDATE).
await db.exec(`INSERT INTO public.users(id,name,email) VALUES ('${uid(3)}','Caixa 1','${sEmail('caixa1')}') ON CONFLICT DO NOTHING`);
await as('service_role', null, () => q(`SELECT public.staff_provision($1,$2,'Caixa Um','caixa1','CASHIER',NULL,NULL,$3,$4)`, [T, uid(3), sEmail('caixa1'), OWNER]));
r = await q(`SELECT role FROM public.staff_profiles WHERE user_id=$1`, [uid(3)]);
ok('conta criada por tíquete é provisionada como funcionário', r.rows[0]?.role === 'CASHIER');

// ---------- rollback byte a byte e reaplicação ----------
const usersBefore = (await q(`SELECT count(*)::int n FROM auth.users`)).rows[0].n;
await db.exec(DOWN_B);
ok('rollback E1b devolve as funções de termos ao estado da E1 byte a byte', (await legalHash()) === LEGAL_E1);
r = await q(`SELECT to_regclass('public.auth_provision_tickets') a, to_regclass('public._pdv_e1b_legal_restore') b, to_regprocedure('public.auth_provision_ticket_issue(uuid,text,text,uuid)') c`);
ok('rollback E1b remove tabela, restauração e funções', r.rows[0].a === null && r.rows[0].b === null && r.rows[0].c === null);
ok('rollback E1b não apaga contas', (await q(`SELECT count(*)::int n FROM auth.users`)).rows[0].n === usersBefore);
await db.exec(UP_B);
const LEGAL_B = await legalHash();
tk = await issue('STAFF', sEmail('depois'));
await gotrueCreate(uid(20), sEmail('depois'), { provision_ticket: tk }, { staff_tenant_id: T });
ok('reaplicar E1b volta a funcionar', true);
await db.exec(DOWN_B); await db.exec(UP_B);
ok('apply → rollback → apply → rollback → apply estável', (await legalHash()) === LEGAL_B);
await expectErr('aplicar E1b duas vezes falha fechada', () => db.exec(UP_B), /already exists|já contém/);
await db.exec('ROLLBACK').catch(() => {});
ok('falha da segunda aplicação não muda as funções', (await legalHash()) === LEGAL_B);
// Falha fechada sem E1: rollback das duas e tentar E1b direto.
await db.exec(DOWN_B); await db.exec(DOWN);
ok('rollback E1b + E1 volta à baseline byte a byte', (await legalHash()) === LEGAL_BEFORE);
await expectErr('E1b sem E1 falha fechada', () => db.exec(UP_B), /PDV E1B PRE/);
await db.exec('ROLLBACK').catch(() => {});
ok('E1b sem E1 não deixa objetos', (await q(`SELECT to_regclass('public.auth_provision_tickets') a`)).rows[0].a === null);

console.log(`\n${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
