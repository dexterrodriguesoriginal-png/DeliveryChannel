// Ferramentas da loja (20261207000100): migration + rollback em PGlite.
// Usa as definições REAIS de set_tenant_module (20261019002400 + 20261118000100) e set_store_tool (20261103000100),
// extraídas dos arquivos de migração, sobre uma fixture mínima.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../../..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const strip = (sql) => sql.replace(/NOTIFY pgrst[^;]*;/g, '');
const UP = strip(read('supabase/migrations/20261207000100_store_tool_entitlements.sql'));
const DOWN = strip(read('supabase/rollback/20261207000100_store_tool_entitlements_down.sql'));

function extractFn(file, startMarker) {
  const src = read(file);
  const i = src.indexOf(startMarker);
  assert.ok(i >= 0, `marker ${startMarker} em ${file}`);
  const body = src.indexOf('$$', i);
  const end = src.indexOf('$$;', body + 2);
  return src.slice(i, end + 3);
}
let setTenantModule = extractFn('supabase/migrations/20261019002400_tenant_modules.sql', 'CREATE OR REPLACE FUNCTION public.set_tenant_module(');
// Estado de produção: a migração da Abertura da loja já acrescentou store_presentation.
setTenantModule = setTenantModule.replace("'pos', 'loyalty', 'credit_tab'", "'pos', 'loyalty', 'credit_tab', 'store_presentation'");
const setStoreTool = extractFn('supabase/migrations/20261103000100_entrega1.sql', 'CREATE FUNCTION public.set_store_tool(');

const T = '10000000-0000-0000-0000-000000000001'; // loja principal
const O = '10000000-0000-0000-0000-000000000002'; // outra loja
const L = '10000000-0000-0000-0000-000000000003'; // loja legada (sem linhas em tenant_modules)
const OWNER = '90000000-0000-0000-0000-000000000001';
const MANAGER = '90000000-0000-0000-0000-000000000002';
const CASHIER = '90000000-0000-0000-0000-000000000003';
const OTHER_OWNER = '90000000-0000-0000-0000-000000000004';

