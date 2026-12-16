import assert from 'node:assert/strict';
import { createDb, IDS, read, extractFn } from '../pdv_registers/bootstrap.mjs';
const { db, q, as } = await createDb();
const { T, OWNER } = IDS;

for (const name of ['200_pdv_e4_registers_devices', '300_pdv_e5_cash_sessions'])
  await db.exec(read('supabase/migrations/20261208000' + name + '.sql'));
const live = read('docs/pdv/codex/E9_live_definitions_staging.sql');
const designMigration = read('supabase/migrations/20261212000100_pdv_e9_design.sql');
const scalar = async (sql, params = []) =>
  (await q('SELECT ' + sql + ' AS result', params)).rows[0].result;
await db.exec(
  'CREATE SCHEMA IF NOT EXISTS private; ALTER TABLE store_role_permissions ADD CONSTRAINT store_role_permissions_permission_check ' +
    live.match(/permission_check: (CHECK .*)/)[1],
);
for (const name of ['_store_role_defaults', '_pdv_v2_enabled', '_channel_contrast']) {
  const start = live.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
  const sql = live.slice(start, live.indexOf('\n;', start) + 2);
  await db.exec(name === '_store_role_defaults' ? sql.replaceAll('\n', '\r\n') : sql);
}
await db.exec(designMigration);
const displayMigration = read('supabase/migrations/20261219000100_pdv_e22_customer_display.sql');
await db.exec(`
CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE private.pdv_e21_restore(name text);
CREATE TABLE pdv_screensaver_media(id uuid,tenant_id uuid,asset_id uuid,position int,media_type text,duration_seconds int,active boolean,starts_at timestamptz,ends_at timestamptz);
CREATE TABLE marketing_media_assets(id uuid,tenant_id uuid,public_path text,width_px int,height_px int,duration_seconds int,status text,kind text);
${extractFn('supabase/migrations/20261214000100_pdv_e16_cash_close.sql', 'CREATE FUNCTION public._pdv_cash_lock')}
`);
await db.exec(displayMigration);
const source = read('docs/pdv/codex/E30b_live_definitions_staging.sql').replaceAll('\r', '');
function definition(name, sql = source) {
  const start = sql.indexOf('CREATE OR REPLACE FUNCTION ' + name + '(');
  assert.ok(start >= 0, name);
  return sql.slice(start, sql.indexOf('$function$', sql.indexOf('$function$', start) + 10) + 10);
}
await db.exec(`
 CREATE TABLE private.pdv_e31_restore(id int);
 CREATE TABLE private.pdv_v2_allowlist(tenant_id uuid primary key,allowed_at timestamptz default now(),note text);
 CREATE TABLE pdv_scale_settings(tenant_id uuid primary key,enabled boolean,prefix text,plu_digits int,value_kind text,value_digits int,updated_by uuid,updated_at timestamptz);
 CREATE TABLE products(tenant_id uuid,is_active boolean,price numeric,barcode text,scale_plu text,sold_by_weight boolean);
 CREATE TABLE totem_payment_attempts(tenant_id uuid,order_id uuid,provider text,status text,expires_at timestamptz);
 ALTER TABLE orders ADD payment_status text, ADD origin text;
 CREATE TABLE audit(action text);
 CREATE FUNCTION public.log_audit_event(varchar,varchar,text,varchar,text,text,uuid) returns void language sql as $$ insert into public.audit values($1) $$;
 UPDATE tenant_modules SET config='{"x":2}' WHERE module_key='pos';
`);
await db.exec(definition('private._pdv_v2_allowlisted'));
for (const name of [
  '_store_role_defaults',
  '_store_user_permission',
  '_tenant_role_of_caller',
  '_pdv_e17_require',
  '_pdv_cash_settings',
  'pdv_migration_checklist',
  'pdv_set_v2',
  'pdv_open_cash_session',
  'pdv_device_context',
  'pdv_set_device_register',
])
  await db.exec(definition('public.' + name));
await db.exec(definition('public.pos_sale_v3', read('docs/pdv/codex/E30_live_definitions_staging.sql')));
for (const name of [
  'pdv_cash_history',
  'pdv_cash_session_detail',
  'reconcile_cash_session',
  'pdv_live_registers',
])
  await db.exec(
    extractFn(
      'supabase/migrations/20261215000100_pdv_e17_cash_reconcile.sql',
      'CREATE FUNCTION public.' + name + '(',
    ),
  );
const up = read('supabase/migrations/20261228000100_pdv_e30b_setup.sql');
const down = read('supabase/rollback/20261228000100_pdv_e30b_setup_down.sql');
const snapshot = async () =>
  (
    await q(
      "select proname,md5(pg_get_functiondef(oid)),proacl::text from pg_proc where pronamespace in ('public'::regnamespace,'private'::regnamespace) and prokind='f' order by oid",
    )
  ).rows;
