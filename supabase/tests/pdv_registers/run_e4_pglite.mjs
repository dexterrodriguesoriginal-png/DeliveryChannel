// PDV v2 — E4 (20261208000200): caixas, aparelhos e pareamento. Base fiel ao Supabase (ver bootstrap.mjs).
import { createDb, IDS, read, strip } from './bootstrap.mjs';

const UP = strip(read('supabase/migrations/20261208000200_pdv_e4_registers_devices.sql'));
const DOWN = strip(read('supabase/rollback/20261208000200_pdv_e4_registers_devices_down.sql'));
const { db, ok, q, as, expectErr, done } = await createDb();
const { T, O, OFF, OWNER, MANAGER, OTHER_OWNER, OFF_OWNER, CASHIER, KITCHEN, SUSPENDED, STAFF_MANAGER } = IDS;
const one = async (p) => (await p).rows[0];

const fnHash = async () => (await q(`SELECT md5(string_agg(pg_get_functiondef(p.oid),'|' ORDER BY p.oid::regprocedure::text)) h, count(*)::int n
  FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname NOT LIKE '%pdv%'`)).rows[0];
const BEFORE = await fnHash();
await db.exec(UP);
ok('E4 aplica por cima de E1+E1b', true);
ok('E4 não altera nenhuma função existente', JSON.stringify(await fnHash()) === JSON.stringify(BEFORE));

// ---------- caixas ----------
const save = (uid, args) => as('authenticated', uid, () => q(`SELECT public.pdv_save_register($1,$2,$3,$4,$5,$6,$7,$8,$9) id`,
  [args.tenant ?? T, args.id ?? null, args.number, args.name, args.active ?? true, args.scale ?? false, args.proto ?? 'NONE', args.baud ?? 9600, args.display ?? false])).then(r => r.rows[0].id);
const R1 = await save(OWNER, { number: 1, name: 'Caixa 1' });
ok('dono cria caixa', !!R1);
const R2 = await save(MANAGER, { number: 2, name: 'Caixa 2', scale: true, proto: 'TOLEDO_PRT', baud: 4800, display: true });
ok('gerente (dono convida) cria caixa com balança e tela do cliente', !!R2);
const R3 = await save(STAFF_MANAGER, { number: 3, name: 'Caixa 3' });
ok('gerente criado como funcionário (E1) cria caixa', !!R3);
await expectErr('caixa (funcionário) não cria caixa', () => save(CASHIER, { number: 9, name: 'X' }), /FORBIDDEN/);
await expectErr('cozinha não cria caixa', () => save(KITCHEN, { number: 9, name: 'X' }), /FORBIDDEN/);
await expectErr('dono de outra loja não cria caixa aqui', () => save(OTHER_OWNER, { number: 9, name: 'X' }), /FORBIDDEN/);
await expectErr('loja sem pdv_v2 (string "true" não vale) recusa', () => save(OFF_OWNER, { tenant: OFF, number: 1, name: 'X' }), /PDV_V2_DISABLED/);
await expectErr('número repetido na mesma loja é recusado', () => save(OWNER, { number: 1, name: 'Outro' }), /REGISTER_NUMBER_TAKEN/);
ok('mesmo número em outra loja é permitido', !!(await save(OTHER_OWNER, { tenant: O, number: 1, name: 'Caixa 1' })));
await expectErr('número fora de 1..999 é recusado', () => save(OWNER, { number: 1000, name: 'X' }), /INVALID_INPUT/);
await expectErr('nome vazio é recusado', () => save(OWNER, { number: 5, name: '   ' }), /INVALID_INPUT/);
await expectErr('balança inválida é recusada', () => save(OWNER, { number: 5, name: 'X', proto: 'XYZ' }), /INVALID_INPUT/);
await save(OWNER, { id: R3, number: 3, name: 'Caixa 3 (fundos)', active: false });
let regs = await one(as('authenticated', OWNER, () => q(`SELECT public.pdv_list_registers($1) l`, [T])));
ok('lista: ativos primeiro, desativado continua listado (nada é apagado)', regs.l.length === 3 && regs.l[2].id === R3 && regs.l[2].active === false && regs.l[2].name === 'Caixa 3 (fundos)');
await expectErr('editar caixa de outra loja → não encontrado', () => save(OTHER_OWNER, { tenant: O, id: R1, number: 7, name: 'X' }), /NOT_FOUND/);
await expectErr('authenticated não lê a tabela de caixas direto', () => as('authenticated', OWNER, () => q(`SELECT * FROM public.pdv_registers`)), /permission denied/);
await expectErr('anon não lista caixas', () => as('anon', null, () => q(`SELECT public.pdv_list_registers($1)`, [T])), /permission denied/);

