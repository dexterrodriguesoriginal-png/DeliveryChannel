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
    'SELECT * FROM pg_publication_tables ORDER BY tablename',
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
await db.exec(read(migrations + '20261214000100_pdv_e16_cash_close.sql'));
await db.exec('CREATE PUBLICATION supabase_realtime FOR TABLE public.pdv_cash_sessions');
const e17 = read(migrations + '20261215000100_pdv_e17_cash_reconcile.sql');
const rollback = read('supabase/rollback/20261215000100_pdv_e17_cash_reconcile_down.sql');
const resetError = async (sql, match) => {
  await assert.rejects(db.exec(sql), match);
  await db.exec('ROLLBACK');
};
const original = (await one(q(defaults))).def.replaceAll('\r', '');
await db.exec(original.replace('CASHIER', 'CASHIERS'));
const drift = await snapshot();
await resetError(e17, /PRECONDITION_FAILED/);
assert.deepEqual(await snapshot(), drift);
for (const def of [original, original.replaceAll('\n', '\r\n')]) {
  await db.exec(def);
  const before = await snapshot();
  await db.exec(e17);
  await db.exec(rollback);
  assert.deepEqual(await snapshot(), before);
  ok('rollback integral ' + (def.includes('\r') ? 'CRLF' : 'LF'), true);
}
const protectedDefs = () =>
  q(
    "select pg_get_functiondef(oid) from pg_proc where pronamespace='public'::regnamespace and prokind='f' and proname<>'_store_role_defaults' order by oid",
  ).then((r) => r.rows);
const before = await protectedDefs();
await db.exec(e17);
assert.deepEqual((await protectedDefs()).slice(0, before.length), before);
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
const admin = (name, args = [], user = MANAGER, tenant = T) =>
  rpc(name, args, user, { device_token: tenant });
const liveNow = (u) => admin('pdv_live_registers', [], u);
const rules = (v) => admin('pdv_save_cash_settings', [JSON.stringify(v)]);
const reconcile = (id, note, u) => admin('reconcile_cash_session', [id, note], u);
const detail = (id) => admin('pdv_cash_session_detail', [id]);
await fails('permission denied', () => liveNow(null));
await fails('FORBIDDEN', () => liveNow(CASHIER));
await fails('FORBIDDEN', () => liveNow(OTHER_OWNER));
await q('update tenant_modules set enabled=false,config=config||\'{"other":42}\' where tenant_id=$1', [T]);
await fails('PDV_V2_DISABLED', () => liveNow());
await q('update tenant_modules set enabled=true where tenant_id=$1', [T]);
await q("insert into store_role_permissions values ($1,'MANAGER','pdv_reconcile',false)", [T]);
await fails('FORBIDDEN', () => rules({}));
await resetError(rollback, /ROLLBACK_REFUSED/);
await q("delete from store_role_permissions where permission='pdv_reconcile'");
for (const v of [
  { pdv_v2: false },
  { pdv_show_difference: 1 },
  { pdv_close_diff_limit: -1 },
  { pdv_withdrawal_limit: 1.001 },
  { pdv_withdrawal_limit: 100001 },
])
  await fails('INVALID_INPUT', () => rules(v));
assert.equal((await rules({ pdv_withdrawal_limit: 50 })).pdv_withdrawal_limit, 50);
assert.equal((await admin('pdv_get_cash_settings')).pdv_withdrawal_limit, 50);
assert.equal(
  (await one(q("select config from tenant_modules where tenant_id=$1 and module_key='pos'", [T]))).config
    .other,
  42,
);
const { id } = await open(CASHIER, P1.device_token, 100);
await fails('CASH_SESSION_OPEN', () => reconcile(id, null));
await sell({ payments: [cash(2, 10)] });
await sell();
await sell({ payments: [pix(1), cash(1, 1)] });
await fails('APPROVAL_REQUIRED', () => move(60));
await as('authenticated', IDS.STAFF_MANAGER, () =>
  q("select staff_set_pin($1,$2,'2948')", [T, IDS.STAFF_MANAGER]),
);
await move(60, randomUUID(), (await grant(60)).approval_token);
for (const table of ['pdv_cash_sessions', 'pdv_cash_movements']) {
  for (const u of [CASHIER, MANAGER]) {
    const rows = await as('authenticated', u, () => q('select * from ' + table));
    ok(table + u, rows.rows.length > 0 === (u === MANAGER));
  }
}
assert.equal((await summary()).sale_count, 3);
assert.ok(await rpc('pdv_my_cash_session'));
const [card] = await liveNow(OWNER);
assert.deepEqual(card.methods, { CASH: 3, PIX: 3 });
assert.equal(card.total, 6);
assert.equal(card.expected.CASH, 43);
assert.deepEqual(card.expected, (await one(q('select _pdv_cash_expected($1) e', [id]))).e);
const d = await detail(id);
assert.ok(d.events.some((e) => e.kind === 'WITHDRAWAL' && e.approver && !e.result));
assert.equal(d.events.filter((e) => e.kind === 'SALE').length, 3);
assert.ok(!JSON.stringify(d).includes('token_hash'));
await close(42);
const day = (await one(q("select (now() at time zone 'America/Sao_Paulo')::date::text as day"))).day;
const history = await admin('pdv_cash_history', [day, day]);
assert.equal(history.items[0].delta, -4);
await fails('INVALID_INPUT', () => admin('pdv_cash_history', ['2025-01-01', '2026-01-01']));
await fails('NOTE_REQUIRED', () => reconcile(id, '  '));
await reconcile(id, 'Faltou troco');
await fails('ALREADY_RECONCILED', () => reconcile(id, null));
await fails('CASH_SESSION_LOCKED', () => q("update pdv_cash_sessions set notes='x' where id=$1", [id]));
await fails('CASH_SESSION_CLOSED', () => move(2));
await resetError(rollback, /ROLLBACK_REFUSED/);
await q("insert into store_role_permissions values ($1,'MANAGER','manage_cashier',true)", [T]);
for (const u of [IDS.STAFF_MANAGER, OWNER]) {
  const s = await open(u, P2.device_token, 0);
  if (u === OWNER)
    await q(
      "update pdv_cash_sessions set status='CLOSED',closed_by=operator_id,closed_at=now(),difference='{}' where id=$1",
      [s.id],
    );
  else await rpc('pdv_close_cash_session', ['{"CASH":0}'], u, P2);
  if (u === IDS.STAFF_MANAGER) await fails('FORBIDDEN', () => reconcile(s.id, null, u));
  else assert.equal((await reconcile(s.id, null, u)).status, 'RECONCILED');
}
done();
