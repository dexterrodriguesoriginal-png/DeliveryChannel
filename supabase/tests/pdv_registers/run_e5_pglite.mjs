// PDV v2 — E5 (20261208000300): sessão de caixa e movimentos. Base fiel ao Supabase (ver bootstrap.mjs):
// caixas criados pelo caminho real da E1/E1b (tíquete + ordem do GoTrue + staff_provision) e auth.uid() pelo JWT.
import { createDb, IDS, read, strip } from './bootstrap.mjs';

const E4 = strip(read('supabase/migrations/20261208000200_pdv_e4_registers_devices.sql'));
const E4_DOWN = strip(read('supabase/rollback/20261208000200_pdv_e4_registers_devices_down.sql'));
const UP = strip(read('supabase/migrations/20261208000300_pdv_e5_cash_sessions.sql'));
const DOWN = strip(read('supabase/rollback/20261208000300_pdv_e5_cash_sessions_down.sql'));
const { db, ok, q, as, expectErr, done } = await createDb();
const { T, O, OWNER, MANAGER, OTHER_OWNER, CASHIER, CASHIER2, KITCHEN, SUSPENDED, STAFF_MANAGER, OTHER_CASHIER } = IDS;
const one = async (p) => (await p).rows[0];

await expectErr('E5 sem E4 falha fechada', () => db.exec(UP), /PDV E5 PRE/);
await db.exec('ROLLBACK').catch(() => {});
await db.exec(E4);
const fnHash = async () => (await q(`SELECT md5(string_agg(pg_get_functiondef(p.oid),'|' ORDER BY p.oid::regprocedure::text)) h, count(*)::int n
  FROM pg_proc p WHERE p.pronamespace='public'::regnamespace`)).rows[0];
const ordersCols = async () => (await q(`SELECT string_agg(column_name, ',' ORDER BY ordinal_position) c FROM information_schema.columns WHERE table_schema='public' AND table_name='orders'`)).rows[0].c;
const BEFORE = await fnHash(); const COLS_BEFORE = await ordersCols();
await q(`INSERT INTO public.orders(tenant_id, order_number, total_amount) VALUES ($1, 1, 10), ($1, 2, 20)`, [T]);
await db.exec(UP);
ok('E5 aplica por cima da E4', true);
{
  const after = (await q(`SELECT md5(string_agg(pg_get_functiondef(p.oid),'|' ORDER BY p.oid::regprocedure::text)) h FROM pg_proc p
    WHERE p.pronamespace='public'::regnamespace AND p.proname NOT IN ('_pdv_cash_movements_immutable','_pdv_can_view_cash','_pdv_cash_session_json','_pdv_operator_name','pdv_open_cash_session','pdv_my_cash_session','pdv_list_cash_sessions')`)).rows[0].h;
  ok('E5 não altera nenhuma função existente (inclusive as da E4)', after === BEFORE.h);
}
ok('pedidos antigos ficam com as colunas novas nulas', (await one(q(`SELECT count(*)::int n FROM public.orders WHERE operator_id IS NULL AND register_id IS NULL AND cash_session_id IS NULL AND pdv_device_id IS NULL`))).n === 2);
ok('FKs novas em orders validadas', (await one(q(`SELECT bool_and(convalidated) v, count(*)::int n FROM pg_constraint WHERE conrelid='public.orders'::regclass AND conname LIKE 'orders_pdv_%'`))).n === 3);

