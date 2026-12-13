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
    'SELECT tgname,pg_get_triggerdef(oid) FROM pg_trigger WHERE NOT tgisinternal ORDER BY oid',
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
await db.exec(e17);
const e15 = read(migrations + '20261216000100_pdv_e15_pix.sql');
const resetError = async (sql, match) => {
  await assert.rejects(db.exec(sql), match);
  await db.exec('ROLLBACK');
};
const source = read('docs/pdv/codex/E15_live_definitions_staging.sql');
const columns = source
  .split('-- TABLE public.order_payments')[1]
  .split('-- constraints:')[0]
  .split('-- colunas:')[1]
  .replaceAll('--', '');
await db.exec(
  `ALTER TABLE orders ADD COLUMN IF NOT EXISTS updated_at timestamptz;
CREATE TABLE order_payments(${columns},PRIMARY KEY(id),UNIQUE(order_id));

CREATE FUNCTION public._salon_transfer_allowed(uuid,uuid,uuid) RETURNS boolean LANGUAGE sql AS 'SELECT false';
CREATE FUNCTION public.log_audit_event(text,text,text,text,text,text,uuid) RETURNS void LANGUAGE sql AS 'SELECT';
` + source.match(/CREATE OR REPLACE FUNCTION public\._restock_order_items\([\s\S]*?\$function\$;/)[0],
);
for (const fn of [
  '_carousel_restock_components',
  '_carousel_cancel_components',
  '_orders_protect_columns',
  '_orders_promo_lifecycle',
  '_coupon_reverse_for_order',
  '_promo_counter_adjust',
]) {
  const start = source.indexOf('CREATE OR REPLACE FUNCTION public.' + fn + '(');
  assert.ok(start > 0);
  await db.exec(source.slice(start, source.indexOf('$function$;', start) + 11));
}
for (const name of [
  'carousel_cancel_components',
  'trg_orders_promo_lifecycle',
  'trg_orders_protect_columns',
]) {
  await db.exec(source.split('\n').find((line) => line.startsWith('CREATE TRIGGER ' + name + ' ')));
}
const patched = [
  '_pdv_cash_expected',
  '_pdv_e17_card',
  'pdv_cash_session_detail',
  'pdv_my_cash_summary',
  'pdv_close_cash_session',
  'pos_sale_v3',
  'confirm_order_payment',
];
for (const fn of patched) {
  await db.exec(fixture('E15', fn));
}
await db.exec(
  'REVOKE ALL ON FUNCTION confirm_order_payment(uuid,jsonb,uuid) FROM PUBLIC; GRANT EXECUTE ON FUNCTION confirm_order_payment(uuid,jsonb,uuid) TO service_role',
);
await db.exec(e15);
const save = (uid, number, name, tenant = T) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [tenant, number, name]),
  ).then((r) => r.rows[0].id);
