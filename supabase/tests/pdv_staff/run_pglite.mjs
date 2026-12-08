// PDV v2 — E1 (20261208000100_pdv_e1_staff_profiles): migração + rollback em PGlite com pgcrypto real.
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

// ---------- aplicar ----------
await db.exec(UP);
ok('migração aplica', true);
{
  const d = (await q(`SELECT pg_get_functiondef('public._legal_signup_check()'::regprocedure) c, pg_get_functiondef('public._legal_signup_record()'::regprocedure) r`)).rows[0];
  ok('patch de termos preserva a guarda de convite e adiciona staff_tenant_id', d.c.includes('INVITE_REQUIRED') && d.c.includes('staff_tenant_id') && d.r.includes('team_signup_slug') && d.r.includes('staff_tenant_id'));
}
await expectErr('convite falso continua barrado depois da migração', () => q(`INSERT INTO auth.users(id,email,raw_app_meta_data,raw_user_meta_data) VALUES (gen_random_uuid(),'x@x.com','{"provider":"email"}','{"waiter_signup_slug":"adegaze"}')`), /INVITE_REQUIRED/);
await expectErr('authenticated não lê _pdv_e1_legal_restore', () => as('authenticated', OWNER, () => q(`SELECT * FROM public._pdv_e1_legal_restore`)), /permission denied/);

let r = await q(`SELECT * FROM public.staff_profiles WHERE user_id=$1`, [WAITER1]);
ok('backfill copia garçom existente como WAITER', r.rows.length === 1 && r.rows[0].source === 'WAITER' && r.rows[0].role === 'WAITER' && r.rows[0].display_name === 'João Garçom');

// espelho de garçom novo e suspensão
await db.exec(`INSERT INTO auth.users(id,email,raw_app_meta_data) VALUES ('${WAITER2}','maria.adegaze@garcom.deliverychannel.local','{"waiter_tenant_id":"${T}","provider":"email"}');
INSERT INTO public.users(id,name,email) VALUES ('${WAITER2}','Maria','m');
INSERT INTO public.tenant_users(user_id,tenant_id,role_id) VALUES ('${WAITER2}','${T}','WAITER');
INSERT INTO public.waiter_profiles(user_id,tenant_id,username,phone) VALUES ('${WAITER2}','${T}','maria','11999990001');`);
r = await q(`SELECT active FROM public.staff_profiles WHERE user_id=$1`, [WAITER2]);
ok('gatilho espelha garçom novo', r.rows[0]?.active === true);
await db.exec(`UPDATE public.waiter_profiles SET active=false WHERE user_id='${WAITER2}'`);
r = await q(`SELECT active FROM public.staff_profiles WHERE user_id=$1`, [WAITER2]);
ok('gatilho espelha suspensão do garçom', r.rows[0]?.active === false);

// termos: isenção só para staff_tenant_id de loja existente
const staffEmail = (u) => `${u}.adegaze@staff.deliverychannel.local`;
await db.exec(`INSERT INTO auth.users(id,email,raw_app_meta_data) VALUES ('${S1}','${staffEmail('marina')}','{"staff_tenant_id":"${T}","provider":"email"}')`);
ok('conta de funcionário (staff_tenant_id) dispensa aceite de termos', true);
r = await q(`SELECT count(*)::int n FROM public.legal_acceptances WHERE user_id=$1`, [S1]);
ok('conta de funcionário não grava aceite de cliente', r.rows[0].n === 0);
await expectErr('conta de e-mail comum continua exigindo termos', () => q(`INSERT INTO auth.users(id,email,raw_app_meta_data) VALUES (gen_random_uuid(),'a@b.com','{"provider":"email"}')`), /Aceite/);
await expectErr('staff_tenant_id de loja inexistente não isenta', () => q(`INSERT INTO auth.users(id,email,raw_app_meta_data) VALUES (gen_random_uuid(),'z@b.com','{"provider":"email","staff_tenant_id":"${'3'.repeat(8)}-0000-0000-0000-000000000000"}')`), /Aceite/);
await db.exec(`INSERT INTO auth.users(id,email,raw_app_meta_data) VALUES
 ('${S2}','${staffEmail('ana2')}','{"staff_tenant_id":"${T}"}'),
 ('${S3}','errado@staff.deliverychannel.local','{"staff_tenant_id":"${T}"}'),
 ('${S4}','${staffEmail('dupla')}','{"staff_tenant_id":"${T}"}'),
 ('${S5}','${staffEmail('chef')}','{"staff_tenant_id":"${T}"}');
INSERT INTO public.users(id,name,email) VALUES ('${S4}','Dupla','d');
INSERT INTO public.tenant_users(user_id,tenant_id,role_id) VALUES ('${S4}','${O}','CASHIER');`);