async function fixture(db) {
  await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('test.uid',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated;
CREATE TABLE public.tenants(id uuid PRIMARY KEY, slug text UNIQUE, name text, status text DEFAULT 'ACTIVE');
CREATE TABLE public.tenant_users(tenant_id uuid REFERENCES public.tenants(id), user_id uuid, role_id text, status text);
CREATE TABLE public.tenant_modules (
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  module_key text NOT NULL,
  enabled boolean NOT NULL DEFAULT false,
  config jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, module_key),
  CONSTRAINT tenant_modules_module_key_check CHECK (module_key IN ('delivery','pickup','addons','kds','dine_in','counter','service_fee',
 'printing','weight','barcode','substitution','variants','reserve_exchange','scheduling',
 'quotes','street_vendor','pos','loyalty','credit_tab','store_presentation'))
);
CREATE TABLE public.store_tools(tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  tool text NOT NULL CHECK(tool IN('waiter','kitchen')), enabled boolean NOT NULL DEFAULT false, PRIMARY KEY(tenant_id,tool));
CREATE TABLE public.kitchen_settings(tenant_id uuid PRIMARY KEY, enabled boolean NOT NULL DEFAULT false, updated_by uuid, updated_at timestamptz DEFAULT now());
CREATE TABLE public.store_access_audit(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, tenant_id uuid, actor_id uuid NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT now(), kind text NOT NULL, role text, permission text, tool text, enabled boolean NOT NULL);
CREATE TABLE public.audit_events(id bigint GENERATED ALWAYS AS IDENTITY, action text, tenant uuid);
CREATE TABLE public.totem_users(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tenant_id uuid, is_active boolean NOT NULL DEFAULT true);
CREATE TABLE public.totem_devices(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tenant_id uuid, revoked_at timestamptz);
CREATE FUNCTION public.log_audit_event(varchar, varchar, text, varchar, text, text, uuid) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
  INSERT INTO public.audit_events(action, tenant) VALUES ($1, $7) $$;
CREATE FUNCTION public._tenant_module_disable_blockers(uuid, text) RETURNS text[] LANGUAGE sql STABLE AS $$ SELECT ARRAY[]::text[] $$;
CREATE FUNCTION public.has_tenant_scoped_role(p_tenant uuid, p_roles text[]) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.tenant_id=p_tenant AND tu.user_id=auth.uid() AND tu.status='ACTIVE' AND tu.role_id = ANY(p_roles)) $$;
CREATE FUNCTION public.is_tenant_module_member(p_tenant uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.tenant_id=p_tenant AND tu.user_id=auth.uid() AND tu.status='ACTIVE') $$;
GRANT EXECUTE ON FUNCTION public.is_tenant_module_member(uuid) TO authenticated;
`);
  await db.exec(setTenantModule);
  await db.exec(`REVOKE ALL ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) TO authenticated;`);
  await db.exec(setStoreTool);
  await db.exec(`REVOKE ALL ON FUNCTION public.set_store_tool(uuid,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_store_tool(uuid,text,boolean) TO authenticated;
INSERT INTO public.tenants(id,slug,name) VALUES ('${T}','loja','Loja'),('${O}','outra','Outra'),('${L}','legada','Legada');
INSERT INTO public.tenant_users VALUES
 ('${T}','${OWNER}','OWNER','ACTIVE'),('${T}','${MANAGER}','MANAGER','ACTIVE'),('${T}','${CASHIER}','CASHIER','ACTIVE'),
 ('${O}','${OTHER_OWNER}','OWNER','ACTIVE');
INSERT INTO public.tenant_modules(tenant_id,module_key,enabled,updated_at) VALUES
 ('${T}','pos',true,'2026-10-20T10:00:00Z'),('${T}','delivery',true,'2026-10-20T10:00:00Z'),('${T}','kds',true,'2026-10-20T10:00:00Z'),
 ('${T}','dine_in',false,'2026-10-20T10:00:00Z'),('${T}','pickup',false,'2026-10-20T10:00:00Z'),('${T}','loyalty',true,'2026-10-20T10:00:00Z'),
 ('${O}','pos',true,now());
INSERT INTO public.store_tools VALUES ('${T}','kitchen',false),('${T}','waiter',true),('${O}','kitchen',true);
INSERT INTO public.totem_users(tenant_id,is_active) VALUES ('${T}',true),('${O}',false);
INSERT INTO public.totem_devices(tenant_id,revoked_at) VALUES ('${O}',now());
`);
}

const db = new PGlite();
await fixture(db);
const snap = async (sql) => JSON.stringify((await db.query(sql)).rows);
const modulesBefore = await snap(`SELECT tenant_id,module_key,enabled,config,updated_at FROM public.tenant_modules ORDER BY 1,2`);
const toolsBefore = await snap(`SELECT * FROM public.store_tools ORDER BY 1,2`);

await db.exec(UP);
await db.exec(UP); // idempotente
console.log('PASS migration aplica duas vezes (idempotente)');

// Nada existente foi alterado; só a linha nova do totem (loja que já usa) entrou.
const modulesAfter = await snap(`SELECT tenant_id,module_key,enabled,config,updated_at FROM public.tenant_modules WHERE module_key <> 'totem' ORDER BY 1,2`);
assert.equal(modulesAfter, modulesBefore);
assert.equal(await snap(`SELECT * FROM public.store_tools ORDER BY 1,2`), toolsBefore);
assert.deepEqual((await db.query(`SELECT tenant_id,enabled FROM public.tenant_modules WHERE module_key='totem'`)).rows, [{ tenant_id: T, enabled: true }]);
console.log('PASS dados existentes preservados; totem ligado só para quem já usa (usuário ativo ou aparelho não revogado)');

const ent = async (tenant) => Object.fromEntries((await db.query(
  `SELECT tool_key,status,source,price_cents_snapshot,currency FROM public.store_tool_entitlements WHERE tenant_id=$1 ORDER BY tool_key`, [tenant])).rows
  .map(r => [r.tool_key, r]));
let e = await ent(T);
assert.deepEqual(Object.keys(e).sort(), ['delivery', 'pos', 'totem', 'waiter']);
assert.ok(Object.values(e).every(r => r.status === 'active' && r.source === 'migration' && r.price_cents_snapshot === null && r.currency === 'BRL'));
// kds: módulo ligado, mas store_tools.kitchen desligado → Cozinha NÃO é adquirida (store_tools é a fonte do servidor).
assert.equal(e.kds, undefined);
// loyalty ligado por predefinição, mas "Em breve": não vira direito.
assert.equal(e.loyalty, undefined);
assert.deepEqual(Object.keys(await ent(O)).sort(), ['kds', 'pos']);
assert.deepEqual(Object.keys(await ent(L)).sort(), ['delivery', 'pickup', 'pos', 'printing']);
const acq = (await db.query(`SELECT acquired_at FROM public.store_tool_entitlements WHERE tenant_id='${T}' AND tool_key='pos'`)).rows[0].acquired_at;
assert.equal(new Date(acq).toISOString(), '2026-10-20T10:00:00.000Z');
console.log('PASS backfill: direitos = ferramentas ligadas (módulos, store_tools e legado), data de aquisição preservada');

// Restrição e RPC antiga aceitam 'totem'.
const as = async (uid, fn) => {
  await db.exec(`SELECT set_config('test.uid','${uid}',false)`);
  await db.exec('SET ROLE authenticated');
  try { return await fn(); } finally { await db.exec('RESET ROLE'); await db.exec(`SELECT set_config('test.uid','',false)`); }
};
await as(OWNER, () => db.query(`SELECT public.set_tenant_module('${T}','totem',false)`));
await as(OWNER, () => db.query(`SELECT public.set_tenant_module('${T}','totem',true)`));
await assert.rejects(db.query(`INSERT INTO public.tenant_modules(tenant_id,module_key) VALUES ('${T}','whatsapp')`), /check constraint/);
console.log('PASS totem é chave válida de tenant_modules e de set_tenant_module; chaves desconhecidas continuam recusadas');

// Permissões: anon sem execução; gerente, caixa e dono de outra loja recusados.
await db.exec('SET ROLE anon');
await assert.rejects(db.query(`SELECT public.set_store_tool_activation('${T}','pos',false)`), /permission denied/);
await assert.rejects(db.query(`SELECT * FROM public.store_tool_entitlements`), /permission denied/);
await assert.rejects(db.query(`SELECT public.set_store_tool_menu_order('${T}',ARRAY['pos'])`), /permission denied/);
await db.exec('RESET ROLE');
for (const uid of [MANAGER, CASHIER, OTHER_OWNER, '']) {
  await as(uid, () => assert.rejects(db.query(`SELECT public.set_store_tool_activation('${T}','pos',false)`), /AUTH_REQUIRED|TOOL_OWNER_REQUIRED/));
}
await as(OWNER, () => assert.rejects(db.query(`SELECT public.set_store_tool_activation('${T}','whatsapp',true)`), /TOOL_INVALID/));
await as(OWNER, () => assert.rejects(db.query(`SELECT public.set_store_tool_activation('${T}','loyalty',true)`), /TOOL_INVALID/));
await as(OWNER, () => assert.rejects(db.query(`SELECT public.set_store_tool_activation('${T}','pos',null)`), /TOOL_INVALID/));
console.log('PASS ativação: só o dono da própria loja; ferramentas Em breve e entradas inválidas recusadas');

// Escrita direta recusada (só RPC).
await as(OWNER, async () => {
  await assert.rejects(db.query(`INSERT INTO public.store_tool_entitlements(tenant_id,tool_key) VALUES ('${T}','pdv')`), /permission denied/);
  await assert.rejects(db.query(`UPDATE public.store_tool_entitlements SET price_cents_snapshot=0`), /permission denied/);
  await assert.rejects(db.query(`INSERT INTO public.store_tool_menu_order(tenant_id,items) VALUES ('${T}','{}')`), /permission denied/);
});
console.log('PASS nenhuma escrita direta nas tabelas novas');

// Cozinha (KDS): um interruptor grava store_tools.kitchen, kitchen_settings e tenant_modules.kds, e o direito.
let r = await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','kds',true) r`));
assert.deepEqual(r.rows[0].r, { tool: 'kds', enabled: true, alsoEnabled: [] });
const kitchen = async () => (await db.query(`SELECT
  (SELECT enabled FROM public.store_tools WHERE tenant_id='${T}' AND tool='kitchen') st,
  (SELECT enabled FROM public.kitchen_settings WHERE tenant_id='${T}') ks,
  (SELECT enabled FROM public.tenant_modules WHERE tenant_id='${T}' AND module_key='kds') tm,
  (SELECT status FROM public.store_tool_entitlements WHERE tenant_id='${T}' AND tool_key='kds') en,
  (SELECT canceled_at IS NOT NULL FROM public.store_tool_entitlements WHERE tenant_id='${T}' AND tool_key='kds') canceled`)).rows[0];