// ---------- preparação: caixas e aparelhos (E4) ----------
const save = (uid, number, name, tenant = T) => as('authenticated', uid, () => q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [tenant, number, name])).then(r => r.rows[0].id);
const R1 = await save(OWNER, 1, 'Caixa 1'); const R2 = await save(OWNER, 2, 'Caixa 2'); const R3 = await save(OWNER, 3, 'Caixa 3');
const RO = await save(OTHER_OWNER, 1, 'Caixa da Outra', O);
let ipN = 1;
const pair = async (uid, reg, kind = 'POS', tenant = T) => {
  const c = (await one(as('authenticated', uid, () => q(`SELECT public.pdv_create_pairing_code($1,$2,$3,NULL) c`, [tenant, kind, reg])))).c;
  const r = (await one(as('anon', null, () => q(`SELECT public.pdv_redeem_pairing_code($1,NULL,NULL) r`, [c.code]), `198.51.100.${ipN++}`))).r;
  if (!r.ok) throw new Error('pareamento falhou ' + JSON.stringify(r));
  return r;
};
const P1 = await pair(OWNER, R1); const P2 = await pair(OWNER, R2); const PFREE = await pair(OWNER, null);
const PDISPLAY = await pair(OWNER, R3, 'CUSTOMER_DISPLAY'); const PO = await pair(OTHER_OWNER, RO, 'POS', O);
const open = (uid, token, amount, reg = null) => as('authenticated', uid, () => q(`SELECT public.pdv_open_cash_session($1,$2,$3) s`, [token, amount, reg])).then(r => r.rows[0].s);
const mine = (uid, token) => as('authenticated', uid, () => q(`SELECT public.pdv_my_cash_session($1) s`, [token])).then(r => r.rows[0].s);

// ---------- abrir caixa ----------
let m = await mine(CASHIER, P1.device_token);
ok('antes de abrir: sem sessão, pode abrir, caixa livre', m.session === null && m.can_open === true && m.register_busy_by === null);
const S1 = await open(CASHIER, P1.device_token, 150.5);
ok('caixa (funcionário da E1) abre o caixa do aparelho com fundo de troco', S1.status === 'OPEN' && S1.register.id === R1 && Number(S1.opening_float) === 150.5 && S1.operator_name === 'Caixa Bia' && S1.movements === 1);
let mv = await one(q(`SELECT kind, method, amount::text a, created_by FROM public.pdv_cash_movements WHERE session_id=$1`, [S1.id]));
ok('abertura grava movimento OPENING em dinheiro com o fundo', mv.kind === 'OPENING' && mv.method === 'CASH' && mv.a === '150.50' && mv.created_by === CASHIER);
m = await mine(CASHIER, P1.device_token);
ok('pdv_my_cash_session devolve a sessão aberta do operador', m.session?.id === S1.id);
// Duplicidades.
await expectErr('mesmo operador não abre segundo caixa (em outro aparelho/caixa)', () => open(CASHIER, P2.device_token, 0), /CASH_SESSION_ALREADY_OPEN: você já tem o caixa 1/);
await expectErr('outro operador não abre um caixa já aberto', () => open(CASHIER2, P1.device_token, 0), /REGISTER_BUSY: este caixa já está aberto por Caixa Bia/);
m = await mine(CASHIER2, P1.device_token);
ok('quem chega no caixa ocupado vê só o nome de quem abriu', m.session === null && m.register_busy_by === 'Caixa Bia' && !JSON.stringify(m).includes('150'));
await expectErr('índice único parcial barra 2ª sessão aberta do mesmo operador mesmo por fora da RPC', () =>
  q(`INSERT INTO public.pdv_cash_sessions(tenant_id, register_id, operator_id, opening_float) VALUES ($1,$2,$3,0)`, [T, R2, CASHIER]), /duplicate key|unique/);
await expectErr('índice único parcial barra 2ª sessão aberta no mesmo caixa mesmo por fora da RPC', () =>
  q(`INSERT INTO public.pdv_cash_sessions(tenant_id, register_id, operator_id, opening_float) VALUES ($1,$2,$3,0)`, [T, R1, CASHIER2]), /duplicate key|unique/);
