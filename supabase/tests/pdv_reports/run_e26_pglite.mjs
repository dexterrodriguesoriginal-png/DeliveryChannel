import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const read = (f) => readFileSync(f, 'utf8').replaceAll('\r', '');
const live = read('docs/pdv/codex/E26_live_definitions_staging.sql');
const up = read('supabase/migrations/20261221000100_pdv_e26_report_cash.sql');
const down = read(
  'supabase/rollback/20261221000100_pdv_e26_report_cash_down.sql',
);
const db = new PGlite();
const scalar = async (sql, args = []) =>
  Object.values((await db.query(sql, args)).rows[0])[0];
const id = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
const [tenant, owner, cashier, other, reg, closed, open, done] = [
  1, 2, 3, 4, 5, 6, 7, 8,
].map(id);
const tables = [
  'pdv_cash_sessions',
  'pdv_cash_movements',
  'pdv_registers',
  'staff_profiles',
].map((name) => {
  const cols = live
    .split('-- ' + name + ' (staging')[1]
    .split('--   colunas: ')[1]
    .split('\n')[0];
  return (
    'create table ' +
    name +
    '(' +
    cols
      .split('; ')
      .map((c) => c.split(' NOT NULL')[0])
      .join(',') +
    ');'
  );
});
const functions = [
  '_pdv_operator_name',
  '_pdv_cash_expected',
  '_pdv_cash_session_json',
  '_pdv_e17_card',
  '_store_role_defaults',
  '_store_user_permission',
  'has_store_permission',
].map((name) => {
  const start = live.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
  return live.slice(start, live.indexOf('$function$\n;', start) + 12);
});
await db.exec(`
create schema private; create schema auth;
create role anon; create role authenticated; create role service_role;
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create table tenants(id uuid,status text);
create table tenant_users(user_id uuid,tenant_id uuid,status text,role_id text);
create table store_role_permissions(tenant_id uuid,role text,permission text,enabled boolean);
create function _store_tool_enabled(uuid,text) returns boolean language sql as $$select false$$;
insert into tenants values ('${tenant}','ACTIVE'),('${other}','ACTIVE');
insert into tenant_users values ('${owner}','${tenant}','ACTIVE','OWNER'),('${cashier}','${tenant}','ACTIVE','CASHIER'),
('${other}','${other}','ACTIVE','OWNER'),('${id(11)}','${tenant}','ACTIVE','MANAGER');
create table users(id uuid,name text);
create table orders(id uuid,origin text,payment_method text,status text,payment_status text);
create table private.pdv_e6_receipts(order_id uuid, summary jsonb);
create table pdv_returns(session_id uuid);
create table pdv_sale_payments(id uuid);
create table pdv_approvals(session_id uuid,token_hash text);
${tables.join('\n')}
create view private.pdv_settled_movements as
${live.split('-- private.pdv_settled_movements (VIEW')[1].split('--   definição:\n')[1].split('\n--\n')[0].replace(/^--/gm, '')}
${functions.join('\n')}
insert into staff_profiles(tenant_id,user_id,display_name,phone) values ('${tenant}','${owner}','Ana','SECRET'),('${other}','${owner}','SECRET',null);
insert into pdv_registers(id,tenant_id,number,name) values ('${reg}','${tenant}',1,'Loja'),('${id(10)}','${tenant}',2,'Rua'),('${other}','${other}',3,'SECRET');
insert into pdv_cash_sessions(id,tenant_id,register_id,operator_id,opened_at,closed_at,status,opening_float,difference) values
('${closed}','${tenant}','${reg}','${owner}','2026-05-01 03:00Z','2026-05-01 07:00Z','CLOSED',10,'{"CASH":-2}'),
('${open}','${tenant}','${id(10)}','${cashier}','2026-05-01 04:00Z',null,'OPEN',0,null),
('${done}','${tenant}','${reg}','${cashier}','2026-05-01 09:00Z','2026-05-01 10:00Z','RECONCILED',0,'{"CASH":3}'),
('${other}','${other}','${other}','${owner}','2026-05-01 03:00Z',null,'OPEN',0,null);
insert into orders values ('${id(20)}','pos','PIX','CANCELLED','PAID'),('${id(21)}','pos','PIX','READY','PENDING');
insert into pdv_cash_movements(tenant_id,session_id,kind,method,amount,order_id,created_at)
select '${tenant}', '${closed}',k,m,a,o::uuid,'2026-05-01 03:00Z' from (values
('OPENING','CASH',10,null),('SALE','CASH',5,'${id(22)}'),('SALE','PIX',7,'${id(22)}'),
('SUPPLY','CASH',4,null),('WITHDRAWAL','CASH',3,null),('REFUND','CASH',2,null),('ADJUSTMENT','CASH',-1,null),
('SALE','PIX',99,'${id(20)}'),('SALE','PIX',99,'${id(21)}')) x(k,m,a,o);
insert into pdv_cash_movements(tenant_id,session_id,kind,method,amount,created_at) values
('${tenant}','${open}','SALE','CREDIT',8,'2026-05-02 02:59Z'),
('${tenant}','${open}','SALE','CREDIT',9,'2026-05-02 03:00Z'),
('${other}','${other}','SALE','CASH',100,'2026-05-01 03:00Z');
update pdv_cash_sessions set expected=_pdv_cash_expected(id) where status<>'OPEN';
set test.uid='${owner}';
`);
await assert.rejects(db.exec(up), /PRECONDITION_FAILED/);
await db.exec('rollback; create table private.pdv_e23_restore(id int)');
await db.exec(up);
const report = (filters = {}, t = tenant, end = '2026-05-02 03:00Z') =>
  scalar("select report_cash($1,'2026-05-01 03:00Z',$2,$3)", [
    t,
    end,
    JSON.stringify(filters),
  ]);
