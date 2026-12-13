import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const read = (file) => readFileSync(file, 'utf8');
const live = read('docs/pdv/codex/E23_live_definitions_staging.sql');
const up = read('supabase/migrations/20261220000100_pdv_e23_report_sales.sql');
const down = read(
  'supabase/rollback/20261220000100_pdv_e23_report_sales_down.sql',
);
const id = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
const tenant = id(1),
  owner = id(2),
  cashier = id(3);
const scalar = async (sql, args = []) =>
  Object.values((await db.query(sql, args)).rows[0])[0];
await db.exec(`
create schema auth; create schema private;
create role authenticated; create role anon; create role service_role;
create table private.pdv_e22_restore(signature text);
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create function has_tenant_role(uuid,uuid,text[]) returns boolean language sql as $$select $1='${owner}' and $2='${tenant}'$$;
create function _store_user_permission(uuid,uuid,text) returns boolean language sql as $$select public.has_tenant_role($1,$2,null) and $3='view_reports'$$;
${['orders', 'order_items', 'pdv_returns', 'pdv_sale_payments']
  .map(
    (t) =>
      'create table ' +
      t +
      '(' +
      live
        .split('-- ' + t + ': ')[1]
        .split('\n')[0]
        .replace(', unit_cost numeric', '') +
      ');',
  )
  .join('\n')}
create table products(id uuid,tenant_id uuid,category_id uuid,image_url text,name text);
create table categories(id uuid,tenant_id uuid,name text);
create table staff_profiles(tenant_id uuid,user_id uuid,display_name text,avatar_url text);
create table users(id uuid,name text,avatar_url text);
create table pdv_registers(id uuid,tenant_id uuid,number integer,name text);
create table pdv_cash_sessions(id uuid,tenant_id uuid,register_id uuid,opened_at timestamptz);
${live.slice(live.indexOf('CREATE OR REPLACE FUNCTION public.get_tenant_reports_summary'), live.indexOf('CREATE OR REPLACE FUNCTION public.has_tenant_permission'))}
insert into orders(id,tenant_id,created_at,order_number,total_amount,status,awaiting_online_payment,payment_method,origin,fulfillment_type,customer_name,customer_email,customer_phone,delivery_address)
select ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
case when n=15 then '${id(9)}' else '${tenant}' end::uuid,
case when n=14 then '2026-05-01 02:59Z' else '2026-05-01 03:00Z' end::timestamptz,n,n,
case when n=12 then 'CANCELLED' else 'READY' end,n=13,'PIX','storefront','DELIVERY','PRIVATE','PRIVATE','PRIVATE','PRIVATE'
from generate_series(10,15)n;
update orders set register_id='${id(4)}',cash_session_id='${id(5)}',operator_id='${owner}',origin='pos',payment_method='DEBIT_CARD' where order_number=10;
insert into staff_profiles values ('${tenant}','${owner}','Ana',null),('${id(9)}','${owner}','PRIVATE',null);
insert into products values ('${id(6)}','${tenant}','${id(7)}','  ','Suco');
insert into categories values ('${id(7)}','${tenant}','Bebidas');
insert into order_items(order_id,product_id,product_name,quantity,total_price) values ('${id(10)}','${id(6)}','Suco',2,10);
insert into pdv_sale_payments(tenant_id,order_id,method,amount,change_amount) values
('${tenant}','${id(10)}','CASH',4,2),('${tenant}','${id(10)}','PIX',6,0);
insert into pdv_returns(tenant_id,order_id,total_amount,created_at) values ('${tenant}','${id(14)}',3,'2026-05-01 04:00Z');
set test.uid='${owner}';
`);
const dates = "'2026-05-01 03:00Z','2026-05-02 03:00Z'";
const report = (filters = {}, t = tenant) =>
  scalar('select report_sales($1,' + dates + ',$2)', [
    t,
    JSON.stringify(filters),
  ]);