// Aparelho sem caixa fixo: escolhe o caixa.
m = await mine(CASHIER2, PFREE.device_token);
ok('aparelho sem caixa fixo recebe os caixas ativos com ocupado sim/não (sem valores)', JSON.stringify(m.registers?.map(r => [r.number, r.busy])) === JSON.stringify([[1, true], [2, false], [3, false]]) && !JSON.stringify(m).includes('150'));
ok('aparelho com caixa fixo não recebe lista de caixas', (await mine(CASHIER, P1.device_token)).registers === null);
await expectErr('aparelho sem caixa fixo exige escolher o caixa', () => open(CASHIER2, PFREE.device_token, 0), /REGISTER_REQUIRED/);
await expectErr('aparelho sem caixa fixo não abre caixa já ocupado', () => open(CASHIER2, PFREE.device_token, 0, R1), /REGISTER_BUSY/);
const S2 = await open(CASHIER2, PFREE.device_token, 0, R2);
ok('aparelho sem caixa fixo abre no caixa escolhido (fundo zero permitido)', S2.register.id === R2 && Number(S2.opening_float) === 0);
await expectErr('aparelho fixo no caixa 1 não abre o caixa 3', () => open(OWNER, P1.device_token, 0, R3), /REGISTER_MISMATCH/);
// Permissões.
await expectErr('cozinha não abre caixa', () => open(KITCHEN, P2.device_token, 0), /FORBIDDEN/);
await expectErr('funcionário suspenso não abre caixa', () => open(SUSPENDED, P2.device_token, 0), /FORBIDDEN/);
await expectErr('gerente sem manage_cashier (padrão) não abre caixa', () => open(STAFF_MANAGER, PFREE.device_token, 0, R3), /FORBIDDEN/);
await expectErr('caixa de outra loja não abre caixa neste aparelho', () => open(OTHER_CASHIER, P2.device_token, 0), /FORBIDDEN/);
await expectErr('sem login não abre caixa', () => as('anon', null, () => q(`SELECT public.pdv_open_cash_session($1,0,NULL)`, [P2.device_token])), /permission denied/);
await expectErr('authenticated sem sub (JWT sem usuário) não abre', () => as('authenticated', null, () => q(`SELECT public.pdv_open_cash_session($1,0,NULL)`, [P2.device_token])), /UNAUTHENTICATED/);
await expectErr('tela do cliente não abre caixa', () => open(CASHIER2, PDISPLAY.device_token, 0), /DEVICE_NOT_PAIRED/);
await expectErr('token inventado não abre caixa', () => open(OWNER, 'a'.repeat(64), 0), /DEVICE_NOT_PAIRED/);
await expectErr('fundo negativo é recusado', () => open(OWNER, PFREE.device_token, -1, R3), /INVALID_INPUT/);
await expectErr('fundo com 3 casas é recusado', () => open(OWNER, PFREE.device_token, 1.005, R3), /INVALID_INPUT/);
await expectErr('fundo acima do limite é recusado', () => open(OWNER, PFREE.device_token, 100000.01, R3), /INVALID_INPUT/);
// Gerente com manage_cashier ligado pelo dono passa a abrir.
await q(`INSERT INTO public.store_role_permissions(tenant_id, role, permission, enabled) VALUES ($1,'MANAGER','manage_cashier',true)`, [T]);
const S3 = await open(STAFF_MANAGER, PFREE.device_token, 50, R3);
ok('gerente com manage_cashier ligado abre caixa', S3.status === 'OPEN');
// Revogado / desligado.
const P4 = await pair(OWNER, null);
await as('authenticated', OWNER, () => q(`SELECT public.pdv_revoke_device($1)`, [P4.device_id]));
await expectErr('aparelho revogado não abre caixa', () => open(OWNER, P4.device_token, 0, R3), /DEVICE_NOT_PAIRED/);
await q(`UPDATE public.tenant_modules SET config='{}' WHERE tenant_id=$1`, [T]);
await expectErr('pdv_v2 desligado não abre caixa', () => open(OWNER, P2.device_token, 0), /PDV_V2_DISABLED/);
await q(`UPDATE public.tenant_modules SET config='{"pdv_v2":true}' WHERE tenant_id=$1`, [T]);
// Caixa desativado.
await as('authenticated', OWNER, () => q(`SELECT public.pdv_save_register($1,$2,4,'Caixa 4',false)`, [T, null]));
const R4 = (await one(q(`SELECT id FROM public.pdv_registers WHERE tenant_id=$1 AND number=4`, [T]))).id;
await expectErr('caixa desativado não abre', () => open(OWNER, PFREE.device_token, 0, R4), /NOT_FOUND/);
await expectErr('caixa de outra loja não abre neste aparelho', () => open(OWNER, PFREE.device_token, 0, RO), /NOT_FOUND/);
// Outra loja independente: mesmo número de caixa, operador próprio.
const SO = await open(OTHER_CASHIER, PO.device_token, 10);
ok('caixa da outra loja abre a própria sessão', SO.tenant_id === O);

