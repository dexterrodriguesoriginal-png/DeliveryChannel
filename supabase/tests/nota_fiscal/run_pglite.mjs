// Nota fiscal (NFC-e): migrations 20261207091700/091800 + rollbacks em PGlite (fixture mínima, não é o schema real).
// Uso: node supabase/tests/nota_fiscal/run_pglite.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const M1 = read('supabase/migrations/20261207091700_nota_fiscal_core.sql');
const M2 = read('supabase/migrations/20261207091800_nota_fiscal_documents.sql');
const R1 = read('supabase/rollback/20261207091700_nota_fiscal_core_down.sql');
const R2 = read('supabase/rollback/20261207091800_nota_fiscal_documents_down.sql');

const T = '10000000-0000-0000-0000-000000000001', T2 = '10000000-0000-0000-0000-000000000002';
const OWNER = '90000000-0000-0000-0000-000000000001', MANAGER = '90000000-0000-0000-0000-000000000002';
const CASHIER = '90000000-0000-0000-0000-000000000003', STRANGER = '90000000-0000-0000-0000-000000000004';
const CAT = '30000000-0000-0000-0000-000000000001', CAT2 = '30000000-0000-0000-0000-000000000002';
const P1 = '40000000-0000-0000-0000-000000000001', P2 = '40000000-0000-0000-0000-000000000002', POTHER = '40000000-0000-0000-0000-000000000009';
const ORDER = '50000000-0000-0000-0000-000000000001';

const db = new PGlite();
let failed = 0;
const pass = (n, extra = '') => console.log('PASS', n, extra);
const fail = (n, d) => { failed++; console.log('FAIL', n, d ?? ''); };
async function as(uid, fn) {
  await db.exec(uid ? `SET test.uid = '${uid}'; SET ROLE authenticated;` : `SET test.uid = ''; SET ROLE service_role;`);
  try { return await fn(); } finally { await db.exec(`RESET ROLE;`); }
}
const run = (sql, params) => (/^\s*--|BEGIN;/.test(sql) && !params.length ? db.exec(sql) : db.query(sql, params));
async function ok(n, sql, params = [], uid = undefined) {
  try { const r = uid === undefined ? await run(sql, params) : await as(uid, () => run(sql, params)); pass(n); return r; }
  catch (e) { fail(n, 'unexpected error: ' + e.message); return null; }
}
async function err(n, sql, params = [], uid = undefined, match) {
  try { const r = uid === undefined ? await run(sql, params) : await as(uid, () => run(sql, params)); fail(n, 'unexpected OK ' + JSON.stringify(r.rows ?? '')); }
  catch (e) { if (/BEGIN;/.test(sql)) await db.exec('ROLLBACK').catch(() => {});
    if (match && !String(e.message).includes(match)) fail(n, 'wrong error: ' + e.message); else pass(n, '→ ' + String(e.message).split('\n')[0]); }
}
const eq = (n, a, b) => (JSON.stringify(a) === JSON.stringify(b) ? pass(n) : fail(n, `got ${JSON.stringify(a)} want ${JSON.stringify(b)}`));

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role BYPASSRLS;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA auth; GRANT USAGE ON SCHEMA auth TO authenticated, service_role;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('test.uid', true), '')::uuid $$;
GRANT EXECUTE ON FUNCTION auth.uid() TO PUBLIC;
CREATE TABLE public.tenants(id uuid PRIMARY KEY, slug text, status text DEFAULT 'ACTIVE');
CREATE TABLE public.tenant_users(id uuid DEFAULT gen_random_uuid(), tenant_id uuid REFERENCES public.tenants, user_id uuid, role_id varchar(32), status varchar(16) DEFAULT 'ACTIVE');
CREATE TABLE public.tenant_modules(tenant_id uuid REFERENCES public.tenants, module_key text NOT NULL, enabled boolean NOT NULL DEFAULT false,
 config jsonb DEFAULT '{}'::jsonb, PRIMARY KEY (tenant_id, module_key),
 CONSTRAINT tenant_modules_module_key_check CHECK (module_key IN ('delivery','pickup','pos','loyalty','credit_tab','store_presentation','minhas_ferramentas_x')));