const fail = async (sql) => {
  await assert.rejects(db.exec(sql), /PRECONDITION_FAILED/);
  await db.exec('ROLLBACK');
};
for (const newline of ['\n', '\r\n']) {
  for (const name of [
    '_pdv_require_manager',
    '_pdv_design_require',
    'pdv_redeem_pairing_code',
    'pdv_get_cash_settings',
    'pdv_save_cash_settings',
    'pdv_get_scale_settings',
    'pdv_save_scale_settings',
  ]) {
    await db.exec(definition('public.' + name).replaceAll('\n', newline));
  }
  const original = definition('public._pdv_require_manager').replaceAll('\n', newline);
  await db.exec(original.replace('BEGIN', 'BEGIN /* drift */'));
  await fail(up);
  await db.exec(original);
  const before = await snapshot();
  await db.exec(up);
  await fail(up);
  const applied = await scalar("pg_get_functiondef('public._pdv_require_manager(uuid)'::regprocedure)");
  await db.exec(applied.replace('BEGIN', 'BEGIN /* drift */'));
  await fail(down);
  await db.exec(applied);
  await db.exec(down);
  assert.deepEqual(await snapshot(), before);
}
await db.exec(up);
for (const role of ['anon', 'authenticated', 'service_role']) {
  for (const fn of [
    '_pdv_setup_allowed(uuid)',
    '_pdv_setup_require(uuid,text)',
    'pdv_platform_release(uuid,boolean,text)',
  ])
    assert.equal(
      await scalar("has_function_privilege($1,$2,'EXECUTE')", [role, 'private.' + fn]),
      false,
    );
}
const tenant = "'" + T + "'";
const rpc = (expr) => as('authenticated', OWNER, () => scalar(expr));
const release = (allowed) => scalar(`private.pdv_platform_release(${tenant},${allowed})`);
const save = `pdv_save_register(${tenant},null,1,'Caixa')`;
const code = `pdv_create_pairing_code(${tenant},'POS')`;
const settings = [
  `pdv_save_cash_settings(${tenant},'{"pdv_blind_close":true,"pdv_show_difference":true,"pdv_withdrawal_limit":100,"pdv_close_diff_limit":1}')`,
  `pdv_save_scale_settings(${tenant},'{"enabled":true,"prefix":"2","plu_digits":5,"value_kind":"WEIGHT","value_digits":6}')`,
  `pdv_get_cash_settings(${tenant})`,
  `pdv_get_scale_settings(${tenant})`,
];
const draft = `save_pdv_design_draft(${tenant},'{"schema_version":1,"model_id":"classico","overrides":{}}')`;
await release(true);
const register = await rpc(save);
const pairing = await rpc(code);
const redeem = () =>
  as(
    'anon',
    null,
    () => scalar('pdv_redeem_pairing_code($1,null,null)', [pairing.code]),
    '198.51.100.1',
  );
await release(false);
const hits = () => scalar('coalesce((select sum(hits) from security_rate_limits),0)::int');
const prior = await hits();
assert.equal((await redeem()).code, 'PAIRING_CODE_INVALID');
assert.ok((await hits()) > prior);
await release(true);
const device = await redeem();
assert.ok(device.ok);
const link = `pdv_set_device_register('${device.device_id}','${register}')`;
await release(false);
for (const expr of [save, code, link, ...settings, draft, `publish_pdv_design(${tenant},1)`])
  await assert.rejects(rpc(expr), /PDV_V2_NOT_RELEASED/);
await release(true);
await rpc(link);
for (const expr of settings) await rpc(expr);
const saved = await rpc(draft);
await rpc(`publish_pdv_design(${tenant},${saved.version})`);
const token = "'" + device.device_token + "'";
const open = `pdv_open_cash_session(${token},0)`;
for (const expr of [
  open,
  `pdv_cash_history(${tenant},current_date,current_date)`,
  `pdv_cash_session_detail(${tenant},gen_random_uuid())`,
  `reconcile_cash_session(${tenant},gen_random_uuid(),null)`,
  `pdv_live_registers(${tenant})`,
  `pdv_device_context(${token})`,
  `pos_sale_v3(${token},'[]','[]',gen_random_uuid())`,
  `get_pdv_design(${tenant})`,
])
  await assert.rejects(rpc(expr), /PDV_V2_DISABLED/);
for (const perm of ['pdv_view_other_registers', 'pdv_reconcile'])
  await assert.rejects(rpc(`_pdv_e17_require(${tenant},'${perm}')`), /PDV_V2_DISABLED/);
assert.ok((await rpc(`pdv_migration_checklist(${tenant})`)).ready);
assert.ok((await rpc(`pdv_set_v2(${tenant},true)`)).enabled);
await rpc(open);
await assert.rejects(release(false), /CASH_SESSION_OPEN/);
await db.exec("update pdv_cash_sessions set status='CLOSED',closed_at=now()");
const config = () =>
  scalar(`(select config from tenant_modules where tenant_id=${tenant} and module_key='pos')`);
const expected = await config();
delete expected.pdv_v2;
for (let i = 0; i < 2; i++) {
  assert.deepEqual(await release(false), { enabled: false, allowlisted: false });
  assert.deepEqual(await config(), expected);
}
assert.ok((await release(true)).allowlisted);
assert.ok(await scalar("exists(select from audit where action='PDV_V2_RELEASE')"));
await db.close();
console.log('E30b OK');