// ---------- movimentos só-anexar ----------
await expectErr('UPDATE em movimento é recusado (até para o dono do banco)', () => q(`UPDATE public.pdv_cash_movements SET amount = 1 WHERE session_id=$1`, [S1.id]), /CASH_MOVEMENT_IMMUTABLE/);
await expectErr('DELETE em movimento é recusado', () => q(`DELETE FROM public.pdv_cash_movements WHERE session_id=$1`, [S1.id]), /CASH_MOVEMENT_IMMUTABLE/);
await expectErr('TRUNCATE em movimentos é recusado', () => q(`TRUNCATE public.pdv_cash_movements`), /CASH_MOVEMENT_IMMUTABLE/);
await expectErr('segundo OPENING na mesma sessão é recusado', () => q(`INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, amount, created_by) VALUES ($1,$2,'OPENING',1,$3)`, [T, S1.id, CASHIER]), /duplicate|unique/);
await expectErr('venda com valor negativo é recusada', () => q(`INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, amount, created_by) VALUES ($1,$2,'SALE',-5,$3)`, [T, S1.id, CASHIER]), /check/);
await expectErr('movimento apontando sessão de outra loja é recusado', () => q(`INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, amount, created_by) VALUES ($1,$2,'SALE',5,$3)`, [T, SO.id, CASHIER]), /foreign key/);
await expectErr('authenticated não escreve movimento direto', () => as('authenticated', CASHIER, () => q(`INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, amount, created_by) VALUES ($1,$2,'SALE',5,$3)`, [T, S1.id, CASHIER])), /permission denied/);
await expectErr('authenticated não altera sessão direto', () => as('authenticated', OWNER, () => q(`UPDATE public.pdv_cash_sessions SET opening_float = 0`)), /permission denied/);
await expectErr('authenticated não abre sessão direto', () => as('authenticated', CASHIER2, () => q(`INSERT INTO public.pdv_cash_sessions(tenant_id, register_id, operator_id, opening_float) VALUES ($1,$2,$3,0)`, [T, R3, CASHIER2])), /permission denied/);

// ---------- RLS de leitura ----------
const seen = (uid, table = 'pdv_cash_sessions') => as('authenticated', uid, () => q(`SELECT id, tenant_id FROM public.${table}`)).then(r => r.rows);
let rows = await seen(CASHIER);
ok('operador lê só a própria sessão', rows.length === 1 && rows[0].id === S1.id);
rows = await seen(CASHIER, 'pdv_cash_movements');
ok('operador lê só os próprios movimentos', rows.length === 1);
rows = await seen(OWNER);
ok('dono lê todas as sessões da loja (e só da loja)', rows.length === 3 && rows.every(r => r.tenant_id === T));
rows = await seen(MANAGER, 'pdv_cash_movements');
ok('gerente lê todos os movimentos da loja', rows.length === 3);
rows = await seen(OTHER_OWNER);
ok('dono de outra loja não vê sessões daqui', rows.length === 1 && rows[0].id === SO.id);
rows = await seen(KITCHEN);
ok('cozinha não vê sessões', rows.length === 0);
await expectErr('anon não lê sessões', () => as('anon', null, () => q(`SELECT * FROM public.pdv_cash_sessions`)), /permission denied/);
// Operador suspenso depois de abrir deixa de ler a própria sessão.
await as('service_role', null, () => q(`SELECT public.staff_set_active($1,$2,$3,false)`, [T, CASHIER2, OWNER]));
rows = await seen(CASHIER2);
ok('operador suspenso deixa de ler a própria sessão', rows.length === 0);
await expectErr('operador suspenso não consulta a sessão pelo aparelho', () => mine(CASHIER2, PFREE.device_token), /FORBIDDEN/);