assert.deepEqual(await kitchen(), { st: true, ks: true, tm: true, en: 'active', canceled: false });
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','kds',false)`));
assert.deepEqual(await kitchen(), { st: false, ks: false, tm: false, en: 'canceled', canceled: true });
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','kds',true)`));
assert.deepEqual(await kitchen(), { st: true, ks: true, tm: true, en: 'active', canceled: false });
assert.ok((await db.query(`SELECT count(*)::int n FROM public.store_access_audit WHERE tenant_id='${T}' AND tool='kitchen'`)).rows[0].n === 3);
console.log('PASS Cozinha (KDS) unificada: store_tools.kitchen + kitchen_settings + módulo kds + direito, com auditoria');

// Garçom liga Mesa/Comanda junto.
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','waiter',false)`));
r = await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','waiter',true) r`));
assert.deepEqual(r.rows[0].r.alsoEnabled, ['dine_in']);
assert.equal((await db.query(`SELECT enabled FROM public.tenant_modules WHERE tenant_id='${T}' AND module_key='dine_in'`)).rows[0].enabled, true);
assert.equal((await ent(T)).dine_in.status, 'active');
assert.equal((await ent(T)).waiter.status, 'active');
r = await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','waiter',true) r`));
assert.deepEqual(r.rows[0].r.alsoEnabled, []);
console.log('PASS Garçom exige e liga Mesa/Comanda; desligar não mexe no salão');

