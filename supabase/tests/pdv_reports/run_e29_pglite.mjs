import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const read = (p) => readFileSync(p, 'utf8');
const live = read('docs/pdv/codex/E29_live_definitions_staging.sql');
const fn = (name) =>
  live
    .split('CREATE OR REPLACE FUNCTION public.' + name + '(')[1]
    .split('$function$')
    .slice(0, 2)
    .join('$function$');
const tables = read('docs/pdv/codex/E23_live_definitions_staging.sql');
const up = read(
  'supabase/migrations/20261224000100_pdv_e29_report_profitability.sql',
);
const down = read(
  'supabase/rollback/20261224000100_pdv_e29_report_profitability_down.sql',
);
const id = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
const one = async (sql, args = []) =>
  Object.values((await db.query(sql, args)).rows[0])[0];
await db.exec(`
create schema private; create schema auth; create role anon; create role authenticated; create role service_role;
create table private.pdv_e28_restore(signature text);
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create table tenants(id uuid,status text);
create table tenant_users(tenant_id uuid,user_id uuid,status text,role_id text);
create table store_role_permissions(tenant_id uuid,role text,permission text,enabled boolean);
create function _store_tool_enabled(uuid,text) returns boolean language sql as $$select false$$;
insert into tenants values ('${id(1)}','ACTIVE');
insert into tenant_users select '${id(1)}', ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,'ACTIVE',role from unnest(array['OWNER','MANAGER','CASHIER']) with ordinality as u(role,n);
${['orders', 'order_items', 'pdv_returns', 'pdv_sale_payments'].map((t) => 'create table ' + t + '(' + tables.split('-- ' + t + ': ')[1].split('\n')[0] + ');').join('\n')}
create table products(id uuid,tenant_id uuid,category_id uuid,image_url text,name text);
create table categories(id uuid,tenant_id uuid,name text);
create table staff_profiles(tenant_id uuid,user_id uuid,display_name text,avatar_url text);
create table users(id uuid,name text,avatar_url text);
create table pdv_registers(id uuid,tenant_id uuid,number integer,name text);
create table pdv_cash_sessions(id uuid,tenant_id uuid,register_id uuid,opened_at timestamptz);
create table customers(id uuid,tenant_id uuid,name text,phone text,email text,cpf text);
create table product_cost_history(id uuid default gen_random_uuid(),tenant_id uuid,product_id uuid,cost numeric,effective_from timestamptz,source text);
create table pdv_return_items(return_id uuid,order_item_id uuid,quantity numeric,amount numeric,restocked boolean);
${['_store_role_defaults', '_store_user_permission', 'has_store_permission', 'e23_channel', 'report_sales'].map((n) => 'CREATE FUNCTION public.' + n + '(' + fn(n) + '$function$;').join('\n')}
set test.uid='${id(1)}';
insert into customers values ('${id(9)}','${id(1)}','Ana Maria Lima','PRIVATE','PRIVATE','PRIVATE');
insert into products values ('${id(4)}','${id(1)}','${id(5)}','https://example.invalid/a','A');
insert into categories values ('${id(5)}','${id(1)}','B');
insert into product_cost_history(tenant_id,product_id,cost,effective_from,source) values
('${id(1)}','${id(4)}',6,'2026-12-08 13:00Z','backfill'),('${id(1)}','${id(4)}',9,'2026-12-08 15:00Z','update');
insert into orders(id,tenant_id,order_number,created_at,subtotal,discount,delivery_fee,total_amount,customer_id,customer_name,status,awaiting_online_payment,origin,payment_method)
values ${['02:59', '14:00', '16:00', '17:00'].map((time, i) => `('${id(10 + i)}','${id(1)}',${i},'2026-12-08 ${time}Z',${i ? 10 : 30},${i ? 0 : 0.01},1,${i ? 11 : 30.99},${i ? 'null' : "'" + id(9) + "'"},'PRIVATE','READY',false,'pos','PIX')`).join(',')};
insert into order_items(id,order_id,product_id,product_name,quantity,total_price,unit_cost) values
${[0, 1, 2, 3].map((i) => `('${id(20 + i)}','${id(10 + i)}','${id(4)}','A',1,10,${i === 3 ? 8 : 'null'})`).join(',')},
('${id(24)}','${id(10)}','${id(6)}','Zero',1,10,0),('${id(25)}','${id(10)}',null,'Combo',1,10,9);
insert into pdv_returns(id,tenant_id,order_id,total_amount,created_at) values ('${id(30)}','${id(1)}','${id(10)}',5,'2026-12-08 18:00Z'),('${id(31)}','${id(1)}','${id(13)}',5,'2026-12-08 18:00Z');
insert into pdv_return_items values ('${id(30)}','${id(20)}',0.5,5,true),('${id(31)}','${id(23)}',0.5,5,false);
`);
const snapshot = () =>
  one('select jsonb_agg(i order by id) from order_items i');