// ---------- painel ----------
let list = (await one(as('authenticated', MANAGER, () => q(`SELECT public.pdv_list_cash_sessions($1) l`, [T])))).l;
ok('painel lista os caixas abertos com operador e caixa', list.length === 3 && list.every(s => s.status === 'OPEN' && s.register?.number && s.operator_name));
await expectErr('caixa (funcionário) não lista caixas da loja', () => as('authenticated', CASHIER, () => q(`SELECT public.pdv_list_cash_sessions($1)`, [T])), /FORBIDDEN/);
await expectErr('situação inválida é recusada', () => as('authenticated', OWNER, () => q(`SELECT public.pdv_list_cash_sessions($1,'X')`, [T])), /INVALID_INPUT/);
// Pedido pode apontar a sessão (colunas novas).
await q(`UPDATE public.orders SET cash_session_id = $1, register_id = $2, operator_id = $3, pdv_device_id = $4 WHERE order_number = 1 AND tenant_id = $5`, [S1.id, R1, CASHIER, P1.device_id, T]);
await expectErr('pedido não aponta sessão inexistente', () => q(`UPDATE public.orders SET cash_session_id = gen_random_uuid() WHERE order_number = 2 AND tenant_id = $1`, [T]), /foreign key/);
// Privilégios.
for (const f of ['_pdv_cash_session_json(uuid)', '_pdv_operator_name(uuid,uuid)', '_pdv_cash_movements_immutable()']) {
  const g = await one(q(`SELECT has_function_privilege('anon','public.${f}','EXECUTE') a, has_function_privilege('authenticated','public.${f}','EXECUTE') b`));
  ok(`função interna ${f} fechada`, !g.a && !g.b);
}
const sd = await one(q(`SELECT bool_and(p.prosecdef) sd, bool_and(array_to_string(p.proconfig, ',') = 'search_path=""') sp, count(*)::int n FROM pg_proc p
  WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('_pdv_cash_movements_immutable','_pdv_can_view_cash','_pdv_cash_session_json','_pdv_operator_name','pdv_open_cash_session','pdv_my_cash_session','pdv_list_cash_sessions')`));
ok('7 funções E5: SECURITY DEFINER com search_path vazio', sd.sd && sd.sp && sd.n === 7, sd);

// ---------- rollback ----------
await expectErr('rollback recusa com sessões existentes (não apaga dado de caixa)', () => db.exec(DOWN), /rollback recusado/);
await db.exec('ROLLBACK').catch(() => {});
ok('rollback recusado não mudou nada', (await one(q(`SELECT count(*)::int n FROM public.pdv_cash_sessions`))).n === 4);
await expectErr('rollback da E4 recusa com E5 aplicada', () => db.exec(E4_DOWN), /reverta a E5/);
await db.exec('ROLLBACK').catch(() => {});
await expectErr('aplicar E5 duas vezes falha fechada', () => db.exec(UP), /PDV E5 PRE/);
await db.exec('ROLLBACK').catch(() => {});

// Em banco limpo (sem dados de caixa): apply → rollback → apply estável e byte a byte.
{
  const t = await createDb();
  await t.db.exec(E4);
  const h0 = (await t.q(`SELECT md5(string_agg(pg_get_functiondef(p.oid),'|' ORDER BY p.oid::regprocedure::text)) h FROM pg_proc p WHERE p.pronamespace='public'::regnamespace`)).rows[0].h;
  const c0 = (await t.q(`SELECT string_agg(column_name, ',' ORDER BY ordinal_position) c FROM information_schema.columns WHERE table_schema='public' AND table_name='orders'`)).rows[0].c;
  await t.db.exec(UP); await t.db.exec(DOWN);
  const h1 = (await t.q(`SELECT md5(string_agg(pg_get_functiondef(p.oid),'|' ORDER BY p.oid::regprocedure::text)) h FROM pg_proc p WHERE p.pronamespace='public'::regnamespace`)).rows[0].h;
  const c1 = (await t.q(`SELECT string_agg(column_name, ',' ORDER BY ordinal_position) c FROM information_schema.columns WHERE table_schema='public' AND table_name='orders'`)).rows[0].c;
  ok('rollback devolve funções e colunas de orders byte a byte', h0 === h1 && c0 === c1 && c0 === COLS_BEFORE);
  await t.db.exec(UP); await t.db.exec(DOWN); await t.db.exec(UP);
  ok('apply → rollback → apply → rollback → apply estável', (await t.q(`SELECT count(*)::int n FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_open_cash_session','pdv_my_cash_session','pdv_list_cash_sessions')`)).rows[0].n === 3);
  await t.db.exec(DOWN); await t.db.exec(E4_DOWN);
  ok('rollback E5 + E4 deixa o banco sem objetos do PDV', (await t.q(`SELECT count(*)::int n FROM pg_class WHERE relnamespace='public'::regnamespace AND relname LIKE 'pdv\\_%'`)).rows[0].n === 0);
}
done();