await db.exec('set role authenticated');
const r = await report();
assert.equal(r.count, 3);
assert.doesNotMatch(JSON.stringify(r), /SECRET|phone|email|cpf|token_hash/i);
for (const [key, value] of Object.entries({
  balance: 28,
  cash_balance: 13,
  sales: 20,
  inflow: 24,
  outflow: 6,
  adjustments: -1,
  shortage: -2,
  overage: 3,
  closing_difference: 1,
  sessions_pending: 1,
}))
  assert.equal(r.kpis[key], value, key);
assert.deepEqual(
  r.series.map((t) => t.stamp),
  ['2026-05-01T00:00:00', '2026-05-01T23:00:00'],
);
assert.equal(
  (await report({}, tenant, '2026-05-04')).series.at(-1).stamp,
  '2026-05-02T00:00:00',
);
assert.equal(r.sessions.find((s) => s.id === open).expected.CREDIT, 17);
const filters = {
  register_id: reg,
  operator_id: owner,
  cash_session_id: closed,
  payment_method: 'PIX',
  status: 'CLOSED',
};
for (const [k, v] of Object.entries(filters))
  assert.equal((await report({ [k]: v })).count, k === 'register_id' ? 2 : 1);
assert.equal((await report(filters)).kpis.sales, 7);
assert.equal((await report({ ...filters, status: 'OPEN' })).count, 0);
assert.equal((await report({ payment_method: 'CASH' })).kpis.sales, 5);
for (const f of [
  { bad: 1 },
  { register_id: 'x' },
  { page: '1' },
  { page: 0 },
  { status: null },
  { payment_method: 'CREDIT_CARD' },
  [],
])
  await assert.rejects(report(f), /INVALID_FILTER/);
for (const end of ['2025-01-01', '2028-01-01', 'infinity'])
  await assert.rejects(report({}, tenant, end), /INVALID_PERIOD/);
await assert.rejects(report({}, other), /FORBIDDEN/);
await db.exec("set test.uid='" + id(11) + "'");
assert.equal((await report()).count, 3);
for (const uid of [cashier, other, '']) {
  await db.exec("set test.uid='" + uid + "'");
  await assert.rejects(report(), /FORBIDDEN/);
}
for (const role of ['anon', 'service_role']) {
  await db.exec('reset role; set role ' + role);
  await assert.rejects(report(), /permission denied/);
}
await db.exec("reset role; set test.uid='" + owner + "'");
for (const s of (await report({}, tenant, '2026-05-04')).sessions) {
  const card = await scalar(
    'select _pdv_e17_card(s) from pdv_cash_sessions s where id=$1',
    [s.id],
  );
  for (const k of ['total', 'withdrawal', 'supply', 'return_total', 'expected'])
    assert.deepEqual(s[k], card[k]);
}
await db.exec('grant execute on function report_cash to anon');
await assert.rejects(db.exec(down), /E26 drift/);
await db.exec('rollback; revoke execute on function report_cash from anon');
await db.exec(down);
assert.ok(
  await scalar(
    "select to_regclass('private.pdv_e26_restore') is null and to_regproc('public.report_cash') is null",
  ),
);
await db.exec(up);
await db.exec(`insert into pdv_cash_sessions(id,tenant_id,register_id,operator_id,opened_at,closed_at,status,opening_float)
select gen_random_uuid(),'${tenant}','${reg}','${owner}','2026-05-01 11:00Z','2026-05-01 12:00Z','CLOSED',0 from generate_series(1,50)`);
const first = await report(),
  second = await report({ page: 2 });
assert.equal(first.sessions.length, 50);
assert.equal(second.sessions.length, 3);
assert.equal(
  new Set([...first.sessions, ...second.sessions].map((s) => s.id)).size,
  53,
);
await db.close();