// ---------- privilégios ----------
await expectErr('authenticated não executa staff_provision', () => as('authenticated', OWNER, () =>
  q(`SELECT public.staff_provision($1,$2,'Marina','marina','CASHIER',NULL,NULL,$3,$4)`, [T, S1, staffEmail('marina'), OWNER])), /permission denied/);
await expectErr('anon não executa staff_list', () => as('anon', null, () => q(`SELECT public.staff_list($1)`, [T])), /permission denied/);
await expectErr('authenticated não lê staff_pins', () => as('authenticated', OWNER, () => q(`SELECT * FROM public.staff_pins`)), /permission denied/);

// ---------- estado do usuário ----------
const state = (u) => as('service_role', null, () => q(`SELECT public.staff_username_state($1,$2) s`, [T, u])).then(x => x.rows[0].s.state);
ok('usuário livre', (await state('marina')) === 'FREE');
ok('usuário de garçom aparece como TAKEN', (await state('joao')) === 'TAKEN');

// ---------- provisão ----------
const provision = (user, name, username, role, actor, email = staffEmail(username), shift = null) => as('service_role', null, () =>
  q(`SELECT public.staff_provision($1,$2,$3,$4,$5,'11988887777',$6,$7,$8)`, [T, user, name, username, role, shift, email, actor]));
await provision(S1, 'Marina Souza', 'marina', 'CASHIER', OWNER, staffEmail('marina'), 'Manhã 08–14');
r = await q(`SELECT sp.role, sp.source, sp.shift_label, tu.role_id, tu.status FROM public.staff_profiles sp JOIN public.tenant_users tu USING (tenant_id, user_id) WHERE sp.user_id=$1`, [S1]);
ok('dono cadastra caixa (perfil + vínculo)', r.rows[0]?.role === 'CASHIER' && r.rows[0]?.role_id === 'CASHIER' && r.rows[0]?.source === 'STAFF' && r.rows[0]?.shift_label === 'Manhã 08–14');
ok('usuário cadastrado vira ACTIVE', (await state('marina')) === 'ACTIVE');
await expectErr('gerente não cadastra gerente', () => provision(S2, 'Ana Dois', 'ana2', 'MANAGER', MANAGER), /FORBIDDEN/);
await expectErr('caixa não cadastra ninguém', () => provision(S5, 'Chef', 'chef', 'KITCHEN', CASHIER_OLD), /FORBIDDEN/);
await expectErr('papel OWNER/DRIVER/WAITER não é aceito aqui', () => provision(S5, 'Chef', 'chef', 'OWNER', OWNER), /FORBIDDEN/);
await expectErr('dono de outra loja não cadastra aqui', () => provision(S5, 'Chef', 'chef', 'KITCHEN', OTHER_OWNER), /FORBIDDEN/);
await provision(S2, 'Ana Dois', 'ana2', 'MANAGER', OWNER);
ok('dono cadastra gerente', (await state('ana2')) === 'ACTIVE');
await expectErr('e-mail sintético que não confere é recusado', () => provision(S3, 'Errado', 'errado', 'CASHIER', OWNER, 'errado@staff.deliverychannel.local'), /IDENTITY_CONFLICT/);
await expectErr('conta com vínculo em outra loja é recusada', () => provision(S4, 'Dupla', 'dupla', 'CASHIER', OWNER), /IDENTITY_CONFLICT/);
await expectErr('usuário de garçom não pode ser reaproveitado', () => provision(S5, 'Chef', 'joao', 'KITCHEN', OWNER, staffEmail('joao')), /TAKEN/);
await expectErr('nome inválido', () => provision(S5, 'C', 'chef', 'KITCHEN', OWNER), /INVALID_INPUT/);
await provision(S5, 'Chef Pedro', 'chef', 'KITCHEN', MANAGER);
ok('gerente cadastra cozinha', (await state('chef')) === 'ACTIVE');