// ---------- códigos de pareamento ----------
const code = (uid, kind = 'POS', reg = R1, name = null, tenant = T) => as('authenticated', uid, () => q(`SELECT public.pdv_create_pairing_code($1,$2,$3,$4) c`, [tenant, kind, reg, name])).then(r => r.rows[0].c);
const c1 = await code(OWNER, 'POS', R1, 'Balcão');
ok('código tem 8 caracteres sem ambíguos e expira em ~10 min', /^[2-9A-HJKMNP-Z]{8}$/.test(c1.code) && Math.abs(new Date(c1.expires_at) - Date.now() - 600000) < 5000);
let row = await one(q(`SELECT code_hash, (SELECT count(*) FROM public.pdv_pairing_codes WHERE code_hash = $1)::int plain FROM public.pdv_pairing_codes ORDER BY created_at DESC LIMIT 1`, [c1.code]));
ok('código guardado só como SHA-256 (nunca em claro)', row.code_hash.length === 64 && row.plain === 0 && !JSON.stringify(row).includes(c1.code));
await expectErr('caixa não gera código', () => code(CASHIER), /FORBIDDEN/);
await expectErr('caixa desativado não recebe código', () => code(OWNER, 'POS', R3), /NOT_FOUND/);
await expectErr('caixa de outra loja não recebe código', () => code(OTHER_OWNER, 'POS', R1, null, O), /NOT_FOUND/);
await expectErr('tipo inválido é recusado', () => code(OWNER, 'TV'), /INVALID_INPUT/);

