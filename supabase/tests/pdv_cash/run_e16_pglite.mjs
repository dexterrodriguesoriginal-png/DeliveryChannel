import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readdirSync } from 'node:fs';
import { createDb, IDS, read, root } from '../pdv_registers/bootstrap.mjs';
import { prepareDecimalDb } from '../pdv_decimal/bootstrap.mjs';

const { db, ok, q, as, expectErr, done } = await createDb();
const { T, O, OWNER, MANAGER, OTHER_OWNER, CASHIER, CASHIER2, KITCHEN } = IDS;
const one = async (p) => (await p).rows[0];
const { product, weighed } = await prepareDecimalDb(db);
const migrations = 'supabase/migrations/';
const files = readdirSync(root + '/' + migrations)
  .filter((f) => /^2026120800(0[2-9]|10)00_/.test(f))
  .sort();
assert.equal(files.length, 9);
const up = read(migrations + files.pop());

const live = read('docs/pdv/codex/E6_live_definitions_staging.sql');
const constraint = live.match(/CONSTRAINT store_role_permissions_permission_check .*/)[0];
await db.exec(`
  ALTER TABLE store_role_permissions ADD ${constraint};
  ALTER TABLE order_items ADD CHECK ((item_kind='CUSTOM')=(product_id IS NULL));
  ALTER TABLE products DROP COLUMN sold_by_weight, ADD COLUMN cost_price numeric(14,4), ADD UNIQUE(tenant_id,id);
`);
for (const f of files) {
  await db.exec(read(migrations + f));
  if (f.includes('product_catalog'))
    await q('UPDATE products SET sold_by_weight=true WHERE id=$1', [weighed]);
}
await q('UPDATE products SET cost_price=22.1234 WHERE id=$1', [weighed]);
const defaults = "SELECT pg_get_functiondef('public._store_role_defaults(text)'::regprocedure) def";
await db.exec((await one(q(defaults))).def.replaceAll('\n', '\r\n'));
const snapshot = async () => {
  const result = [];
  for (const sql of [
    "SELECT pg_get_functiondef(oid),proacl FROM pg_proc WHERE pronamespace IN ('public'::regnamespace,'private'::regnamespace) AND prokind='f' ORDER BY oid",
    "SELECT relname,relacl FROM pg_class WHERE relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY relname",
    "SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname",
    "SELECT * FROM information_schema.columns WHERE table_schema='public' ORDER BY table_name,ordinal_position",
    "SELECT conname,pg_get_constraintdef(oid) FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conrelid,conname",
  ])
    result.push((await q(sql)).rows);
  return result;
};
const unit = { productId: product, quantity: 2 };
await db.exec(up);
function fixture(stage, name) {
  const src = read('docs/pdv/codex/' + stage + '_live_definitions_staging.sql');
  const start = src.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
  return src.slice(start, src.indexOf('\n;', start) + 2);
}
await db.exec(fixture('E9', '_channel_contrast'));
await db.exec(read(migrations + '20261212000100_pdv_e9_design.sql'));
const sql = read('docs/pdv/codex/E10_live_definitions_staging.sql');
const start = sql.indexOf('CREATE OR REPLACE FUNCTION public._media_reference_check(');
await db.exec(
  `ALTER TABLE store_tools ADD CHECK(tool IN ('waiter','kitchen'));
CREATE TABLE marketing_media_assets(id uuid primary key default gen_random_uuid(), tenant_id uuid,kind text default 'CREATIVE',status text default 'PUBLISHED',media_type text default 'IMAGE',duration_seconds numeric,size_bytes bigint default 100,public_path text default 'x.jpg',width_px int,height_px int,unique(tenant_id,id));` +
    sql.slice(start, sql.indexOf('\n;', start) + 2),
);
await db.exec(read(migrations + '20261213000100_pdv_e10_screensaver.sql'));
const e16 = read(migrations + '20261214000100_pdv_e16_cash_close.sql');
const rollback = read('supabase/rollback/20261214000100_pdv_e16_cash_close_down.sql');
const resetError = async (sql, match) => {
  await assert.rejects(db.exec(sql), match);
  await db.exec('ROLLBACK');
};
const original = (await one(q(defaults))).def.replaceAll('\r', '');
await db.exec(original.replace('CASHIER', 'CASHIERS'));
const drift = await snapshot();
await resetError(e16, /PRECONDITION_FAILED/);
assert.deepEqual(await snapshot(), drift);
for (const def of [original, original.replaceAll('\n', '\r\n')]) {
  await db.exec(def);
  const before = await snapshot();
  await db.exec(e16);
  await db.exec(rollback);
  assert.deepEqual(await snapshot(), before);
  ok('rollback integral ' + (def.includes('\r') ? 'CRLF' : 'LF'), true);
}
const protectedDefs = () =>
  q(
    "select pg_get_functiondef(oid) from pg_proc where proname in ('pos_sale_v3','staff_verify_pin','pdv_my_cash_session','pdv_list_cash_sessions','pdv_open_cash_session','_pdv_can_view_cash') order by oid",
  ).then((r) => r.rows);