// Módulo comum: grava tenant_modules e o direito; dependências da RPC antiga continuam valendo.
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','pos',false)`));
assert.equal((await db.query(`SELECT enabled FROM public.tenant_modules WHERE tenant_id='${T}' AND module_key='pos'`)).rows[0].enabled, false);
assert.equal((await ent(T)).pos.status, 'canceled');
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','dine_in',false)`));
await as(OWNER, () => assert.rejects(db.query(`SELECT public.set_store_tool_activation('${T}','service_fee',true)`), /MODULE_DEPENDENCY/));
assert.equal((await ent(T)).service_fee, undefined);
console.log('PASS módulos comuns pela RPC única; dependências (Taxa de serviço exige Mesa/Balcão) preservadas e atômicas');

// Direito pago (checkout futuro) nunca é cancelado pelo interruptor; preço congelado intocado.
await db.exec(`INSERT INTO public.store_tool_entitlements(tenant_id,tool_key,status,source,price_cents_snapshot,billing_interval)
  VALUES ('${T}','printing','active','checkout',4990,'month')`);
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','printing',true)`));
await as(OWNER, () => db.query(`SELECT public.set_store_tool_activation('${T}','printing',false)`));
const paid = (await db.query(`SELECT status,price_cents_snapshot,source FROM public.store_tool_entitlements WHERE tenant_id='${T}' AND tool_key='printing'`)).rows[0];
assert.deepEqual(paid, { status: 'active', price_cents_snapshot: 4990, source: 'checkout' });
assert.equal((await db.query(`SELECT enabled FROM public.tenant_modules WHERE tenant_id='${T}' AND module_key='printing'`)).rows[0].enabled, false);
console.log('PASS desligar (ativação) não cancela direito pago; preço congelado preservado');