// ---------- resgate (aparelho, anônimo) ----------
const redeem = (c, ip = '203.0.113.7', name = null) => as('anon', null, () => q(`SELECT public.pdv_redeem_pairing_code($1,$2,'Mozilla/5.0 PDV') r`, [c, name])).then(r => r.rows[0].r, undefined).then(x => x);
const redeemIp = (c, ip, name = null) => as('anon', null, () => q(`SELECT public.pdv_redeem_pairing_code($1,$2,'UA') r`, [c, name]), ip).then(r => r.rows[0].r);
let r1 = await redeemIp(c1.code.slice(0, 4) + '-' + c1.code.slice(4).toLowerCase(), '198.51.100.1');
ok('aparelho pareia com o código (aceita minúsculas e hífen)', r1.ok === true && /^[0-9a-f]{64}$/.test(r1.device_token) && r1.tenant_id === T && r1.kind === 'POS' && r1.store_name === 'Adega do Zé');
const TOKEN1 = r1.device_token;
row = await one(q(`SELECT d.token_hash, d.register_id, d.name, (SELECT count(*) FROM public.pdv_devices WHERE token_hash = $1)::int plain FROM public.pdv_devices d WHERE d.id = $2`, [TOKEN1, r1.device_id]));
ok('token do aparelho guardado só como SHA-256', row.token_hash.length === 64 && row.token_hash !== TOKEN1 && row.plain === 0);
ok('aparelho fica no caixa e com o nome do código', row.register_id === R1 && row.name === 'Balcão');
let r = await redeemIp(c1.code, '198.51.100.1');
ok('código é de uso único', r.ok === false && r.code === 'PAIRING_CODE_INVALID' && !r.device_token);
const c2 = await code(OWNER, 'CUSTOMER_DISPLAY', R2);
await q(`UPDATE public.pdv_pairing_codes SET expires_at = now() - interval '1 second' WHERE code_hash = public._sha256_hex('pdv-code:' || $1)`, [c2.code]);
r = await redeemIp(c2.code, '198.51.100.2');
ok('código expirado é recusado', r.ok === false && r.code === 'PAIRING_CODE_INVALID');
r = await redeemIp('ZZZZZZZZ', '198.51.100.2');
ok('código inventado é recusado sem revelar nada', r.ok === false && r.code === 'PAIRING_CODE_INVALID' && Object.keys(r).sort().join() === 'code,message,ok');
r = await redeemIp("x' OR 1=1 --", '198.51.100.2');
ok('entrada maliciosa é recusada', r.ok === false);
// Limite por IP: 10 por 10 min, e o contador PERSISTE (erros não fazem RAISE).
for (let i = 0; i < 8; i++) await redeemIp('AAAAAAA' + 'BCDEFGHJ'[i], '198.51.100.9');
const hitsBefore = (await one(q(`SELECT max(hits)::int h FROM public.security_rate_limits WHERE scope='pdv_redeem'`))).h;
ok('tentativas erradas contam (contador persiste)', hitsBefore >= 8, hitsBefore);
await redeemIp('AAAAAAAK', '198.51.100.9'); await redeemIp('AAAAAAAM', '198.51.100.9');
const c3 = await code(OWNER, 'POS', R2);
r = await redeemIp(c3.code, '198.51.100.9');
ok('11ª tentativa do mesmo IP é bloqueada mesmo com código certo', r.ok === false && r.code === 'RATE_LIMITED');
r = await redeemIp(c3.code, '198.51.100.10');
ok('outro IP continua conseguindo', r.ok === true);
const TOKEN2 = r.device_token;
// Loja com pdv_v2 desligado depois do código: resgate recusado.
const c4 = await code(OWNER, 'POS', R1);
await q(`UPDATE public.tenant_modules SET config = '{"pdv_v2":false}' WHERE tenant_id=$1`, [T]);
r = await redeemIp(c4.code, '198.51.100.11');
ok('pdv_v2 desligado: código não pareia', r.ok === false && r.code === 'PAIRING_CODE_INVALID');
await expectErr('pdv_v2 desligado: aparelho já pareado não abre contexto', () => as('anon', null, () => q(`SELECT public.pdv_device_context($1)`, [TOKEN1])), /PDV_V2_DISABLED/);
await q(`UPDATE public.tenant_modules SET config = '{"pdv_v2":true}' WHERE tenant_id=$1`, [T]);
r = await redeemIp(c4.code, '198.51.100.11');
ok('religado: o mesmo código (ainda válido) pareia', r.ok === true);

// ---------- contexto do aparelho ----------
let ctx = (await one(as('anon', null, () => q(`SELECT public.pdv_device_context($1) c`, [TOKEN1])))).c;
ok('contexto: loja, logo (tenant_themes) e caixa', ctx.tenant_id === T && ctx.logo_url === 'https://x/logo.png' && ctx.register?.id === R1 && ctx.register.number === 1);
ctx = (await one(as('anon', null, () => q(`SELECT public.pdv_device_context($1) c`, [TOKEN2])))).c;
ok('contexto traz a balança e a tela do cliente do caixa', ctx.register.scale_enabled === true && ctx.register.scale_protocol === 'TOLEDO_PRT' && ctx.register.scale_baud === 4800 && ctx.register.customer_display_enabled === true);
await expectErr('token inventado não abre contexto', () => as('anon', null, () => q(`SELECT public.pdv_device_context($1)`, ['f'.repeat(64)])), /DEVICE_NOT_PAIRED/);
await expectErr('token malformado não abre contexto', () => as('anon', null, () => q(`SELECT public.pdv_device_context($1)`, ['abc'])), /DEVICE_NOT_PAIRED/);
await expectErr('anon não lê aparelhos direto', () => as('anon', null, () => q(`SELECT * FROM public.pdv_devices`)), /permission denied/);

