import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const read = (f) => readFileSync(f, 'utf8').replaceAll('\r', '');
const live = read('docs/pdv/codex/E27_live_definitions_staging.sql');
const up = read('supabase/migrations/20261222000100_pdv_e27_commission.sql');
const down = read(
  'supabase/rollback/20261222000100_pdv_e27_commission_down.sql',
);
const db = new PGlite();
const scalar = async (sql, args = []) =>
  Object.values((await db.query(sql, args)).rows[0])[0];
const id = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
const [tenant, owner, cashier, other, reg] = [1, 2, 3, 4, 5].map(id);
const tables = [
  'orders',
  'order_items',
  'pdv_returns',
  'pdv_return_items',
  'staff_profiles',
].map((name) => {
  const cols = live
    .split('-- public.' + name + '  rls')[1]
    .split('--   colunas: ')[1]
    .split('\n')[0];
  return (
    'create table ' +
    name +
    '(' +
    cols
      .split('; ')
      .map((c) => c.split(' NOT NULL')[0].split(' DEFAULT')[0])
      .join(',') +
    ');'
  );
});
const functions = [
  'e23_channel',
  'report_sales',
  '_pdv_operator_name',

  '_store_role_defaults',
  '_store_user_permission',
  'has_store_permission',
].map((name) => {
  const start = live.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
  return (
    live.slice(
      start,
      live.indexOf('$function$', live.indexOf('$function$', start) + 10) + 10,
    ) + ';'
  );
});
await db.exec(`
create schema private; create schema auth;
create role anon; create role authenticated; create role service_role;
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create table tenants(id uuid primary key,status text);
create table tenant_users(user_id uuid,tenant_id uuid,status text,role_id text);
create table store_role_permissions(tenant_id uuid,role text,permission text,enabled boolean);
create function _store_tool_enabled(uuid,text) returns boolean language sql as $$select false$$;
insert into tenants values ('${tenant}','ACTIVE'),('${other}','ACTIVE');
insert into tenant_users values ('${owner}','${tenant}','ACTIVE','OWNER'),('${cashier}','${tenant}','ACTIVE','CASHIER'),
('${other}','${other}','ACTIVE','OWNER'),('${id(11)}','${tenant}','ACTIVE','MANAGER');
create table users(id uuid,name text,avatar_url text);
create table roles(id text,name text);
insert into roles values ('CASHIER','Caixa'),('MANAGER','Gerente'),('OWNER','Dono');
create table private.pdv_e26_restore(signature text);
create table pdv_sale_payments(tenant_id uuid,order_id uuid,method text,amount numeric);
create table products(id uuid,tenant_id uuid,category_id uuid,image_url text,name text);
create table categories(id uuid,tenant_id uuid,name text);
create table pdv_registers(id uuid,tenant_id uuid,number integer,name text);
create table pdv_cash_sessions(id uuid,tenant_id uuid,register_id uuid,opened_at timestamptz);
${tables.join('\n')}
${functions.join('\n')}
set timezone='America/Sao_Paulo';
set test.uid='${owner}';
insert into staff_profiles(tenant_id,user_id,display_name,avatar_url) values ('${tenant}','${cashier}','Ana','avatar');
insert into orders(id,tenant_id,created_at,order_number,total_amount,subtotal,delivery_fee,status,awaiting_online_payment,operator_id,waiter_id,origin,register_id,customer_name)
select gen_random_uuid(),'${tenant}',current_date+time '23:30',n,95,100,5,case when n=5 then 'CANCELLED' else 'READY' end,n=6,
case when n=1 then '${cashier}'::uuid when n=2 then '${owner}'::uuid end,
case when n in(1,3) then '${id(11)}'::uuid end,'pos',case when n=1 then '${reg}'::uuid end,'PRIVATE'
from generate_series(1,6)n;
`);
await db.exec(up);
const run = (sql) => scalar(`select ${sql}`);
const t = `'${tenant}'`;
const dates = t + ',current_date,current_date+1';
const report = (f = {}) =>
  run(`report_commission(${dates},'${JSON.stringify(f)}')`);
const list = `list_commission_rules(${t})`;
const detail = `report_commission_detail(${dates},'${cashier}')`;
const save = (target, rate, day = 0, base = 'NET_SALES', fee = false) =>
  run(
    `save_commission_rule(${t},${target},${rate},'${base}',${fee},current_date+${day})`,
  );
const def = "'DEFAULT',null",
  staff = `'STAFF','${cashier}'`,
  role = "'ROLE','MANAGER'";
assert.equal((await report()).by_staff[0].rule_label, 'sem regra');
await save(def, 1);
await save(role, 2);
await save("'ROLE','CASHIER'", 3);
await save(staff, 5);
const r = await report();
assert.deepEqual(
  r.by_staff.map((x) => x.commission),
  [4.5, 1.8, 0.9],
);
assert.equal(r.kpis.unassigned_sales, 90);
assert.equal(r.kpis.orders, 3);
assert.equal(r.by_staff[0].avatar, 'avatar');
assert.doesNotMatch(JSON.stringify(r), /PRIVATE|email|phone|cpf|customer/i);
const sales = await run(`report_sales(${dates})`);
assert.equal(
  r.by_staff.reduce((a, b) => a + b.base, 0) + r.kpis.unassigned_sales,
  sales.kpis.revenue - 20,
);
const filters = {
  operator_id: cashier,
  register_id: reg,
  channel: 'MESA',
  role: 'CASHIER',
};
for (const [key, v] of Object.entries(filters))
  assert.equal(
    (await report({ [key]: v })).kpis.orders,
    key === 'channel' ? 2 : 1,
  );
