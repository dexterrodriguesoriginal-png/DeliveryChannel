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
const down = read('supabase/rollback/20261216000100_pdv_e15_pix_down.sql');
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
const confirm = fixture('E15', 'confirm_order_payment');
await db.exec(confirm.replace('Pagamento indisponível', 'Drift'));
const drift = await snapshot();
await resetError(e15, /PRECONDITION_FAILED/);
assert.deepEqual(await snapshot(), drift);
const patched = ['_pdv_cash_expected', '_pdv_e17_card', 'pdv_cash_session_detail', 'pdv_my_cash_summary',
  'pdv_close_cash_session','pos_sale_v3','confirm_order_payment'];
for (const ending of ['\n', '\r\n']) {
  for (const fn of patched) {
    await db.exec(fixture('E15', fn).replaceAll('\n', ending));
  }
  await db.exec(
    'REVOKE ALL ON FUNCTION confirm_order_payment(uuid,jsonb,uuid) FROM PUBLIC; GRANT EXECUTE ON FUNCTION confirm_order_payment(uuid,jsonb,uuid) TO service_role',
  );
  const before = await snapshot();
  await db.exec(e15);
  await db.exec(down);
  assert.deepEqual(await snapshot(), before);
}
await db.exec(e15);
await db.exec('GRANT EXECUTE ON FUNCTION pdv_pending_pix(text) TO anon');
await resetError(down, /ROLLBACK_REFUSED/);
await db.exec('REVOKE EXECUTE ON FUNCTION pdv_pending_pix(text) FROM anon');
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
const fails = (code, fn) => expectErr(code, fn, new RegExp(code));
const admin = (name, args = [], user = MANAGER, tenant = T) =>
  rpc(name, args, user, { device_token: tenant });
const detail = (id) => admin('pdv_cash_session_detail', [id]);
const { id } = await open(CASHIER, P1.device_token, 0);
await open(CASHIER2, P2.device_token, 0);
await open(OTHER_OWNER, PO.device_token, 0);
await fails('permission denied', () => rpc('pdv_pending_pix', [], null));
for(const name of ['pdv_pending_pix','pdv_cancel_pix_sale','pdv_pix_ready']){
  const grants=await one(q(`select has_function_privilege('anon',oid,'EXECUTE') anon,
    has_function_privilege('service_role',oid,'EXECUTE') service,
    has_function_privilege('authenticated',oid,'EXECUTE') operator
    from pg_proc where proname=$1`,[name]));
  assert.deepEqual(grants,{anon:false,service:name==='pdv_pix_ready',operator:name!=='pdv_pix_ready'});
}
await fails('PIX_SPLIT_UNSUPPORTED', () => sell({ payments: [pix(1), cash(1, 1)] }));
const customer = randomUUID();
await q("insert into customers(tenant_id,id,name,total_orders,ltv_amount) values($1,$2,'Cliente',3,10)", [
  T,
  customer,
]);
await q(
  "insert into coupons(tenant_id,code,discount_type,discount_value) values($1,'PERCENT','PERCENTAGE',10)",
  [T],
);
const a = (await sell()).order_id;
assert.equal((await detail(id)).total, 0);
await db.exec('BEGIN');
await q(
  "insert into pdv_sale_payments(tenant_id,order_id,cash_session_id,method,amount,created_by) values($1,$2,$3,'CASH',1,$4)",
  [T, a, id, CASHIER],
);
await assert.rejects(q('select pdv_pix_ready($1)', [a]), /PIX_SPLIT_UNSUPPORTED/);
await db.exec('ROLLBACK');
const cancel = (order) => rpc('pdv_cancel_pix_sale', [order, 'Teste']);
await fails('PIX_PENDING', () => close(0));
await fails('FORBIDDEN', () => rpc('pdv_cancel_pix_sale', [a, 'Teste'], CASHIER2, P2));
assert.equal((await rpc('pdv_pending_pix')).sale.order_id, a);
await q('update tenant_modules set enabled=false where tenant_id=$1', [T]);
await fails('PDV_V2_DISABLED', () => cancel(a));
await q('update tenant_modules set enabled=true where tenant_id=$1', [T]);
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
const pay = await charge(a);
await fails('FORBIDDEN', () => rpc('pdv_cancel_pix_sale', [a, 'Teste'], OTHER_OWNER, PO));
await pay();
await pay();
await fails('PIX_ALREADY_PAID', () => cancel(a));
const c = (await sell({ customer, coupon: 'PERCENT', payments: [pix(1.8)] })).order_id;
await cancel(c);
await cancel(c);
assert.equal((await one(q('select times_used from coupons where tenant_id=$1', [T]))).times_used, 0);
assert.deepEqual(await one(q('select total_orders,ltv_amount::int from customers where id=$1', [customer])), {
  total_orders: 3,
  ltv_amount: 10,
});
const b = (await sell()).order_id;
const late = await charge(b);
await cancel(b);
await cancel(b);
assert.equal(
  (
    await one(
      q("select count(*)::int n from inventory_movements where type='ESTORNO' and reference_id=$1", [b]),
    )
  ).n,
  1,
);
await late();
const card = await detail(id);
assert.match(card.pix_reviews, /^#\d+$/);
assert.equal((await rpc('pdv_pending_pix')).reviews, card.pix_reviews);
assert.equal(card.sale_count, 1);
assert.equal(card.total, 2);
assert.equal(card.expected.PIX, 2);
assert.equal(card.methods.PIX, 2);
assert.equal(card.events.filter((e) => e.kind === 'SALE').length, 1);
assert.equal((await summary()).sale_count, 1);
assert.equal((await one(q('select status from orders where id=$1', [b]))).status, 'CANCELLED');
await resetError(down, /ROLLBACK_REFUSED/);
ok('PIX E15', true);
done();