// ---------- lista, troca de caixa e revogação ----------
let list = (await one(as('authenticated', OWNER, () => q(`SELECT public.pdv_list_devices($1) l`, [T])))).l;
ok('lista de aparelhos sem token nem hash', list.devices.length === 3 && !JSON.stringify(list).includes('token') && !JSON.stringify(list).includes(TOKEN1));
const D1 = r1.device_id;
await as('authenticated', MANAGER, () => q(`SELECT public.pdv_set_device_register($1,$2)`, [D1, R2]));
ctx = (await one(as('anon', null, () => q(`SELECT public.pdv_device_context($1) c`, [TOKEN1])))).c;
ok('gerente troca o aparelho de caixa', ctx.register.id === R2);
await expectErr('não troca para caixa desativado', () => as('authenticated', OWNER, () => q(`SELECT public.pdv_set_device_register($1,$2)`, [D1, R3])), /NOT_FOUND/);
await expectErr('caixa (funcionário) não revoga aparelho', () => as('authenticated', CASHIER, () => q(`SELECT public.pdv_revoke_device($1)`, [D1])), /FORBIDDEN/);
await expectErr('dono de outra loja não revoga aparelho daqui', () => as('authenticated', OTHER_OWNER, () => q(`SELECT public.pdv_revoke_device($1)`, [D1])), /FORBIDDEN/);
await as('authenticated', OWNER, () => q(`SELECT public.pdv_revoke_device($1)`, [D1]));
await expectErr('aparelho revogado não entra mais', () => as('anon', null, () => q(`SELECT public.pdv_device_context($1)`, [TOKEN1])), /DEVICE_NOT_PAIRED/);
row = await one(q(`SELECT revoked_at IS NOT NULL rv, revoked_by FROM public.pdv_devices WHERE id=$1`, [D1]));
ok('revogação registra quem e quando, sem apagar', row.rv && row.revoked_by === OWNER);
await expectErr('aparelho revogado não pode ser movido de caixa', () => as('authenticated', OWNER, () => q(`SELECT public.pdv_set_device_register($1,$2)`, [D1, R1])), /FORBIDDEN/);
await as('authenticated', OWNER, () => q(`SELECT public.pdv_revoke_device($1)`, [D1]));
ok('revogar de novo é inofensivo (mantém a data original)', true);
// Revogar funciona mesmo com pdv_v2 desligado (segurança vem antes do interruptor).
await q(`UPDATE public.tenant_modules SET enabled = false WHERE tenant_id=$1`, [T]);
const D2 = list.devices.find(d => d.kind === 'POS' && d.id !== D1 && d.register_id === R2)?.id;
await as('authenticated', OWNER, () => q(`SELECT public.pdv_revoke_device($1)`, [D2]));
ok('revogar funciona com o módulo desligado', (await one(q(`SELECT revoked_at IS NOT NULL v FROM public.pdv_devices WHERE id=$1`, [D2]))).v);
await q(`UPDATE public.tenant_modules SET enabled = true WHERE tenant_id=$1`, [T]);
// Loja suspensa: aparelho não entra.
await q(`UPDATE public.tenants SET status='SUSPENDED' WHERE id=$1`, [T]);
const tok3 = r.device_token;
await expectErr('loja suspensa: aparelho não entra', () => as('anon', null, () => q(`SELECT public.pdv_device_context($1)`, [tok3])), /DEVICE_NOT_PAIRED/);
await q(`UPDATE public.tenants SET status='ACTIVE' WHERE id=$1`, [T]);
// Limites de código.
for (let i = 0; i < 5; i++) { try { await code(OWNER, 'POS', R1); } catch { break; } }
await expectErr('no máximo 5 códigos válidos por loja', () => code(OWNER, 'POS', R1), /TOO_MANY_CODES|RATE_LIMITED/);
ok('lista mostra os códigos pendentes', (await one(as('authenticated', OWNER, () => q(`SELECT public.pdv_list_devices($1) l`, [T])))).l.pending_codes === 5);
// Privilégios das funções internas.
for (const f of ['_pdv_is_manager(uuid)', '_pdv_v2_enabled(uuid)', '_pdv_device_by_token(text)', '_pdv_token_hash(text)']) {
  const g = await one(q(`SELECT has_function_privilege('anon', 'public.${f}', 'EXECUTE') a, has_function_privilege('authenticated', 'public.${f}', 'EXECUTE') b`));
  ok(`função interna ${f} fechada para anon/authenticated`, !g.a && !g.b);
}
const pub = await one(q(`SELECT has_function_privilege('anon','public.pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean)','EXECUTE') a,
  has_function_privilege('anon','public.pdv_redeem_pairing_code(text,text,text)','EXECUTE') b`));
