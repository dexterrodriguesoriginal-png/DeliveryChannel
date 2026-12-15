import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const read = (f) => readFileSync(f, 'utf8').replaceAll('\r', '');
const live = read('docs/pdv/codex/E28_live_definitions_staging.sql');
function definition(name) {
  const start = live.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
  assert.ok(start >= 0);
  const end = live.indexOf(
    '$function$',
    live.indexOf('AS $function$', start) + 5,
  );
  return live.slice(start, end + 10) + ';';
}
const base = '20261223000100_pdv_e28_report_stock';
const up = read('supabase/migrations/' + base + '.sql'),
  down = read('supabase/rollback/' + base + '_down.sql');
const id = (n) =>
  "'00000000-0000-0000-0000-" + String(n).padStart(12, '0') + "'";
const [t, p, l, c] = [1, 2, 3, 4].map(id);
const scalar = async (sql) => (await db.query('select ' + sql)).rows[0].v;
const run = (sql) => db.exec(sql);
const args = t + ",'2026-01-01 03:00Z','2026-01-04 03:00Z'";
const report = (filters = {}) =>
  scalar('report_stock(' + args + ",'" + JSON.stringify(filters) + "') v");
const detail = () => scalar('report_stock_detail(' + args + ',' + p + ') v');
const low = () => scalar('stock_low_summary(' + t + ') v');
try {
  await run(`create role anon;create role authenticated;create role service_role;
create schema private;create schema auth;create table private.pdv_e27_restore(i int);
create function auth.uid() returns uuid language sql as $$select case current_setting('test.actor') when 'owner' then ${t}::uuid when 'cashier' then ${id(10)}::uuid when 'operator' then ${id(11)}::uuid when 'manager' then ${id(12)}::uuid end$$;
create function _store_tool_enabled(uuid,text) returns boolean language sql as $$select false$$;
create table tenant_users(tenant_id uuid,user_id uuid,role_id text,status text);
insert into tenant_users values (${t},${t},'OWNER','ACTIVE'),(${t},${id(10)},'CASHIER','ACTIVE'),(${t},${id(11)},'OPERATOR','ACTIVE'),(${t},${id(12)},'MANAGER','ACTIVE');
create table store_role_permissions(tenant_id uuid,role text,permission text,enabled boolean);
set test.actor='owner';
create table tenants(id uuid,category text,status text default 'ACTIVE');
${['_store_role_defaults', '_store_user_permission', 'has_store_permission', '_stock_staff'].map(definition).join('\n')}
create table products(id uuid,tenant_id uuid,name text,stock_unit text,stock_quantity numeric,min_stock numeric,safety_stock numeric,track_lots boolean,stock_is_resale boolean,is_active boolean,cost_price numeric,sku text,image_url text,price numeric,category_id uuid);
create table categories(id uuid,tenant_id uuid,name text);
create table stock_locations(id uuid,tenant_id uuid,name text,active boolean,is_default boolean,created_at timestamptz);
create table stock_reservations(tenant_id uuid,product_id uuid,location_id uuid,quantity numeric,status text);
create table stock_blocks(like stock_reservations);
create table stock_incoming(like stock_reservations);
create table stock_lots(id uuid,tenant_id uuid,product_id uuid,lot_code text);
create table orders(id uuid,tenant_id uuid,order_number int);
create table owner_notifications(id uuid);
create table inventory_movements(tenant_id uuid,product_id uuid,location_id uuid,type text,quantity numeric,previous_stock numeric,new_stock numeric,created_at timestamptz,id uuid default gen_random_uuid(),unit text default 'kg',created_by_name text,reason text default repeat('x',140),lot_id uuid,order_id uuid);
create view stock_location_balances as ${live.split('-- public.stock_location_balances (VIEW)')[1].split('--   definição: ')[1].split('\n')[0]};
${definition('stock_dashboard')}
insert into tenants values(${t},'TEST');
insert into categories values(${c},${t},'Cat');
insert into stock_locations values(${l},${t},'A',true,true,'2025-01-01');
insert into products select i,${t},'Item','kg',0,2,0,false,i=${p},i<>${id(7)},5,'123','http://bad',10,${c} from unnest(array[${p}::uuid,${id(5)},${id(6)},${id(7)}]) i;
insert into inventory_movements(tenant_id,product_id,location_id,type,quantity,previous_stock,new_stock,created_at) values
${[
  ['OPENING_BALANCE', 8, 8, 8],
  ['RECEIPT', 1, 8, 9],
  ['VENDA', -3, 9, 6],
  ['SALE', 0, 6, 6],
  ['CANCEL_RELEASE', 0, 6, 6],
  ['PERDA', -1, 6, 5],
  ['RESERVATION', -2, 5, 3],
]
  .map(
    ([type, q, a, b], i) =>
      `(${t},${p},${l},'${type}',${q},${a},${b},'2026-01-02 0${i}:00Z')`,
  )
  .join(',')},
(${t},${id(6)},${l},'OPENING_BALANCE',2.001,2.001,2.001,'2026-01-01'),
(${t},${id(7)},${l},'OPENING_BALANCE',4,4,4,'2026-01-01');
insert into stock_reservations values(${t},${p},${l},2,'ACTIVE');
insert into stock_blocks values(${t},${p},${l},1,'ACTIVE');`);
  await run(up);
  for (const key of ['product_id', 'category_id', 'location_id']) {
    const empty = await report({ [key]: id(99).slice(1, -1) });
    assert.equal(empty.count, 0);
    assert.deepEqual(empty.products, []);
  }
  await assert.rejects(run(up), /PRECONDITION_FAILED/);
  await run('rollback');
  const data = await report(),
    k = data.kpis,
    s = await scalar('stock_dashboard(' + t + ")->'summary' v");
  assert.deepEqual(
    [k.inventory_value, k.active_skus, k.below_minimum],
    [s.inventoryValue, s.activeSkus, s.criticalStock],
  );
  assert.deepEqual(
    data.products.map((x) => x.status),
    ['BELOW_MINIMUM', 'OUT_OF_STOCK', 'OK'],
  );
  assert.deepEqual(
    data.products.map((x) => x.coverage_days),
    [2, null, null],
  );
  const row = data.products[0];
  assert.deepEqual(
    [row.physical, row.reserved, row.blocked, row.available],
    [5, 2, 1, 2],
  );
  assert.deepEqual(
    [k.entries_qty, k.sales_qty, k.losses_value, k.returns_qty],
    [1, 3, 5, 0],
  );
  assert.equal(data.series[0].stamp.slice(0, 10), '2026-01-01');
  assert.equal(data.series[0].sales, 3);
  assert.equal(data.series[1].losses, 1);
  const hourly = await scalar(
    'report_stock(' + t + ",'2026-01-02 02:00Z','2026-01-02 04:00Z') v",
  );
  assert.equal(hourly.grain, 'hour');
  assert.equal(hourly.series[0].stamp, '2026-01-01T23:00:00');
  assert.equal(hourly.series[1].stamp, '2026-01-02T00:00:00');
  const { rows, totals } = await detail();
  assert.equal(rows[0].reason.length, 120);
  assert.equal(rows.at(-1).quantity, 8);
  assert.equal(totals.RESERVATION, -2);
  const physical = rows.filter(
    (r) => !['OPENING_BALANCE', 'RESERVATION'].includes(r.type),
  );
  assert.equal(
    physical.reduce((a, r) => a + r.quantity, 0),
    physical[0].new_stock - physical.at(-1).previous_stock,
  );
  assert.equal(row.physical, rows[0].new_stock + row.reserved);
  assert.doesNotMatch(JSON.stringify(data), /customer|reason|http:/i);
  const filters = {
    product_id: row.id,
    category_id: row.category_id,
    location_id: row.location_id,
    status: 'BELOW_MINIMUM',
    movement_group: 'SALE',
  };
  for (const [key, value] of Object.entries(filters))
    assert.ok((await report({ [key]: value })).count);
  assert.equal((await report(filters)).count, 1);
  assert.equal((await report(filters)).kpis.entries_qty, 0);
  assert.equal((await report({ status: 'OK' })).count, 1);
  for (const filter of [
    { bad: true },
    { page: '2' },
    { status: null },
    { product_id: 'bad' },
  ])
    await assert.rejects(report(filter), /INVALID_FILTER/);
  for (const end of ['2028', '2025'])
    await assert.rejects(
      scalar(`report_stock(${t},'2026-01-01','${end}-01-01') v`),
      /INVALID_PERIOD/,
    );
  await run("set test.actor='operator'");
  await assert.rejects(report(), /FORBIDDEN/);
  await assert.rejects(detail(), /FORBIDDEN/);
  const sig = (await low()).signature;
  await run("set test.actor='manager';set role authenticated");
  assert.equal((await report()).count, 3);
  assert.equal((await detail()).count, 7);
  await run("reset role;set test.actor='operator'");
  await run("update tenants set category='SALAO_BARBEARIA'");
  assert.notEqual((await low()).signature, sig);
  for (const actor of ['cashier', 'none', 'owner']) {
    await run("set test.actor='" + actor + "'");
    if (actor === 'owner') assert.equal((await report()).count, 1);
    else await assert.rejects(low(), /FORBIDDEN/);
    for (const sql of [
      'report_stock(' + args + ')',
      'report_stock_detail(' + args + ',' + p + ')',
    ])
      await assert.rejects(
        scalar((actor === 'owner' ? sql.replace(t, id(8)) : sql) + ' v'),
        /FORBIDDEN/,
      );
  }
  await run('set role anon');
  for (const fn of [report, detail, low])
    await assert.rejects(fn(), /permission denied/);
  await run('reset role');
  assert.equal(await scalar('count(*)::int v from owner_notifications'), 0);
  await run(down);
  assert.equal(
    await scalar("to_regclass('e28_movements_tenant_created') v"),
    null,
  );
  assert.equal(await scalar("to_regclass('private.pdv_e28_restore') v"), null);
  assert.equal(
    await scalar(
      "count(*)::int v from pg_proc where proname in ('report_stock','report_stock_detail','stock_low_summary','e28_group','e28_balances')",
    ),
    0,
  );
  await run(up);
  await run('grant execute on function stock_low_summary(uuid) to anon');
  await assert.rejects(run(down), /E28 drift/);
  await run(
    'rollback;revoke execute on function stock_low_summary(uuid) from anon',
  );
  await run(down);
  await run(up);
  console.info('E28 OK');
} catch (e) {
  console.error(e.message, e.where, e.stack?.slice(0, 400));
  process.exitCode = 1;
} finally {
  await db.close();
}