// RLS: cada loja só lê o próprio.
await as(OWNER, async () => {
  const rows = (await db.query(`SELECT DISTINCT tenant_id FROM public.store_tool_entitlements`)).rows;
  assert.deepEqual(rows, [{ tenant_id: T }]);
});
await as(OTHER_OWNER, async () => {
  const rows = (await db.query(`SELECT DISTINCT tenant_id FROM public.store_tool_entitlements`)).rows;
  assert.deepEqual(rows, [{ tenant_id: O }]);
});
await as(CASHIER, async () => {
  assert.ok((await db.query(`SELECT 1 FROM public.store_tool_entitlements WHERE tenant_id='${T}'`)).rows.length > 0);
});
console.log('PASS RLS por loja: membros leem só a própria loja');

// Ordem do menu: dono e gerente; caixa não; validação.
await as(OWNER, () => db.query(`SELECT public.set_store_tool_menu_order('${T}',ARRAY['kds','pos','salon'])`));
await as(MANAGER, () => db.query(`SELECT public.set_store_tool_menu_order('${T}',ARRAY['pos','kds','salon','drivers'])`));
await as(CASHIER, () => assert.rejects(db.query(`SELECT public.set_store_tool_menu_order('${T}',ARRAY['pos'])`), /TOOL_ORDER_FORBIDDEN/));
await as(OTHER_OWNER, () => assert.rejects(db.query(`SELECT public.set_store_tool_menu_order('${T}',ARRAY['pos'])`), /TOOL_ORDER_FORBIDDEN/));
for (const bad of [`ARRAY['pos','pos']`, `ARRAY['Pos']`, `ARRAY['a b']`, `NULL::text[]`, `ARRAY[NULL]::text[]`,
  `(SELECT array_agg('t'||g) FROM generate_series(1,41) g)`]) {
  await as(OWNER, () => assert.rejects(db.query(`SELECT public.set_store_tool_menu_order('${T}',${bad})`), /TOOL_ORDER_INVALID/));
}
await as(CASHIER, async () => {
  assert.deepEqual((await db.query(`SELECT items FROM public.store_tool_menu_order WHERE tenant_id='${T}'`)).rows[0].items, ['pos', 'kds', 'salon', 'drivers']);
});
await as(OTHER_OWNER, async () => {
  assert.equal((await db.query(`SELECT items FROM public.store_tool_menu_order WHERE tenant_id='${T}'`)).rows.length, 0);
});
await as(OWNER, () => db.query(`SELECT public.set_store_tool_menu_order('${T}','{}'::text[])`));
console.log('PASS ordem do menu por loja: dono/gerente gravam, equipe lê, outra loja não vê; entradas inválidas recusadas');

// Rollback recusa com dados reais.
await assert.rejects(db.exec(DOWN), /TOOLS ROLLBACK/);
console.log('PASS rollback recusa quando há dados salvos por lojas');