await db.exec(up);
await db.exec('set role authenticated');
const r = await report();
const s = await scalar('select get_tenant_reports_summary($1,' + dates + ')', [
  tenant,
]);
assert.deepEqual(
  [r.kpis.revenue, r.kpis.orders, r.kpis.average_ticket],
  [s.totalRevenue, s.totalOrders, s.averageTicket],
);
assert.deepEqual(
  [
    r.kpis.revenue,
    r.kpis.orders,
    r.kpis.returns,
    r.kpis.net_revenue,
    r.delta.revenue,
  ],
  [21, 2, 3, 18, 50],
);
assert.equal(r.series[0].stamp, '2026-05-01T00:00:00');
assert.equal(r.series[0].revenue, 21);
assert.equal(r.top_products[0].photo, null);
assert.equal(r.operators[0].name, 'Ana');
assert.doesNotMatch(
  JSON.stringify(r),
  /PRIVATE|customer_|phone|email|address|cpf/i,
);
assert.deepEqual(r.by_payment, [
  { method: 'PIX', revenue: 17 },
  { method: 'CASH', revenue: 4 },
]);
const filters = {
  register_id: id(4),
  operator_id: owner,
  cash_session_id: id(5),
  product_id: id(6),
  category_id: id(7),
  channel: 'BALCAO_PDV',
  payment_method: 'CASH',
};
for (const [key, value] of Object.entries(filters))
  assert.equal((await report({ [key]: value })).kpis.revenue, 10, key);
assert.equal((await report(filters)).kpis.revenue, 10);
assert.equal((await report({ payment_method: 'DEBIT_CARD' })).kpis.orders, 0);
assert.deepEqual((await report({ page: 2 })).detail, []);
for (const bad of [
  { unknown: 1 },
  { page: '1' },
  { page: 0 },
  { channel: null },
  { product_id: 2 },
  { payment_method: [] },
  [],
])
  await assert.rejects(report(bad), /INVALID_FILTER/);
await assert.rejects(
  scalar("select report_sales($1,'2025-01-01','2026-01-03')", [tenant]),
  /INVALID_PERIOD/,
);
await assert.rejects(report({}, id(9)), { code: '42501' });
for (const user of [cashier, id(9), '']) {
  await db.exec("set test.uid='" + user + "'");
  await assert.rejects(report(), /FORBIDDEN/);
}
for (const role of ['anon', 'service_role']) {
  await db.exec('reset role; set role ' + role);
  await assert.rejects(report(), /permission denied/);
}
await db.exec('reset role');
for (const [a, b, c, d, e, channel] of [
  [owner, owner, null, 'pos', 'DELIVERY', 'TOTEM'],
  [null, owner, null, 'pos', 'PICKUP', 'MESA'],
  [null, null, owner, 'pos', 'PICKUP', 'MESA'],
  [null, null, null, 'pos', 'DINE_IN', 'MESA'],
  [null, null, null, 'pos', 'DELIVERY', 'BALCAO_PDV'],
  [null, null, null, null, 'DELIVERY', 'DELIVERY'],
  [null, null, null, null, 'PICKUP', 'RETIRADA'],
  [null, null, null, null, null, 'OUTROS'],
])
  assert.equal(
    await scalar('select e23_channel($1,$2,$3,$4,$5)', [a, b, c, d, e]),
    channel,
  );
// Same timestamp on every row tests the ordering tie-breaker used by CSV.
await db.exec(`
  set test.uid='${owner}';
  insert into orders(id,tenant_id,created_at,order_number,total_amount,status,awaiting_online_payment,payment_method)
  select gen_random_uuid(),'${tenant}','2026-05-01 03:00Z',n,1,'READY',false,'PIX'
  from generate_series(100,149)n;
`);
const first = await report();
const second = await report({ page: 2 });
assert.equal(first.detail.length, 50);
assert.equal(second.detail.length, 2);
assert.deepEqual(first.kpis, second.kpis);
assert.equal(
  new Set([...first.detail, ...second.detail].map((row) => row.order_number))
    .size,
  52,
);
await db.exec('grant execute on function public.report_sales to anon');
await assert.rejects(db.exec(down), /E23 drift/);
await db.exec(
  'rollback; revoke execute on function public.report_sales from anon',
);
await db.exec(down);
assert.equal(
  await scalar(
    "select count(*) from pg_class where relname like 'e23_%' or relname='pdv_e23_restore'",
  ),
  0,
);
assert.equal(
  await scalar(
    "select count(*) from pg_proc where proname in ('report_sales','e23_channel')",
  ),
  0,
);
await db.exec(up);
await db.close();