assert.equal((await report(filters)).kpis.commission, 4.5);
assert.equal((await run(detail)).rows[0].commission, 4.5);
await save(staff, 5, 0, 'GROSS', true);
assert.equal((await report(filters)).kpis.base, 105);
await save(staff, 5, 0, 'GROSS');
assert.equal((await report(filters)).kpis.base, 100);
await save(staff, 5.5);
const future = await save(staff, 8, 3);
await save(staff, 7, 1);
const rules = (await run(list)).rules.filter((x) => x.scope === 'STAFF');
assert.deepEqual(
  rules.map((x) => x.valid_to),
  [await run('current_date::text'), await run('(current_date+2)::text'), null],
);
await run(`end_commission_rule(${t},'${future.id}',current_date)`);
assert.equal((await run(list)).rules.length, 5);
assert.equal((await report(filters)).kpis.commission, 4.95);
await db.exec(`insert into pdv_returns(id,tenant_id,order_id,created_at,kind,total_amount)
select gen_random_uuid(),tenant_id,id,current_date+1,k,10 from orders cross join (values('RETURN'),('EXCHANGE')) v(k) where order_number=1`);
const next = t + ',current_date+1,current_date+2';
const refunds = await run(`report_commission(${next})`);
assert.equal(refunds.kpis.commission, -1.1);
const combined = t + ',current_date,current_date+2';
const both = await run(`report_commission(${combined})`);
const net = await run(`report_sales(${combined})`);
assert.equal(
  both.kpis.base + both.kpis.unassigned_sales,
  net.kpis.net_revenue - 20,
);
assert.equal(
  Number(
    (both.kpis.gross_commission - both.kpis.returns_commission).toFixed(2),
  ),
  both.kpis.commission,
);
assert.equal(both.kpis.returns, 2);
assert.equal(refunds.kpis.orders, 0);
assert.equal(refunds.series.length, 24);
assert.equal(refunds.delta.orders, -100);

assert.equal(refunds.by_staff[0].user_id, cashier);
assert.equal(
  (await run(`report_commission_detail(${next},'${cashier}')`)).rows.reduce(
    (a, b) => a + b.commission,
    0,
  ),
  -1.1,
);
await assert.rejects(save(def, 2, -1), /INVALID_DATE/);
await assert.rejects(save(def, 101), /INVALID_PERCENT/);
for (const bad of ['OWNER', 'UNKNOWN'])
  await assert.rejects(save(`'ROLE','${bad}'`, 2), /INVALID_SCOPE/);
await assert.rejects(save(`'STAFF','${other}'`, 2), /STAFF_NOT_IN_STORE/);
for (const f of [
  { bad: true },
  { operator_id: 'x' },
  { page: '1' },
  { channel: null },
])
  await assert.rejects(report(f), /INVALID_FILTER/);
for (const d of [-1, 367])
  await assert.rejects(
    run(`report_commission(${t},current_date,current_date+${d})`),
    /INVALID_PERIOD/,
  );
// A past start may only be shortened from today onwards.
await db.exec(
  "update commission_rules set valid_from=current_date-4 where scope='DEFAULT'",
);
await save(def, 9);
const past = (await run(list)).history[0];
assert.equal(past.percent, 1);
assert.equal(past.valid_to, await run('(current_date-1)::text'));
await assert.rejects(
  run(`end_commission_rule(${t},'${past.id}',current_date)`),
  /INVALID_DATE/,
);
await db.exec('set role authenticated');
await assert.rejects(
  db.exec('select * from commission_rules'),
  /permission denied/,
);
for (const who of [id(11), cashier, other, '', 'anon']) {
  await db.exec(who === 'anon' ? 'set role anon' : `set test.uid='${who}'`);
  const blocked = [
    list,
    `save_commission_rule(${t},${def},1,'GROSS',false,current_date)`,
    `end_commission_rule(${t},null,current_date)`,
  ];
  if (who === id(11)) {
    await report();
    await run(detail);
  } else blocked.push(detail, `report_commission(${dates})`);
  for (const sql of blocked)
    await assert.rejects(run(sql), /FORBIDDEN|permission denied/);
}
await db.exec('reset role');
await assert.rejects(db.exec(down), /E27 has rules/);
await db.exec('rollback; truncate commission_rules');
await db.exec(down);
assert.equal(await run("to_regclass('commission_rules')"), null);
await db.exec(up);
await db.exec('grant execute on function list_commission_rules(uuid) to anon');
await assert.rejects(db.exec(down), /E27 drift/);
await db.exec(
  'rollback; revoke execute on function list_commission_rules(uuid) from anon',
);
await db.exec(down);
await db.exec(up);
await db.close();