// Rollback limpo em base nova e reaplicação.
const db2 = new PGlite();
await fixture(db2);
const fnBefore = (await db2.query(`SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) d`)).rows[0].d;
await db2.exec(UP);
await db2.exec(DOWN);
const fnAfter = (await db2.query(`SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) d`)).rows[0].d;
assert.equal(fnAfter, fnBefore);
assert.equal((await db2.query(`SELECT to_regclass('public.store_tool_entitlements') r`)).rows[0].r, null);
assert.equal((await db2.query(`SELECT count(*)::int n FROM public.tenant_modules WHERE module_key='totem'`)).rows[0].n, 0);
await db2.exec(UP);
assert.equal((await db2.query(`SELECT count(*)::int n FROM public.store_tool_entitlements`)).rows[0].n > 0, true);
console.log('PASS rollback limpo restaura set_tenant_module exato; reaplicar funciona');

// Convive com outras migrações que acrescentam chaves (ex.: nota_fiscal aplicada antes no staging).
const db3 = new PGlite();
await fixture(db3);
await db3.exec(`
DO $nf$ DECLARE v_def text; v_keys text[]; d text; BEGIN
 SELECT pg_get_constraintdef(c.oid) INTO v_def FROM pg_constraint c
  WHERE c.conname = 'tenant_modules_module_key_check' AND c.conrelid = 'public.tenant_modules'::regclass;
 SELECT array_agg(DISTINCT m[1] ORDER BY m[1]) INTO v_keys FROM regexp_matches(v_def, '''([a-z_]+)''', 'g') AS m;
 v_keys := v_keys || ARRAY['nota_fiscal'];
 ALTER TABLE public.tenant_modules DROP CONSTRAINT tenant_modules_module_key_check;
 EXECUTE format('ALTER TABLE public.tenant_modules ADD CONSTRAINT tenant_modules_module_key_check CHECK (module_key = ANY (ARRAY[%s]::text[]))',
  (SELECT string_agg(quote_literal(k), ',' ORDER BY k) FROM unnest(v_keys) AS k));
 SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) INTO d;
 EXECUTE regexp_replace(d, '''store_presentation''', '''store_presentation'', ''nota_fiscal''');
END $nf$;
INSERT INTO public.tenant_modules (tenant_id, module_key, enabled) VALUES ('${T}', 'nota_fiscal', false);
`);
await db3.exec(UP);
await db3.exec(UP);
const chk3 = (await db3.query(`SELECT pg_get_constraintdef(oid) d FROM pg_constraint WHERE conname='tenant_modules_module_key_check'`)).rows[0].d;
assert.match(chk3, /'nota_fiscal'/); assert.match(chk3, /'totem'/); assert.match(chk3, /'store_presentation'/);
const fn3 = (await db3.query(`SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) d`)).rows[0].d;
assert.match(fn3, /'nota_fiscal'/); assert.match(fn3, /'totem'/);
await db3.exec(`INSERT INTO public.tenant_modules (tenant_id, module_key, enabled) VALUES ('${O}', 'totem', false) ON CONFLICT DO NOTHING`);
await db3.exec(`DELETE FROM public.tenant_modules WHERE tenant_id='${O}' AND module_key='totem'`);
await db3.exec(DOWN);
const chk3b = (await db3.query(`SELECT pg_get_constraintdef(oid) d FROM pg_constraint WHERE conname='tenant_modules_module_key_check'`)).rows[0].d;
assert.match(chk3b, /'nota_fiscal'/); assert.doesNotMatch(chk3b, /'totem'/);
const fn3b = (await db3.query(`SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) d`)).rows[0].d;
assert.match(fn3b, /'nota_fiscal'/); assert.doesNotMatch(fn3b, /'totem'/);
assert.equal((await db3.query(`SELECT count(*)::int n FROM public.tenant_modules WHERE module_key='nota_fiscal'`)).rows[0].n, 1);
console.log('PASS convive com nota_fiscal (chave preservada na migração e no rollback)');

console.log('ALL PASS store_tools');