const before = await snapshot();
await db.exec(up);
const args = [id(1), '2026-12-07 03:00Z', '2026-12-09 03:00Z'];
const query = (f = {}, a = args, name = 'profitability') =>
  one('select report_' + name + '($1,$2,$3,$4)', [...a, f]);
const detail = (a = args) => query(id(4), a, 'profitability_detail');
await db.exec('set role authenticated');
const r = await query();
await db.exec('reset role');
assert.deepEqual((await query({ page: 2 })).rows, []);
assert.equal((await query({}, [args[0], '2026-12-01', args[2]])).grain, 'day');
for (const row of r.rows.filter((x) => x.origin === 'NONE')) {
  assert.equal(row.margin_percent, null);
  assert.equal(row.profit, null);
  assert.equal(row.cost, null);
}
assert.equal(r.rows.find((x) => x.name === 'Combo').product_id, null);
assert.equal(r.rows.find((x) => x.name === 'Zero').product_id, id(6));

const k = r.kpis;
assert.equal(k.revenue, 49.99);
assert.equal(k.cost, 26);
assert.equal(k.profit, 3.99);
assert.equal(k.margin_percent, 13.3);
assert.equal(k.cost_coverage_percent, 60);
assert.equal(k.damaged_cost, 4);
assert.deepEqual(k.coverage_by_origin, {
  ESTIMATED: 4.99,
  HISTORY: 20,
  SALE: 5,
  NONE: 20,
});
assert.equal(
  (await query({}, [args[0], '2026-12-08 17:30Z', '2026-12-08 19:00Z'])).delta
    .revenue,
  -150,
);

assert.equal(k.revenue_without_cost, 20);
assert.equal(k.zero_or_missing_cost_products, 1);
assert.equal(r.low_margin.length, 1);
assert.equal((await query({ low_margin: 10 })).low_margin.length, 0);
assert.equal(r.series[0].name, '07/12/2026 23:00');
const d = await detail();
assert.deepEqual(
  d.rows.slice(2).map((x) => [x.unit_cost, x.origin]),
  [
    [8, 'SALE'],
    [9, 'HISTORY'],
    [6, 'HISTORY'],
    [6, 'ESTIMATED'],
  ],
);
assert.equal(d.rows.at(-1).revenue, 9.99);
assert.deepEqual(
  d.rows.slice(0, 2).map((x) => x.cost),
  [-3, 0],
);
assert.equal(
  (await detail([args[0], '2026-12-08 17:30Z', args[2]])).totals.profit,
  -7,
);
for (const view of ['PRODUCT', 'CATEGORY', 'CUSTOMER', 'PERIOD']) {
  const v = await query({ view });
  assert.equal(v.rows.reduce((n, x) => n + x.revenue, 0).toFixed(2), '49.99');
  if (view === 'CUSTOMER') {
    assert.deepEqual(v.rows.map((x) => x.name).sort(), [
      'Ana L.',
      'Sem cadastro',
    ]);
    assert.doesNotMatch(
      JSON.stringify(v),
      /PRIVATE|Lima|Maria|phone|email|cpf/,
    );
  }
}
const channel = 'BALCAO_PDV',
  category_id = id(5),
  product_id = id(4);