r = await as('service_role', null, () => q(`SELECT public.staff_assert_member($1,$2) a, public.staff_assert_member($1,$3) b`, [T, S1, WAITER1]));
ok('assert_member: só contas do fluxo de funcionário', r.rows[0].a === true && r.rows[0].b === false);
r = await as('service_role', null, () => q(`SELECT public.staff_reusable_identity($1,'marina') a`, [T]));
ok('identidade já provisionada não é "reaproveitável"', r.rows[0].a === null);
r = await as('service_role', null, () => q(`SELECT public.staff_can_manage($1,$2,$3) a, public.staff_can_manage($1,$4,$3) b, public.staff_can_manage($1,$4,$5) c, public.staff_can_manage($1,$6,$5) d`, [T, S1, MANAGER, S2, OWNER, WAITER1]));
ok('staff_can_manage: gerente mexe em caixa, não em gerente; dono sim; garçom nunca por aqui', r.rows[0].a === true && r.rows[0].b === false && r.rows[0].c === true && r.rows[0].d === false);
await expectErr('authenticated não executa staff_can_manage', () => as('authenticated', OWNER, () => q(`SELECT public.staff_can_manage($1,$2,$3)`, [T, S1, OWNER])), /permission denied/);

// ---------- leitura (RLS e lista) ----------
r = await as('authenticated', OWNER, () => q(`SELECT user_id FROM public.staff_profiles`));
ok('dono vê a equipe toda da loja', r.rows.length === 5);
r = await as('authenticated', S1, () => q(`SELECT user_id FROM public.staff_profiles`));
ok('caixa vê só o próprio perfil', r.rows.length === 1 && r.rows[0].user_id === S1);
r = await as('authenticated', OTHER_OWNER, () => q(`SELECT user_id FROM public.staff_profiles`));
ok('dono de outra loja não vê nada', r.rows.length === 0);
r = await as('authenticated', OWNER, () => q(`SELECT public.staff_list($1) l`, [T]));
const list = r.rows[0].l;
ok('staff_list traz nome, função, origem e has_pin', list.length === 5 && list.some(x => x.username === 'joao' && x.source === 'WAITER') && list.every(x => x.has_pin === false) && !JSON.stringify(list).includes('pin_hash'));
ok('staff_list põe suspensos por último', list[list.length - 1].username === 'maria' && list[list.length - 1].active === false);
await expectErr('caixa não lista a equipe', () => as('authenticated', S1, () => q(`SELECT public.staff_list($1)`, [T])), /FORBIDDEN/);
await expectErr('dono de outra loja não lista', () => as('authenticated', OTHER_OWNER, () => q(`SELECT public.staff_list($1)`, [T])), /FORBIDDEN/);

// ---------- PIN ----------
const setPin = (actor, user, pin) => as('authenticated', actor, () => q(`SELECT public.staff_set_pin($1,$2,$3)`, [T, user, pin]));
for (const weak of ['1234', '1111', '123', '9876', 'abcd', '1234567', '456789']) {
  await expectErr(`PIN fraco recusado (${weak})`, () => setPin(OWNER, S1, weak), /WEAK_PIN/);
}
await setPin(S1, S1, '2580');
ok('funcionário define o próprio PIN', true);
await expectErr('caixa não define PIN de outro', () => setPin(S1, S5, '2468'), /FORBIDDEN/);
await expectErr('gerente não define PIN de outro gerente', () => setPin(MANAGER, S2, '2468'), /FORBIDDEN/);
await setPin(MANAGER, S5, '1357');
await setPin(OWNER, S2, '8642');
r = await q(`SELECT pin_hash FROM public.staff_pins WHERE user_id=$1`, [S1]);
ok('PIN guardado só como bcrypt', /^\$2a\$08\$/.test(r.rows[0].pin_hash) && !r.rows[0].pin_hash.includes('2580'));

