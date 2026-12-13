import assert from 'node:assert/strict';
import { readdirSync } from 'node:fs';
import { createDb, IDS, read, root } from '../pdv_registers/bootstrap.mjs';
import { prepareDecimalDb } from '../pdv_decimal/bootstrap.mjs';

const { db, ok, q, as, done } = await createDb();
const { T, OWNER, MANAGER, OTHER_OWNER, CASHIER } = IDS;
const one = async (p) => (await p).rows[0];
const { weighed } = await prepareDecimalDb(db);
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
const save = (uid, number, name, tenant = T) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [tenant, number, name]),
  ).then((r) => r.rows[0].id);
const R1 = await save(OWNER, 1, 'Caixa 1');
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
const open = (uid, token, amount, reg = null) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_open_cash_session($1,$2,$3) s`, [token, amount, reg]),
  ).then((r) => r.rows[0].s);
await db.exec(read('docs/pdv/codex/E18_live_definitions_staging.sql'));
const migration = read(migrations + '20261217000100_pdv_e18_scale_labels.sql');
const down = read('supabase/rollback/20261217000100_pdv_e18_scale_labels_down.sql');
const before = await snapshot();
await db.exec(migration);
const defaults = { enabled: false, prefix: '2', plu_digits: 5, value_kind: 'WEIGHT', value_digits: 6 };
const settings = { ...defaults, enabled: true, value_kind: 'PRICE' };
const call = (uid, sql, args) =>
  as(uid ? 'authenticated' : 'anon', uid, () => q('SELECT ' + sql + ' result', args)).then(
    (r) => r.rows[0].result,
  );
const write = (uid, body = settings) =>
  call(uid, 'pdv_save_scale_settings($1,$2)', [T, JSON.stringify(body)]);
const get = (uid) => call(uid, 'pdv_get_scale_settings($1)', [T]);
assert.deepEqual(await get(OWNER), defaults);
await assert.rejects(get(null), /permission denied/);
await assert.rejects(write(CASHIER), /FORBIDDEN/);
await assert.rejects(write(OTHER_OWNER), /FORBIDDEN/);
await assert.rejects(get(OTHER_OWNER), /FORBIDDEN/);
for (const patch of [
  { other: true },
  { enabled: 'true' },
  { plu_digits: '5' },
  { prefix: 2 },
  { value_digits: 5 },
  { value_kind: 'X' },
  { enabled: null },
]) {
  await assert.rejects(write(OWNER, { ...settings, ...patch }), /INVALID_INPUT/);
}
assert.equal((await write(OWNER, { ...settings, plu_digits: 4, value_digits: 7 })).value_digits, 7);
await assert.rejects(write(OWNER, { ...settings, plu_digits: 5, value_digits: 7 }), /INVALID_INPUT/);
for (const uid of [OWNER, MANAGER]) assert.equal((await write(uid)).updated_by, uid);
const device = () => call(CASHIER, 'pdv_device_scale_settings($1)', [P1.device_token]);
await assert.rejects(device(), /CASH_SESSION_REQUIRED/);
await open(CASHIER, P1.device_token, 100);
assert.deepEqual(await device(), await get(OWNER));
ok('acesso, validação e aparelho', true);
await db.exec('ALTER TABLE pdv_scale_settings DISABLE ROW LEVEL SECURITY');
await assert.rejects(db.exec(down), /PRECONDITION_FAILED/);
await db.exec('ROLLBACK; ALTER TABLE pdv_scale_settings ENABLE ROW LEVEL SECURITY');
await db.exec(down);
assert.deepEqual(await snapshot(), before);
await db.exec(migration);
assert.deepEqual(await get(OWNER), defaults);
ok('rollback e reaplicação', true);
done();