for (const f of [{}, { channel }]) {
  const sales = (await query(f, args, 'sales')).kpis;
  assert.equal(k.revenue + 4, sales.net_revenue);
  assert.equal(k.revenue + 4 + k.returns_revenue, sales.revenue);
  assert.equal(k.returns_revenue, sales.returns);
}
for (const f of [
  { category_id },
  { product_id },
  { category_id, product_id, channel },
])
  assert.equal((await query(f)).kpis.revenue, 29.99);
assert.equal((await query({ channel: 'MESA' })).count, 0);
for (const f of [
  { bad: 1 },
  { page: 0 },
  { page: 1.5 },
  { low_margin: -1 },
  { low_margin: 101 },
  { low_margin: '1' },
  { product_id: 'bad' },
  { view: null },
])
  await assert.rejects(query(f), /INVALID_FILTER/);
for (const end of ['2025-01-01', '2028-01-01', 'infinity'])
  await assert.rejects(query({}, [args[0], args[1], end]), /INVALID_PERIOD/);
await assert.rejects(query({}, [id(8), ...args.slice(1)]), /FORBIDDEN/);
for (const user of [id(2), id(3), '']) {
  await db.exec("set test.uid='" + user + "'");
  await assert.rejects(query(), /FORBIDDEN/);
  await assert.rejects(detail(), /FORBIDDEN/);
}
await db.exec('set role anon');
await assert.rejects(query(), /permission denied/);
await db.exec('reset role');
assert.deepEqual(await snapshot(), before);
await db.exec(down);
assert.equal(await one("select to_regclass('private.pdv_e29_restore')"), null);
assert.equal(
  await one(
    "select count(*) from pg_proc where proname like 'report_profitability%' or proname like 'e29_%'",
  ),
  0,
);
await db.exec(up);
await db.exec('begin; grant execute on function report_profitability to anon');
await assert.rejects(db.exec(down), /E29 drift/);
await db.exec('rollback');
await db.exec(down);
await db.exec(up);
// The cost in force at the sale wins even when it is zero or unknown: an older positive cost is never borrowed.
await db.exec("set test.uid='" + id(1) + "'");
await db.exec("insert into product_cost_history(tenant_id,product_id,cost,effective_from,source) values ('" + id(1) + "','" + id(7) + "',5,'2026-12-08 13:00Z','backfill'),('" + id(1) + "','" + id(7) + "',0,'2026-12-08 13:30Z','update'),('" + id(1) + "','" + id(7) + "',null,'2026-12-08 13:40Z','update')");
await db.exec("insert into orders(id,tenant_id,order_number,created_at,subtotal,discount,delivery_fee,total_amount,status,awaiting_online_payment,origin,payment_method) values ('" + id(40) + "','" + id(1) + "',40,'2026-12-08 13:35Z',10,0,0,10,'READY',false,'pos','PIX'),('" + id(41) + "','" + id(1) + "',41,'2026-12-08 13:45Z',10,0,0,10,'READY',false,'pos','PIX'),('" + id(42) + "','" + id(1) + "',42,'2026-12-08 13:10Z',10,0,0,10,'READY',false,'pos','PIX')");
await db.exec("insert into order_items(id,order_id,product_id,product_name,quantity,total_price,unit_cost) values ('" + id(50) + "','" + id(40) + "','" + id(7) + "','Z',1,10,null),('" + id(51) + "','" + id(41) + "','" + id(7) + "','Z',1,10,null),('" + id(52) + "','" + id(42) + "','" + id(7) + "','Z',1,10,null)");
const z = await one('select report_profitability_detail($1,$2,$3,$4)', [...args, id(7)]);
assert.deepEqual(z.rows.map((x) => [x.order_number, x.origin, x.unit_cost, x.cost]), [[41, 'NONE', null, null], [40, 'NONE', null, null], [42, 'HISTORY', 5, 5]]);
await db.close();
console.info('E29 OK');