const verify = (actor, username, pin) => as('authenticated', actor, () => q(`SELECT public.staff_verify_pin($1,$2,$3) v`, [T, username, pin])).then(x => x.rows[0].v);
let v = await verify(S1, 'ana2', '8642');
ok('PIN certo devolve quem aprovou', v.ok === true && v.role === 'MANAGER' && v.user_id === S2);
v = await verify(S1, 'ninguem', '8642');
ok('usuário inexistente: resposta neutra', v.ok === false && v.reason === 'INVALID');
v = await verify(S1, 'joao', '8642');
ok('sem PIN: resposta neutra', v.ok === false && v.reason === 'INVALID');
await expectErr('quem não é da loja não confere PIN', () => verify(OTHER_OWNER, 'ana2', '8642'), /FORBIDDEN/);
for (let i = 1; i <= 4; i++) { v = await verify(S1, 'chef', '0000'); }
ok('4 erros ainda não bloqueiam', v.reason === 'INVALID');
v = await verify(S1, 'chef', '0000');
ok('5º erro bloqueia', v.reason === 'LOCKED');
v = await verify(S1, 'chef', '1357');
ok('bloqueado recusa até o PIN certo', v.ok === false && v.reason === 'LOCKED');
await setPin(MANAGER, S5, '1593');
v = await verify(S1, 'chef', '1593');
ok('redefinir o PIN desbloqueia', v.ok === true);
await as('authenticated', OWNER, () => q(`SELECT public.staff_clear_pin($1,$2)`, [T, S5]));
v = await verify(S1, 'chef', '1593');
ok('PIN removido deixa de valer', v.ok === false);
r = await as('authenticated', OWNER, () => q(`SELECT public.staff_list($1) l`, [T]));
ok('has_pin reflete o PIN', r.rows[0].l.find(x => x.username === 'marina').has_pin === true && r.rows[0].l.find(x => x.username === 'chef').has_pin === false);

// ---------- login ----------
const login = (u, ip = 'ip1') => as('service_role', null, () => q(`SELECT public.staff_login_check('adegaze',$1,$2) c`, [u, ip])).then(x => x.rows[0].c);
let c = await login('Marina');
ok('login resolve conta ativa (usuário sem diferenciar maiúsculas)', c.allowed === true && c.user_id === S1 && c.email === staffEmail('marina'));
c = await login('joao', 'ip9');
ok('login também serve para garçom (e-mail do garçom)', c.allowed === true && c.email.endsWith('@garcom.deliverychannel.local'));
c = await login('maria', 'ip8');
ok('garçom suspenso não entra', c.allowed === false);
for (let i = 0; i < 5; i++) c = await login('zzz', 'ip7');
c = await login('zzz', 'ip7');
ok('6ª tentativa no minuto é limitada', c.allowed === false && c.reason === 'RATE_LIMITED');
await as('service_role', null, () => q(`SELECT public.staff_mark_login($1,$2)`, [T, S1]));
r = await q(`SELECT last_login_at FROM public.staff_profiles WHERE user_id=$1`, [S1]);
ok('último acesso registrado', r.rows[0].last_login_at !== null);