CREATE FUNCTION public.set_tenant_module(p_tenant uuid, p_key text, p_enabled boolean, p_config jsonb DEFAULT '{}'::jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text;
BEGIN
 SELECT tu.role_id INTO v_role FROM public.tenant_users tu WHERE tu.tenant_id = p_tenant AND tu.user_id = auth.uid() AND tu.status = 'ACTIVE';
 IF v_role IS DISTINCT FROM 'OWNER' THEN RAISE EXCEPTION 'MODULE_OWNER_REQUIRED'; END IF;
 IF p_key IS NULL OR p_key NOT IN ('delivery', 'pickup', 'pos', 'loyalty', 'credit_tab', 'store_presentation') THEN RAISE EXCEPTION 'MODULE_UNKNOWN'; END IF;
 INSERT INTO public.tenant_modules(tenant_id, module_key, enabled, config) VALUES (p_tenant, p_key, p_enabled, p_config)
 ON CONFLICT (tenant_id, module_key) DO UPDATE SET enabled = EXCLUDED.enabled;
END $$;
CREATE TABLE public.categories(id uuid PRIMARY KEY, tenant_id uuid REFERENCES public.tenants, name text);
CREATE TABLE public.products(id uuid PRIMARY KEY, tenant_id uuid REFERENCES public.tenants, category_id uuid REFERENCES public.categories, name text, price numeric);
CREATE TABLE public.orders(id uuid PRIMARY KEY, tenant_id uuid REFERENCES public.tenants, total_amount numeric, payment_status text);
INSERT INTO public.tenants(id, slug) VALUES ('${T}', 'loja'), ('${T2}', 'outra');
INSERT INTO public.tenant_users(tenant_id, user_id, role_id) VALUES ('${T}', '${OWNER}', 'OWNER'), ('${T}', '${MANAGER}', 'MANAGER'), ('${T}', '${CASHIER}', 'CASHIER'), ('${T2}', '${STRANGER}', 'OWNER');
INSERT INTO public.categories VALUES ('${CAT}', '${T}', 'Bebidas'), ('${CAT2}', '${T2}', 'Outra');
INSERT INTO public.products VALUES ('${P1}', '${T}', '${CAT}', 'Cerveja Lata 350ml', 6), ('${P2}', '${T}', '${CAT}', 'Refrigerante 2L', 12), ('${POTHER}', '${T2}', '${CAT2}', 'X', 1);
INSERT INTO public.orders VALUES ('${ORDER}', '${T}', 18, 'PAID');
`);

await ok('M1 aplica', M1); await ok('M2 aplica', M2);
await ok('M1 reaplica (idempotente)', M1); await ok('M2 reaplica (idempotente)', M2);

const def = (await db.query(`SELECT pg_get_constraintdef(oid) d FROM pg_constraint WHERE conname='tenant_modules_module_key_check'`)).rows[0].d;
eq('constraint contém nota_fiscal', def.includes("'nota_fiscal'"), true);
eq('constraint preserva chaves existentes (inclusive de outra frente)', ['delivery', 'store_presentation', 'minhas_ferramentas_x'].every(k => def.includes(`'${k}'`)), true);
await ok('dono liga a ferramenta pela RPC existente', `SELECT public.set_tenant_module($1, 'nota_fiscal', true)`, [T], OWNER);
await err('gerente não liga ferramenta', `SELECT public.set_tenant_module($1, 'nota_fiscal', true)`, [T], MANAGER, 'MODULE_OWNER_REQUIRED');

// Passo a passo
await err('gerente não salva configuração fiscal', `SELECT public.save_fiscal_settings($1, '{"current_step":2}')`, [T], MANAGER, 'FISCAL_OWNER_REQUIRED');
await err('dono de outra loja não salva', `SELECT public.save_fiscal_settings($1, '{"current_step":2}')`, [T], STRANGER, 'FISCAL_OWNER_REQUIRED');
await err('aviso legal obrigatório na primeira resposta', `SELECT public.save_fiscal_settings($1, '{"needs_invoice":"yes"}')`, [T], OWNER, 'FISCAL_LEGAL_NOTICE_REQUIRED');
const optOut = await ok('loja que não precisa de nota sai sem aceitar aviso', `SELECT public.save_fiscal_settings($1, '{"needs_invoice":"no","current_step":1}') r`, [T], OWNER);
eq('opt-out salvo sem aviso', [optOut?.rows[0].r.needs_invoice, optOut?.rows[0].r.legal_notice_accepted_at], ['no', null]);
await err('campo desconhecido recusado', `SELECT public.save_fiscal_settings($1, '{"focus_prod_connected_at":"2026-01-01"}')`, [T], OWNER, 'FISCAL_INVALID_FIELD');
const saved = await ok('dono responde passo 1 com aviso', `SELECT public.save_fiscal_settings($1, '{"needs_invoice":"yes","accept_legal_notice":true,"business_kind":"simples","current_step":2}') r`, [T], OWNER);
eq('aviso registrado com data', !!saved?.rows[0].r.legal_notice_accepted_at, true);
await ok('dados da empresa (máscara removida)', `SELECT public.save_fiscal_settings($1, '{"cnpj":"12.345.678/0001-95","inscricao_estadual":"110.042.490.114","regime_tributario":1}')`, [T], OWNER);
const s1 = (await db.query(`SELECT cnpj, inscricao_estadual FROM public.tenant_fiscal_settings WHERE tenant_id=$1`, [T])).rows[0];
eq('CNPJ/IE só dígitos', s1, { cnpj: '12345678000195', inscricao_estadual: '110042490114' });
await err('CNPJ inválido recusado', `SELECT public.save_fiscal_settings($1, '{"cnpj":"123"}')`, [T], OWNER);
await err('ligar no caixa sem nota de teste', `SELECT public.save_fiscal_settings($1, '{"live_enabled":true}')`, [T], OWNER, 'FISCAL_TEST_REQUIRED');
await err('produção sem token de produção', `SELECT public.save_fiscal_settings($1, '{"environment":"producao"}')`, [T], OWNER, 'FISCAL_PROD_TOKEN_REQUIRED');

// RLS / segredos
eq('caixa não lê a configuração completa', (await as(CASHIER, () => db.query(`SELECT * FROM public.tenant_fiscal_settings`))).rows.length, 0);
eq('gerente lê a configuração', (await as(MANAGER, () => db.query(`SELECT * FROM public.tenant_fiscal_settings`))).rows.length, 1);
await err('navegador não lê tabela de tokens', `SELECT * FROM private.tenant_fiscal_credentials`, [], OWNER);
await err('navegador não chama fiscal_get_credential', `SELECT public.fiscal_get_credential($1, 'homologacao')`, [T], OWNER);
await err('navegador não grava token', `SELECT public.fiscal_put_credential($1, 'homologacao', repeat('x', 30), 'abcd')`, [T], OWNER);
await err('service_role não lê a tabela direto', `SELECT * FROM private.tenant_fiscal_credentials`, [], null);
await ok('service_role grava token cifrado', `SELECT public.fiscal_put_credential($1, 'homologacao', repeat('c', 40), 'Ab12')`, [T], null);
await ok('service_role grava token produção', `SELECT public.fiscal_put_credential($1, 'producao', repeat('d', 40), 'Zz99')`, [T], null);
eq('service_role lê o texto cifrado', (await as(null, () => db.query(`SELECT public.fiscal_get_credential($1, 'homologacao') c`, [T]))).rows[0].c, 'c'.repeat(40));
const hints = (await db.query(`SELECT focus_homolog_hint h, focus_prod_hint p, focus_homolog_connected_at IS NOT NULL c FROM public.tenant_fiscal_settings WHERE tenant_id=$1`, [T])).rows[0];
eq('só os 4 últimos caracteres visíveis', hints, { h: 'Ab12', p: 'Zz99', c: true });
eq('vault ausente → NULL', (await as(null, () => db.query(`SELECT public.fiscal_vault_key() k`))).rows[0].k, null);

// Produtos
await ok('gerente salva dados fiscais do produto', `SELECT public.save_product_fiscal($1, $2::jsonb)`, [T, JSON.stringify([{ product_id: P1, ncm: '2203.00.00', cfop: '5102', icms_cst: '102', origem: '0', unidade: 'un' }])], MANAGER);
eq('NCM normalizado e unidade em maiúsculas', (await db.query(`SELECT ncm, unidade FROM public.product_fiscal_data WHERE product_id=$1`, [P1])).rows[0], { ncm: '22030000', unidade: 'UN' });
await err('caixa não edita dados fiscais', `SELECT public.save_product_fiscal($1, $2::jsonb)`, [T, JSON.stringify([{ product_id: P1, ncm: '22030000' }])], CASHIER, 'FISCAL_FORBIDDEN');
await err('NCM inválido recusado', `SELECT public.save_product_fiscal($1, $2::jsonb)`, [T, JSON.stringify([{ product_id: P1, ncm: '2203' }])], OWNER);
await err('produto de outra loja recusado', `SELECT public.save_product_fiscal($1, $2::jsonb)`, [T, JSON.stringify([{ product_id: POTHER, ncm: '22030000' }])], OWNER, 'FISCAL_PRODUCT_NOT_FOUND');
const applied = await ok('modelo aplicado à categoria (só campos vazios)', `SELECT public.apply_fiscal_template($1, $2, 'bebidas_frias', $3::jsonb, false) n`, [T, CAT, JSON.stringify({ ncm: '22021000', cest: '0300700', cfop: '5405', icms_cst: '500', origem: '0', unidade: 'UN', pis_cst: '04', cofins_cst: '04' })], OWNER);
eq('2 produtos atingidos', applied?.rows[0].n, 2);
const rows = (await db.query(`SELECT product_id, ncm, cfop, cest FROM public.product_fiscal_data ORDER BY product_id`)).rows;
eq('P1 mantém NCM/CFOP próprios e ganha CEST', [rows[0].ncm, rows[0].cfop, rows[0].cest], ['22030000', '5102', '0300700']);
eq('P2 recebe o modelo', [rows[1].ncm, rows[1].cfop], ['22021000', '5405']);
await ok('modelo com sobrescrever', `SELECT public.apply_fiscal_template($1, $2, 'bebidas_frias', '{"cfop":"5405"}'::jsonb, true)`, [T, CAT], OWNER);
eq('P1 sobrescrito', (await db.query(`SELECT cfop, ncm FROM public.product_fiscal_data WHERE product_id=$1`, [P1])).rows[0], { cfop: '5405', ncm: '22030000' });
await err('categoria de outra loja recusada', `SELECT public.apply_fiscal_template($1, $2, 'x', '{}'::jsonb)`, [T, CAT2], OWNER, 'FISCAL_CATEGORY_NOT_FOUND');

// Contador (stub)
await ok('dono convida contador', `SELECT public.invite_fiscal_accountant($1, 'Contador@Escritorio.com.br', 'Ana')`, [T], OWNER);
await ok('convite repetido não duplica', `SELECT public.invite_fiscal_accountant($1, 'contador@escritorio.com.br')`, [T], OWNER);
eq('1 convite pendente', (await db.query(`SELECT count(*)::int n FROM public.fiscal_accountant_invites`)).rows[0].n, 1);
await err('gerente não convida', `SELECT public.invite_fiscal_accountant($1, 'a@b.co')`, [T], MANAGER, 'FISCAL_OWNER_REQUIRED');

// Notas e fila
const posState = await ok('caixa lê estado do caixa', `SELECT public.get_fiscal_pos_state($1) s`, [T], CASHIER);
eq('estado do caixa', posState?.rows[0].s, { live: false, queued: 0, ask_cpf: 'always', auto_emit: true, environment: 'homologacao', module_enabled: true });
await err('outra loja não lê estado do caixa', `SELECT public.get_fiscal_pos_state($1)`, [T], STRANGER, 'FISCAL_FORBIDDEN');
await ok('service_role cria nota pendente', `INSERT INTO public.order_fiscal_documents(tenant_id, order_id, environment, ref, status, total) VALUES ($1, $2, 'homologacao', 'dc-abc123', 'pending', 18)`, [T, ORDER], null);
await err('segunda nota ativa para o mesmo pedido bloqueada', `INSERT INTO public.order_fiscal_documents(tenant_id, order_id, environment, ref, status) VALUES ($1, $2, 'homologacao', 'dc-abc124', 'pending')`, [T, ORDER], null, 'order_fiscal_documents_one_active');
await err('navegador não grava nota', `INSERT INTO public.order_fiscal_documents(tenant_id, order_id, environment, ref) VALUES ($1, $2, 'homologacao', 'dc-zzz999')`, [T, ORDER], OWNER);
await ok('nota vai para a fila', `UPDATE public.order_fiscal_documents SET status='queued', next_attempt_at=now() - interval '1 second' WHERE ref='dc-abc123'`, [], null);
eq('caixa vê a nota da loja', (await as(CASHIER, () => db.query(`SELECT ref FROM public.order_fiscal_documents`))).rows.length, 1);
eq('outra loja não vê', (await as(STRANGER, () => db.query(`SELECT ref FROM public.order_fiscal_documents`))).rows.length, 0);
eq('fila reserva 1', (await as(null, () => db.query(`SELECT ref FROM public.fiscal_claim_queue($1, 10)`, [T]))).rows.map(r => r.ref), ['dc-abc123']);
eq('reserva não repete enquanto ativa', (await as(null, () => db.query(`SELECT ref FROM public.fiscal_claim_queue(NULL, 10)`))).rows.length, 0);
await err('navegador não reserva fila', `SELECT * FROM public.fiscal_claim_queue(NULL, 10)`, [], OWNER);
await ok('nota rejeitada libera nova tentativa', `UPDATE public.order_fiscal_documents SET status='rejected' WHERE ref='dc-abc123'`, [], null);
await ok('nova nota após rejeição', `INSERT INTO public.order_fiscal_documents(tenant_id, order_id, environment, ref, status) VALUES ($1, $2, 'homologacao', 'dc-abc125', 'authorized')`, [T, ORDER], null);
await ok('remover token de produção volta para homologação', `SELECT public.fiscal_delete_credential($1, 'producao')`, [T], null);
eq('sem token de produção', (await db.query(`SELECT focus_prod_hint, environment FROM public.tenant_fiscal_settings WHERE tenant_id=$1`, [T])).rows[0], { focus_prod_hint: null, environment: 'homologacao' });

// Rollback
await err('rollback do núcleo antes do de notas é recusado', R1, [], undefined, 'reverta primeiro');
await ok('rollback de notas (homologação apenas)', R2);
await err('rollback do núcleo recusa com loja usando', R1, [], undefined, 'há lojas usando');
await db.exec(`DELETE FROM public.tenant_modules WHERE module_key='nota_fiscal'; DELETE FROM private.tenant_fiscal_credentials;`);
await ok('rollback do núcleo', R1);
const def2 = (await db.query(`SELECT pg_get_constraintdef(oid) d FROM pg_constraint WHERE conname='tenant_modules_module_key_check'`)).rows[0].d;
eq('constraint sem nota_fiscal após rollback', def2.includes('nota_fiscal'), false);
eq('constraint mantém chaves após rollback', def2.includes('minhas_ferramentas_x'), true);
const fn = (await db.query(`SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) d`)).rows[0].d;
eq('set_tenant_module restaurada', fn.includes('nota_fiscal'), false);
await ok('reaplica M1 após rollback', M1); await ok('reaplica M2 após rollback', M2);

console.log(failed ? `\n${failed} FALHA(S)` : '\nTODOS OS TESTES PASSARAM');
process.exit(failed ? 1 : 0);