const R1 = await save(OWNER, 1, 'Caixa 1');
const R2 = await save(OWNER, 2, 'Caixa 2');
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
  customer = null,
} = {}) =>
  (
    await one(
      as(uid ? 'authenticated' : 'anon', uid, () =>
        q('SELECT pos_sale_v3($1,$2,$3,$4,p_coupon_code=>$5,p_customer_id=>$6) result', [
          device.device_token,
          JSON.stringify(items),
          JSON.stringify(payments),
          key,
          coupon,
          customer,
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
const close = (amount, token = null) =>
  rpc('pdv_close_cash_session', [JSON.stringify({ CASH: amount }), null, token]);
const fails = async (code, fn) => {
  if (!code.startsWith('APPROVAL_')) return expectErr(code, fn, new RegExp(code));
  const result = await fn();
  assert.equal(result.ok, false);
  assert.equal(result.code, code);
};
const admin = (name, args = [], user = MANAGER, tenant = T) =>
  rpc(name, args, user, { device_token: tenant });
const detail = (id) => admin('pdv_cash_session_detail', [id]);
const { id } = await open(CASHIER, P1.device_token, 0);
await open(CASHIER2, P2.device_token, 0);
await open(OTHER_OWNER, PO.device_token, 0);
await db.exec(read('docs/pdv/codex/E18_live_definitions_staging.sql'));
await db.exec(read(migrations + '20261217000100_pdv_e18_scale_labels.sql'));
const e21 = read(migrations + '20261218000100_pdv_e21_returns.sql');
const rollback = read('supabase/rollback/20261218000100_pdv_e21_returns_down.sql');
await db.exec(
  `alter table products add column track_lots boolean default false;
alter table inventory_movements add column lot_id uuid;
` +
    fixture('E21', '_stock_prepare_movement') +
    `
create or replace trigger stock_movement_prepare before insert on inventory_movements for each row execute function _stock_prepare_movement();`,
);
const definitions = (
  await q(
    "select pg_get_functiondef(oid) def from pg_proc where pronamespace='public'::regnamespace and proname in ('_pdv_e17_card','pdv_cash_session_detail','pdv_grant_approval','_store_role_defaults')",
  )
).rows;
assert.equal(definitions.length, 4);
const original = (await one(q(defaults))).def;
await db.exec(original.replace('OWNER', 'DRIFT'));
const drift = await snapshot();
await resetError(e21, /PRECONDITION_FAILED/);
assert.deepEqual(await snapshot(), drift);
for (const ending of ['\n', '\r\n']) {
  for (const { def } of definitions) await db.exec(def.replaceAll('\r', '').replaceAll('\n', ending));
  const before = await snapshot();
  await db.exec(e21);
  const current = (await one(q(defaults))).def;
  await db.exec(current.replace('OWNER', 'DRIFT'));
  await resetError(rollback, /ROLLBACK_REFUSED/);
  await db.exec(current);
  await db.exec(rollback);
  assert.deepEqual(await snapshot(), before);
}
await db.exec(e21);
await q("insert into store_role_permissions values ($1,'CASHIER','pdv_return',true)", [T]);
await resetError(rollback, /ROLLBACK_REFUSED/);
await q("delete from store_role_permissions where permission='pdv_return'");
await fails('permission denied', () => rpc('pdv_list_returns', [], null));
await db.exec(
  "create sequence test_number start 900; alter table orders alter column order_number set default nextval('test_number')",
);
const customer = randomUUID();
await q("insert into customers(tenant_id,id,name,total_orders,ltv_amount) values($1,$2,'Cliente',3,10)", [
  T,
  customer,
]);
await q(
  "insert into coupons(tenant_id,code,discount_type,discount_value) values($1,'PERCENT','PERCENTAGE',10)",
  [T],
);
const sale = await sell({ customer, coupon: 'PERCENT', payments: [cash(1.8, 2)] });
const find = (s) => rpc('pdv_find_sale_for_return', [String(s.order_number)]);
const info = await find(sale);
assert.equal(info.self, false);
const create = (
  s,
  {
    qty = 1,
    refunds = { CASH: 0.9 },
    token = null,
    key = randomUUID(),
    damaged = false,
    user = CASHIER,
    device = P1,
  } = {},
) =>
  rpc(
    'pdv_create_return',
    [
      s.id,
      JSON.stringify([{ id: s.items[0].id, quantity: qty, damaged }]),
      'Troca',
      'EXCHANGE',
      JSON.stringify(refunds),
      token,
      key,
    ],
    user,
    device,
  );
await fails('FORBIDDEN', () => create(info, { user: OTHER_OWNER, device: PO }));
await fails('REFUND_EXCEEDS_CASH', () => create(info, { user: CASHIER2, device: P2 }));
await fails('REFUND_EXCEEDS_PAID', () => create(info, { refunds: { PIX: 0.9 } }));
await fails('APPROVAL_REQUIRED', () => create(info));
for (const uid of [CASHIER, IDS.STAFF_MANAGER])
  await as('authenticated', uid, () => q("select staff_set_pin($1,$2,'2948')", [T, uid]));
const grant = (amount = 0.9, name = 'gil') => rpc('pdv_grant_approval', ['RETURN', amount, name, '2948']);
assert.equal((await grant(0.9, 'bia')).reason, 'DENIED');
await q("insert into store_role_permissions values ($1,'MANAGER','pdv_approve',false)", [T]);
assert.equal((await grant()).reason, 'DENIED');
await q("delete from store_role_permissions where permission='pdv_approve'");
const expired = (await grant()).approval_token;
await db.exec(
  "alter table pdv_approvals disable trigger approval_guard; update pdv_approvals set expires_at=now()-interval '1 minute' where result='GRANTED'; alter table pdv_approvals enable trigger approval_guard",
);
await fails('APPROVAL_INVALID', () => create(info, { token: expired }));
const token = (await grant()).approval_token,
  key = randomUUID();
await fails('APPROVAL_INVALID', () => create(info, { qty: 2, refunds: { CASH: 1.8 }, token }));
const stock = async () =>
  Number((await one(q('select stock_quantity from products where id=$1', [product]))).stock_quantity);
const startStock = await stock();
const receipt = await create(info, { token, key });
const visible = async (user) =>
  (await as('authenticated', user, () => q('select * from pdv_return_items'))).rows.length;
assert.equal(await visible(CASHIER), 1);
assert.equal(await visible(CASHIER2), 0);
assert.equal(await visible(OTHER_OWNER), 0);
assert.equal(await visible(MANAGER), 1);
await assert.rejects(q("update orders set status='CANCELLED' where id=$1", [info.id]), /RETURN_NOT_ALLOWED/);
await assert.rejects(q('delete from pdv_return_items'), /CASH_MOVEMENT_IMMUTABLE/);
assert.equal(await stock(), startStock + 1);
assert.deepEqual(await create(info, { key }), receipt);
await fails('IDEMPOTENCY_CONFLICT', () => create(info, { key, damaged: true }));
await fails('APPROVAL_INVALID', () => create(info, { token }));
assert.equal(
  (await one(q("select count(*)::int n from pdv_approvals where action='RETURN' and result='DENIED'"))).n,
  6,
);
await fails('RETURN_EXCEEDS_SOLD', () => create(info, { qty: 2 }));
assert.equal((await find(sale)).items[0].returned, 1);
await q("insert into store_role_permissions values ($1,'CASHIER','pdv_return',true)", [T]);
await q('update products set track_lots=true where id=$1', [product]);
await fails('RETURN_LOT_REQUIRED', () => create(info, { damaged: true }));
await create(info);
assert.equal(await stock(), startStock + 2);
assert.equal(
  (
    await one(
      q("select count(*)::int n from inventory_movements where type='CUSTOMER_RETURN' and order_id=$1", [
        info.id,
      ]),
    )
  ).n,
  2,
);
assert.deepEqual(await one(q('select total_orders,ltv_amount::int from customers where id=$1', [customer])), {
  total_orders: 3,
  ltv_amount: 10,
});
const card = await detail(id);
assert.equal(card.return_total, 1.8);
assert.equal(card.return_count, 2);
assert.equal(card.expected.CASH, 0);
assert.equal(card.returns.length, 2);
assert.equal((await rpc('pdv_list_returns')).length, 2);
assert.equal((await summary()).return_total, undefined);
await resetError(rollback, /ROLLBACK_REFUSED/);
assert.equal((await one(q('select count(*)::int n from pdv_returns where self_authorized'))).n, 1);
const split = await find(await sell({ payments: [cash(1, 1), { method: 'CREDIT_CARD', amount: 1 }] }));
await fails('REFUND_EXCEEDS_PAID', () => create(split, { qty: 2, refunds: { CASH: 2 } }));
const lot = randomUUID();
await db.exec('alter table inventory_movements disable trigger user');
await q("update inventory_movements set order_id=null,lot_id=$1 where reference_id=$2 and type='VENDA'", [
  lot,
  split.id,
]);
await db.exec('alter table inventory_movements enable trigger user');
const beforeDamage = await stock();
await create(split, { qty: 2, damaged: true, refunds: { CASH: 1, CREDIT: 1 } });
assert.equal(await stock(), beforeDamage);
assert.equal(
  (await one(q("select lot_id from inventory_movements where type='DAMAGE' and order_id=$1", [split.id])))
    .lot_id,
  lot,
);
const weighted = await find(
  await sell({
    items: [{ productId: weighed, quantity: 0.3 }],
    payments: [cash(13.47, 15)],
    coupon: 'PERCENT',
  }),
);
for (const [qty, amount] of [
  [0.001, 0.04],
  [0.099, 4.45],
  [0.2, 8.98],
])
  await create(weighted, { qty, refunds: { CASH: amount } });
// PGlite tem uma conexão. Despache as duas solicitações na mesma identidade.
const competing = await find(await sell({ payments: [cash(2, 2)] }));
const race = await as('authenticated', CASHIER, () =>
  Promise.allSettled(
    [1, 2].map(() =>
      q("select pdv_create_return($1,$2,$3,'Defeito','RETURN',$4,null,$5)", [
        P1.device_token,
        competing.id,
        JSON.stringify([{ id: competing.items[0].id, quantity: 1.5 }]),
        JSON.stringify({ CASH: 1.5 }),
        randomUUID(),
      ]),
    ),
  ),
);
assert.equal(race.filter((r) => r.status === 'fulfilled').length, 1);
assert.match(race.find((r) => r.status === 'rejected').reason.message, /RETURN_EXCEEDS_SOLD/);
await create(competing, { qty: 0.5, refunds: { CASH: 0.5 } });
const pending = await sell();
await fails('RETURN_NOT_ALLOWED', () => find(pending));
const charge = async (order) => {
  await q(
    "insert into order_payments(order_id,tenant_id,provider,method,amount,status) values($1,$2,'pagbank','pix',2,'pending')",
    [order, T],
  );
  return () =>
    q('select confirm_order_payment(id,$2) from order_payments where order_id=$1', [
      order,
      JSON.stringify({
        paid: true,
        currency: 'BRL',
        orderId: order,
        amountCents: 200,
        providerPaymentId: order,
      }),
    ]);
};
const late = await charge(pending.order_id);
await rpc('pdv_cancel_pix_sale', [pending.order_id, 'Teste']);
await late();
await fails('RETURN_NOT_ALLOWED', () => find(pending));
await db.exec('alter table orders disable trigger user');
for (const [field, code] of [
  ["origin='app'", 'RETURN_NOT_ALLOWED'],
  ["origin='table'", 'RETURN_NOT_ALLOWED'],
  ["origin='pos',created_at=now()-interval '31 days'", 'RETURN_WINDOW_EXPIRED'],
]) {
  await q('update orders set ' + field + ' where id=$1', [sale.order_id]);
  await fails(code, () => find(sale));
}
await db.exec('alter table orders enable trigger user');
await q('update tenant_modules set enabled=false where tenant_id=$1', [T]);
await fails('PDV_V2_DISABLED', () => find(sale));
await q('update tenant_modules set enabled=true where tenant_id=$1', [T]);
await close(0);
assert.equal(await visible(CASHIER), 0);
await fails('CASH_SESSION_CLOSED', () => rpc('pdv_list_returns'));
done();