// ---------- edição / suspensão ----------
const update = (actor, user, role, name = 'Marina S.') => as('service_role', null, () => q(`SELECT public.staff_update($1,$2,$3,$4,$5,NULL,'Tarde')`, [T, user, actor, name, role]));
await update(MANAGER, S1, 'OPERATOR');
r = await q(`SELECT sp.role, tu.role_id, u.name FROM public.staff_profiles sp JOIN public.tenant_users tu USING (tenant_id,user_id) JOIN public.users u ON u.id=sp.user_id WHERE sp.user_id=$1`, [S1]);
ok('edição muda função no perfil e no vínculo', r.rows[0].role === 'OPERATOR' && r.rows[0].role_id === 'OPERATOR' && r.rows[0].name === 'Marina S.');
await expectErr('gerente não promove a gerente', () => update(MANAGER, S1, 'MANAGER'), /FORBIDDEN/);
await expectErr('gerente não edita outro gerente', () => update(MANAGER, S2, 'CASHIER'), /FORBIDDEN/);
await expectErr('ninguém muda a própria função', () => update(S2, S2, 'CASHIER'), /FORBIDDEN/);
await expectErr('garçom não é editado por aqui', () => update(OWNER, WAITER1, 'CASHIER'), /NOT_FOUND/);
const setActive = (actor, user, a) => as('service_role', null, () => q(`SELECT public.staff_set_active($1,$2,$3,$4)`, [T, user, actor, a]));
await setActive(OWNER, S1, false);
r = await q(`SELECT tu.status, sp.active FROM public.staff_profiles sp JOIN public.tenant_users tu USING (tenant_id,user_id) WHERE sp.user_id=$1`, [S1]);
ok('suspender marca perfil e vínculo (sem apagar)', r.rows[0].status === 'SUSPENDED' && r.rows[0].active === false);
c = await login('marina', 'ip5');
ok('suspenso não entra', c.allowed === false);
await expectErr('ninguém suspende a si mesmo', () => setActive(S2, S2, false), /FORBIDDEN/);
await setActive(OWNER, S1, true);
c = await login('marina', 'ip4');
ok('reativado volta a entrar', c.allowed === true);
r = await q(`SELECT count(*)::int n FROM auth.users`);
ok('nenhuma conta foi apagada', r.rows[0].n === 11);

// ---------- rollback e reaplicação ----------
await db.exec(DOWN);
ok('rollback devolve as funções de termos byte a byte', (await legalHash()) === LEGAL_BEFORE);
r = await q(`SELECT to_regclass('public.staff_profiles') a, to_regclass('public.staff_pins') b, to_regprocedure('public.staff_list(uuid)') c, to_regprocedure('public.staff_can_manage(uuid,uuid,uuid)') d`);
ok('rollback remove tabelas e funções', r.rows[0].a === null && r.rows[0].b === null && r.rows[0].c === null && r.rows[0].d === null);
await expectErr('rollback devolve a regra de termos original', () => q(`INSERT INTO auth.users(id,email,raw_app_meta_data) VALUES (gen_random_uuid(),'n@staff.deliverychannel.local','{"provider":"email","staff_tenant_id":"${T}"}')`), /Aceite/);
r = await q(`SELECT count(*)::int n FROM public.tenant_users WHERE user_id IN ($1,$2)`, [S1, S2]);
ok('rollback preserva vínculos e contas', r.rows[0].n === 2);
await db.exec(UP);
r = await q(`SELECT count(*)::int n FROM public.staff_profiles WHERE source='WAITER'`);
ok('reaplicar a migração refaz o espelho dos garçons', r.rows[0].n === 2);
await db.exec(DOWN);
ok('apply → rollback → apply → rollback', true);
ok('segundo rollback também devolve as funções byte a byte', (await legalHash()) === LEGAL_BEFORE);
r = await q(`SELECT to_regclass('public._pdv_e1_legal_restore') t`);
ok('rollback remove a tabela de restauração', r.rows[0].t === null);
// Falha fechada: se a definição viva não tiver o trecho esperado, nada é aplicado.
await db.exec(`CREATE OR REPLACE FUNCTION public._legal_signup_record() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$ BEGIN RETURN NEW; END; $$;`);
await expectErr('migração falha fechada se o trecho de garçom sumiu', () => db.exec(UP), /PDV E1 PATCH/);
await db.exec('ROLLBACK').catch(() => {});
r = await q(`SELECT to_regclass('public.staff_profiles') a, to_regclass('public._pdv_e1_legal_restore') b`);
ok('falha fechada não deixa objetos para trás', r.rows[0].a === null && r.rows[0].b === null);

console.log(`\n${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