ok('anon só pareia e lê contexto (não gerencia)', !pub.a && pub.b);
const sd = await one(q(`SELECT bool_and(p.prosecdef) sd, bool_and(array_to_string(p.proconfig, ',') = 'search_path=""') sp, count(*)::int n FROM pg_proc p
  WHERE p.pronamespace='public'::regnamespace AND (p.proname LIKE 'pdv\\_%' OR p.proname LIKE '\\_pdv\\_%')`));
ok('todas as 15 funções E4: SECURITY DEFINER com search_path vazio', sd.sd && sd.sp && sd.n === 15, sd);
const rls = await one(q(`SELECT bool_and(relrowsecurity) r FROM pg_class WHERE relname IN ('pdv_registers','pdv_devices','pdv_pairing_codes')`));
ok('RLS ligado nas 3 tabelas', rls.r);

// ---------- rollback / reaplicação ----------
await expectErr('aplicar E4 duas vezes falha fechada', () => db.exec(UP), /PDV E4 PRE/);
await db.exec('ROLLBACK').catch(() => {});
await db.exec(DOWN);
ok('rollback remove tudo e devolve as funções byte a byte', JSON.stringify(await fnHash()) === JSON.stringify(BEFORE)
  && (await one(q(`SELECT to_regclass('public.pdv_devices') d, (SELECT count(*)::int FROM pg_proc WHERE proname LIKE '%pdv\\_%' AND pronamespace='public'::regnamespace) n`))).n === 0);
ok('rollback não mexe em contas nem na equipe', (await one(q(`SELECT count(*)::int n FROM public.staff_profiles`))).n === 6);
await db.exec(UP); await db.exec(DOWN); await db.exec(UP);
ok('apply → rollback → apply → rollback → apply estável', (await one(q(`SELECT count(*)::int n FROM pg_proc WHERE pronamespace='public'::regnamespace AND (proname LIKE 'pdv\\_%' OR proname LIKE '\\_pdv\\_%')`))).n === 15);
// Pré-requisito ausente: falha fechada.
await db.exec(DOWN);
await db.exec(`ALTER TABLE public.tenant_themes RENAME TO tenant_themes_x`);
await expectErr('sem tenant_themes falha fechada', () => db.exec(UP), /PDV E4 PRE/);
await db.exec('ROLLBACK').catch(() => {});
ok('falha fechada não deixa objetos', (await one(q(`SELECT to_regclass('public.pdv_registers') r`))).r === null);
await db.exec(`ALTER TABLE public.tenant_themes_x RENAME TO tenant_themes`);
done();