const before = await protectedDefs();
await db.exec(e16);
assert.deepEqual(await protectedDefs(), before);
const save = (uid, number, name, tenant = T) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [tenant, number, name]),
  ).then((r) => r.rows[0].id);
const R1 = await save(OWNER, 1, 'Caixa 1');
const R2 = await save(OWNER, 2, 'Caixa 2');
const R3 = await save(OWNER, 3, 'Caixa 3');
const RO = await save(OTHER_OWNER, 1, 'Caixa da Outra', O);
let ipN = 1;
const pair = async (uid, reg, kind = 'POS', tenant = T) => {
  const c = (
    await one(
      as('authenticated', uid, () =>
        q(`SELECT public.pdv_create_pairing_code($1,$2,$3,NULL) c`, [tenant, kind, reg]),
      ),
    )
  ).c;
  const r = (
    await one(
      as(
        'anon',
        null,
        () => q(`SELECT public.pdv_redeem_pairing_code($1,NULL,NULL) r`, [c.code]),
        `198.51.100.${ipN++}`,
      ),
    )
  ).r;
  if (!r.ok) throw new Error('pareamento falhou ' + JSON.stringify(r));
  return r;
};
const P1 = await pair(OWNER, R1);
const P2 = await pair(OWNER, R2);

const PDISPLAY = await pair(OWNER, R3, 'CUSTOMER_DISPLAY');
const PO = await pair(OTHER_OWNER, RO, 'POS', O);
const open = (uid, token, amount, reg = null) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_open_cash_session($1,$2,$3) s`, [token, amount, reg]),
  ).then((r) => r.rows[0].s);
const pix = (amount) => ({ method: 'PIX', amount });
const cash = (amount, received) => ({ method: 'CASH', amount, received });

const sell = async ({
  uid = CASHIER,
  device = P1,
  items = [unit],
  payments = [pix(2)],
  key = randomUUID(),
  coupon = null,
} = {}) =>
  (
    await one(
      as(uid ? 'authenticated' : 'anon', uid, () =>
        q('SELECT pos_sale_v3($1,$2,$3,$4,p_coupon_code=>$5) result', [
          device.device_token,
          JSON.stringify(items),
          JSON.stringify(payments),
          key,
          coupon,
        ]),
      ),
    )
  ).result;
const rpc = (name, args = [], user = CASHIER, device = P1) =>
  as(
    user ? 'authenticated' : 'anon',
    user,
    async () =>
      (
        await one(
          q('select ' + name + '(' + [device, ...args].map((_, i) => '$' + (i + 1)).join(',') + ') v', [
            device.device_token,
            ...args,
          ]),
        )
      ).v,
  );
const summary = (user, device) => rpc('pdv_my_cash_summary', [], user, device);
const move = (amount, key = randomUUID(), token = null, kind = 'WITHDRAWAL', reason = 'COFRE') =>
  rpc('pdv_cash_movement', [kind, amount, reason, null, key, token]);
const grant = (amount = 210, action = 'WITHDRAWAL', name = 'gil', pin = '2948') =>
  rpc('pdv_grant_approval', [action, amount, name, pin]);
const close = (amount, token = null) =>
  rpc('pdv_close_cash_session', [JSON.stringify({ CASH: amount }), null, token]);
const fails = (code, fn) => expectErr(code, fn, new RegExp(code));
for (const role of [
  'OWNER',
  'MANAGER',
  'CASHIER',
  'KITCHEN',
  'WAITER',
  'DRIVER',
  'OPERATOR',
  'DELIVERY_MANAGER',
]) {
  const perms = (await one(q('select _store_role_defaults($1) a', [role]))).a;
  for (const p of ['pdv_approve', 'pdv_view_other_registers', 'pdv_cash_movement', 'pdv_close_register'])
    ok(
      role + ' ' + p,
      perms.includes(p) ===
        (['OWNER', 'MANAGER'].includes(role) ||
          (role === 'CASHIER' && ['pdv_cash_movement', 'pdv_close_register'].includes(p))),
    );
}
await fails('permission denied', () => summary(null));
await fails('POS_FORBIDDEN', () => summary(CASHIER, PO));
await fails('DEVICE_NOT_PAIRED', () => summary(CASHIER, PDISPLAY));
await fails('CASH_SESSION_REQUIRED', () => summary());
await open(CASHIER, P1.device_token, 500);
await fails('CASH_SESSION_REQUIRED', () => summary(CASHIER2));
await q('UPDATE tenant_modules SET enabled=false WHERE tenant_id=$1', [T]);
await fails('PDV_V2_DISABLED', () => summary());
await q('UPDATE tenant_modules SET enabled=true WHERE tenant_id=$1', [T]);
await q("INSERT INTO store_role_permissions VALUES ($1,'CASHIER','pdv_cash_movement',false)", [T]);
await fails('POS_FORBIDDEN', () => move(1));
await resetError(rollback, /ROLLBACK_REFUSED/);
await db.exec("delete from store_role_permissions where permission='pdv_cash_movement'");
await move(50, randomUUID(), null, 'SUPPLY', 'REFORCO_TROCO');
await fails('INVALID_REASON', () => move(1, randomUUID(), null, 'WITHDRAWAL', 'OUTRO'));
await fails('INVALID_AMOUNT', () => move(0.001));
await assert.rejects(move(551), /^error: WITHDRAWAL_EXCEEDS_CASH:[^0-9]*$/i);
await fails('APPROVAL_REQUIRED', () => move(210));
for (const id of [CASHIER, IDS.STAFF_MANAGER])
  await as('authenticated', id, () => q("select staff_set_pin($1,$2,'2948')", [T, id]));
ok('autoaprovação', (await grant(210, 'WITHDRAWAL', 'bia')).reason === 'DENIED');
await q("insert into store_role_permissions values ($1,'MANAGER','pdv_approve',false)", [T]);
ok('negação explícita do gerente', (await grant()).reason === 'DENIED');
await q("delete from store_role_permissions where permission='pdv_approve'");
const token = (await grant()).approval_token;
await open(CASHIER2, P2.device_token, 500);
await fails('APPROVAL_INVALID', () =>
  rpc('pdv_cash_movement', ['WITHDRAWAL', 210, 'COFRE', null, randomUUID(), token], CASHIER2, P2),
);
await fails('APPROVAL_INVALID', () => move(211, randomUUID(), token));
await fails('APPROVAL_INVALID', () => close(340, token));
const key = randomUUID();
const m = await move(210, key, token);
ok('gerente', m.approved_by === IDS.STAFF_MANAGER);
assert.deepEqual(await move(210, key), { ...m, replayed: true });
await fails('IDEMPOTENCY_CONFLICT', () => move(211, key));
await fails('APPROVAL_INVALID', () => move(210, randomUUID(), token));
const expired = (await grant()).approval_token;
await db.exec(
  "alter table pdv_approvals disable trigger approval_guard; update pdv_approvals set expires_at=now()-interval '1 minute' where consumed_at is null and result='GRANTED'; alter table pdv_approvals enable trigger approval_guard",
);
await fails('APPROVAL_INVALID', () => move(210, randomUUID(), expired));
const sold = await sell({ payments: [cash(2, 10)] });
const report = await summary();
ok(
  'número do recibo',
  Number.isInteger(report.sales[0].number) && report.sales[0].number === sold.order_number,
);
for (const invalid of [{}, { CASH: 0, UNKNOWN: 1 }, { CASH: -1 }, { CASH: 0.001 }, { CASH: '0' }])
  await fails('INVALID_COUNT', () => rpc('pdv_close_cash_session', [JSON.stringify(invalid)]));
ok('venda cega', report.sale_count === 1 && !('amount' in report.sales[0]) && !('expected' in report));
await fails('APPROVAL_REQUIRED', () => close(300));
const future = (await grant()).approval_token;
const closed = await close(300, (await grant(300, 'CLOSE_DIFFERENCE')).approval_token);
assert.deepEqual(Object.keys(closed).sort(), ['close_mode', 'closed_at', 'status']);
ok(
  'troco e movimentos',
  (await one(q("select expected from pdv_cash_sessions where status='CLOSED'"))).expected.CASH === 342,
);
await fails('CASH_SESSION_CLOSED', () => close(300));
await fails('CASH_SESSION_REQUIRED', () => sell());
await open(CASHIER, P1.device_token, 500);
await fails('APPROVAL_INVALID', () => move(210, randomUUID(), future));
for (let i = 0; i < 5; i++)
  ok(
    'PIN ' + i,
    (await grant(210, 'WITHDRAWAL', 'gil', '4982')).reason === (i === 4 ? 'LOCKED' : 'BAD_CREDENTIALS'),
  );
for (const result of ['DENIED', 'LOCKED', 'BAD_CREDENTIALS'])
  ok('auditoria ' + result, !!(await one(q('select 1 from pdv_approvals where result=$1', [result]))));
await q(`update tenant_modules set config=config||'{"pdv_blind_close":false}'::jsonb where tenant_id=$1`, [
  T,
]);
const visible = await close(499);
ok('aberto', visible.expected.CASH === 500 && visible.difference.CASH === -1);
for (const table of ['pdv_approvals', 'pdv_cash_movements']) {
  for (const command of ['update ' + table + ' set amount=1', 'delete from ' + table, 'truncate ' + table])
    await expectErr(command, () => q(command));
  await fails('permission denied', () =>
    as('authenticated', CASHIER, () => q('insert into ' + table + ' default values')),
  );
}
await fails('permission denied', () => as('authenticated', CASHIER, () => q('select * from pdv_approvals')));
await q('update pdv_devices set revoked_at=now() where register_id=$1', [R1]);
await fails('DEVICE_NOT_PAIRED', () => summary());
await resetError(rollback, /ROLLBACK_REFUSED/);
await q(
  `update tenant_modules set config=config||'{"pdv_blind_close":0,"pdv_show_difference":"true","pdv_withdrawal_limit":-1,"pdv_close_diff_limit":"0"}'::jsonb where tenant_id=$1`,
  [T],
);
assert.deepEqual((await one(q('select _pdv_cash_settings($1) config', [T]))).config, {
  pdv_blind_close: true,
  pdv_show_difference: false,
  pdv_withdrawal_limit: 200,
  pdv_close_diff_limit: 5,
});
done();
