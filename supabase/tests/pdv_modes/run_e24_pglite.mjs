import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const read = (p) => readFileSync(p, 'utf8');
const live = read('docs/pdv/codex/E24_live_definitions_staging.sql');
const db = new PGlite();
const one = async (sql) => Object.values((await db.query(sql)).rows[0])[0];
const id = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
const up = read('supabase/migrations/20261225000100_pdv_e24_modes.sql');
const down = read('supabase/rollback/20261225000100_pdv_e24_modes_down.sql');
const tables = [...live.matchAll(/^-- (\w+)  rls=.*\n--   colunas: (.+)/gm)]
  .map(
    ([, name, cols]) =>
      'create table ' +
      name +
      '(' +
      cols
        .replaceAll(' NOT NULL', '')
        .replace(/ DEFAULT nextval\([^)]+\)/g, '') +
      ');',
  )
  .join('\n');
const functions = [
  ...live.matchAll(
    /CREATE OR REPLACE FUNCTION public\.(\w+)\([\s\S]*?\$function\$[\s\S]*?\$function\$/g,
  ),
]
  .filter(
    ([, n]) =>
      ![
        '_pdv_device_by_token',
        '_pdv_v2_enabled',
        '_pdv_cash_settings',
        '_dine_in_config',
        'log_audit_event',
      ].includes(n),
  )
  .map(([sql]) => sql + ';')
  .join('\n');
const settled = read(
  'supabase/migrations/20261216000100_pdv_e15_pix.sql',
).match(/CREATE VIEW private.pdv_settled_movements[^;]+;/)[0];
await db.exec(`
set check_function_bodies=off;
create function gen_random_bytes(int) returns bytea language sql as $$select null::bytea$$;
create schema private;create schema auth;create role authenticated;create role anon;create role service_role;
create table private.pdv_return_receipts(session_id uuid,receipt jsonb);
create table private.pdv_pix_void(session_id uuid,order_id uuid,review_at timestamptz);
create table pdv_approvals(session_id uuid,created_at timestamptz,action text,result text,amount numeric,approver_id uuid);
create function _pdv_e17_require(uuid,text) returns void language plpgsql as $$begin return;end$$;
create table private.pdv_e28_restore(signature text);
create table private.pdv_e6_receipts(order_id uuid,summary jsonb);
create function auth.uid() returns uuid language sql as $$select '${id(1)}'::uuid$$;
create table tenants(id uuid,status text);
create table tenant_users(tenant_id uuid,user_id uuid,status text,role_id text);
create table store_role_permissions(tenant_id uuid,role text,permission text,enabled boolean);
create function _store_tool_enabled(uuid,text) returns boolean language sql as $$select false$$;
create table staff_profiles(tenant_id uuid,user_id uuid,display_name text,avatar_url text,active boolean);
create table users(id uuid,name text,avatar_url text);
create table customers(id uuid,tenant_id uuid,name text,phone text,email text,cpf text);
create table products(id uuid,tenant_id uuid,category_id uuid,image_url text,name text);
create table categories(id uuid,tenant_id uuid,name text);
create table product_cost_history(id uuid,tenant_id uuid,product_id uuid,cost numeric,effective_from timestamptz,source text);
create table pdv_return_items(return_id uuid,order_item_id uuid,quantity numeric,amount numeric,restocked boolean);
create table pdv_returns(session_id uuid,id uuid,tenant_id uuid,order_id uuid,total_amount numeric,created_at timestamptz);
${tables}
alter table orders add primary key(id);
alter table dining_tabs add unique(tenant_id,id);
alter table pdv_cash_sessions add unique(tenant_id,id);
${settled}
${functions}
create function _pdv_device_by_token(text) returns pdv_devices language sql as $$select d from public.pdv_devices d where d.id::text=$1$$;
create function _pdv_v2_enabled(uuid) returns boolean language sql as $$select current_setting('test.enabled')='yes'$$;
create function _rate_limit_hit(text,text,uuid,int,int) returns boolean language sql as $$select true$$;
create function _pdv_cash_settings(uuid) returns jsonb language sql as $$select '{"pdv_blind_close":false}'::jsonb$$;
create function pdv_cash_access(uuid) returns jsonb language sql as $$select '{"view":true}'::jsonb$$;
create function _dine_in_config(uuid) returns jsonb language sql as $$select '{}'::jsonb$$;
create function log_audit_event(varchar,varchar,text,varchar,text,text,uuid) returns void language plpgsql as $$begin return;end$$;
create trigger guard before update on dining_tabs for each row execute function _garcom_v3_tab_guard();
create trigger guard before update of payment_status on orders for each row execute function guard_online_payment_status();
create trigger flag before update of payment_status on orders for each row execute function _online_payment_transition_guard('payment');
set test.enabled='yes';
insert into tenants values(auth.uid(),'ACTIVE');
insert into staff_profiles(tenant_id,user_id,active) values(auth.uid(),auth.uid(),true);
insert into tenant_users values(auth.uid(),auth.uid(),'ACTIVE','OWNER');
insert into pdv_devices(id,tenant_id,kind,register_id) values('${id(2)}',auth.uid(),'POS',auth.uid()),('${id(3)}','${id(3)}','POS',auth.uid());
insert into pdv_registers(id,tenant_id,number,name) values(auth.uid(),auth.uid(),1,'Balcão');
insert into pdv_cash_sessions(id,tenant_id,operator_id,register_id) values(auth.uid(),auth.uid(),auth.uid(),auth.uid());
insert into dining_tables(id,tenant_id,label) values(auth.uid(),auth.uid(),'12');
${Array.from(
  { length: 7 },
  (_, i) => `
insert into dining_tabs(id,tenant_id,mode,table_id,service_fee_percent,service_fee_removed,card_number,status)
values('${id(10 + i)}',auth.uid(),'${i ? 'INDIVIDUAL' : 'TABLE'}',auth.uid(),10,${!!i},${i},'${i ? 'OPEN' : 'BILL_REQUESTED'}');
insert into orders(id,tenant_id,order_number,subtotal,total_amount,fulfillment_type,tab_id,round_no,customer_name,customer_phone,payment_status,payment_method)
values('${id(20 + i)}',auth.uid(),${i},10,10,'DINE_IN','${id(10 + i)}',1,'Ana PRIVATE','PRIVATE','PENDING','CASH'),
('${id(30 + i)}','${id(i === 4 ? 4 : 1)}',${i + 10},10,10,'${i ? 'DELIVERY' : 'PICKUP'}',null,null,'Ana PRIVATE','PRIVATE','PAYMENT_ON_DELIVERY','CASH');
`,
).join('')}
update orders set status='CANCELLED' where id='${id(33)}';
update orders set payment_status='PENDING',awaiting_online_payment=true where id='${id(32)}';
insert into tab_pix_charges(tenant_id,tab_id,status,amount_cents,paid_at) values(auth.uid(),'${id(13)}','pending',1000,null),(auth.uid(),'${id(16)}','paid',1000,now());
insert into waiter_calls(tenant_id,tab_id,status) values(auth.uid(),'${id(10)}','OPEN');
insert into order_items(order_id,product_name,quantity,total_price) values('${id(20)}','Café',1,10);
insert into tab_payments(tenant_id,tab_id,amount_cents) values(auth.uid(),'${id(14)}',1000);
set check_function_bodies=on;
`);
await db.exec(
  read('supabase/migrations/20261224000100_pdv_e29_report_profitability.sql'),
);
await db.exec(up);
await db.exec(down);
assert.equal(await one("select to_regclass('pdv_tab_receipts')"), null);
await db.exec(up);
await assert.rejects(db.exec(up), /PRECONDITION_FAILED/);
await db.exec('rollback');
assert.equal(
  await one(
    "select count(*)::int from private.pdv_e24_restore where has_function_privilege('anon',signature,'EXECUTE') or has_function_privilege('service_role',signature,'EXECUTE')",
  ),
  0,
);
await db.exec('grant execute on function pdv_receipt to anon');
await assert.rejects(db.exec(down), /drift/);
await db.exec('rollback;revoke execute on function pdv_receipt from anon');
const token = id(2);
const list = (mode, t = token) =>
  one(`select pdv_list_receivables('${t}','${mode}')`);
const receive = (n, method = 'CASH', amount = 1000, key = n, change = 0) =>
  one(
    `select pdv_receive_${n < 30 ? 'tab' : 'order'}('${token}','${id(n)}','${JSON.stringify(typeof method === 'string' ? [{ method, amount_cents: amount, change_given_cents: change }] : method)}','${id(key)}')`,
  );
const reports = () =>
  one(
    "select jsonb_build_array(report_sales(auth.uid(),now()-interval '1 day',now()+interval '1 day'),report_profitability(auth.uid(),now()-interval '1 day',now()+interval '1 day'))",
  );
const before = await reports();
assert.equal((await list('TABLE'))[0].total, 1100);
assert.equal((await list('TAB'))[0].total, 1000);
assert.equal((await list('ORDER')).length, 1);
assert(!JSON.stringify(await list('DELIVERY')).includes('PRIVATE'));
assert((await list('DELIVERY')).some((x) => x.pending));
for (const t of ['', id(3)]) await assert.rejects(list('TAB', t));
await db.exec('set role anon');
await assert.rejects(list('ORDER'), /permission denied/);
await db.exec("reset role;set test.enabled='no'");
await assert.rejects(list('TABLE'), /DISABLED/);
await db.exec(
  "set test.enabled='yes';update tenant_users set role_id='DRIVER'",
);
await assert.rejects(list('ORDER'), /FORBIDDEN/);
await db.exec(
  "update tenant_users set role_id='CASHIER';insert into store_role_permissions values(auth.uid(),'CASHIER','pdv_sell',true),(auth.uid(),'CASHIER','manage_tables',false)",
);
await assert.rejects(receive(11), /FORBIDDEN/);
await db.exec("update tenant_users set role_id='OWNER';set role authenticated");
await assert.rejects(
  db.exec('insert into pdv_tab_receipts default values'),
  /permission denied/,
);
assert.equal((await list('TABLE'))[0].items[0].name, 'Café');
await db.exec('reset role');
await assert.rejects(receive(10), /MISMATCH/);
await assert.rejects(receive(11, 'DEBIT', 1000, 11, 1), /INVALID_PAYMENT/);
await assert.rejects(receive(11, 'PIX'), /PIX_NOT/);
await assert.rejects(receive(13), /PIX_NOT/);
await assert.rejects(receive(14), /ALREADY/);
const r = await receive(10, 'CASH', 1100, 10, 900);
assert.deepEqual(await receive(10, 'CASH', 1100, 10, 900), r);
assert.deepEqual(await one(`select pdv_receipt('${token}','${r.id}')`), r);
await assert.rejects(receive(10, 'CASH', 1100, 99), /TAB_CLOSED/);
await receive(11, 'CREDIT');
await receive(12, [
  { method: 'CASH', amount_cents: 301 },
  { method: 'DEBIT', amount_cents: 699 },
]);
await receive(16, 'PIX');
await assert.rejects(receive(30, 'PIX'), /PIX_NOT/);
await assert.rejects(receive(30, 'CASH', 1000, 10), /CLIENT_KEY_CONFLICT/);
const orderReceipt = await receive(30);
assert.deepEqual(await receive(30), orderReceipt);
await receive(31, 'DEBIT');
for (const n of [30, 32, 33, 34])
  await assert.rejects(receive(n, 'CASH', 1000, n + 60), /ORDER_UNAVAILABLE/);
assert.deepEqual(await reports(), before);
assert.equal(
  (
    await one(
      "select report_cash(auth.uid(),now()-interval '1 day',now()+interval '1 day')",
    )
  ).kpis.sales,
  61,
);
assert.equal(
  await one(
    "select count(*)::int from dining_tabs where closed_by=auth.uid() and status='CLOSED'",
  ),
  4,
);
assert.equal(
  await one("select count(*)::int from tab_events where details->>'via'='PDV'"),
  4,
);
assert.equal(
  await one(
    "select count(*)::int from pdv_cash_movements where session_id=auth.uid() and kind='SALE'",
  ),
  7,
);
assert.equal((await one('select _pdv_cash_expected(auth.uid())')).CASH, 24.01);
assert.equal(
  (await one(`select pdv_my_cash_summary('${token}')`)).sale_count,
  2,
);
assert.deepEqual(
  (await one('select pdv_receipts_detail(auth.uid(),auth.uid())')).receipts,
  { tabs: 4, orders: 2, tab_total: 41, order_total: 20 },
);
assert.equal(await one('select status from waiter_calls'), 'HANDLED');
assert.equal(
  await one("select count(*)::int from orders where payment_status='PAID'"),
  2,
);
assert.equal(
  await one(
    "select count(*)::int from tab_payments where received_by=auth.uid() and method in ('CREDIT_CARD','DEBIT_CARD')",
  ),
  2,
);
assert.equal((await one(`select pdv_receipt_summary('${token}')`)).tabs, 4);
for (const sql of [
  'update pdv_tab_receipts set total=1',
  'delete from pdv_tab_receipts',
  'truncate pdv_tab_receipts',
])
  await assert.rejects(db.exec(sql), /IMMUTABLE/);
assert.equal(
  (
    await one(
      `select pdv_close_cash_session('${token}',_pdv_cash_expected(auth.uid()))`,
    )
  ).expected.CASH,
  24.01,
);
await assert.rejects(receive(15), /CLOSED/);
await assert.rejects(db.exec(down), /receipts exist/);
await db.close();
