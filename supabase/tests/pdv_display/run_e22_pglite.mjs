import assert from 'node:assert/strict';
import { createDb, IDS, read, extractFn } from '../pdv_registers/bootstrap.mjs';
const { db, q, as } = await createDb();
const { T, O, OWNER, OTHER_OWNER, CASHIER } = IDS;
const one = async (p) => (await p).rows[0];
for (const name of ['200_pdv_e4_registers_devices', '300_pdv_e5_cash_sessions'])
  await db.exec(read('supabase/migrations/20261208000' + name + '.sql'));
const up = read(
  'supabase/migrations/20261219000100_pdv_e22_customer_display.sql',
);
const down = read(
  'supabase/rollback/20261219000100_pdv_e22_customer_display_down.sql',
);
await db.exec(`
CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE private.pdv_e21_restore(name text);
CREATE TABLE tenant_pdv_design(tenant_id uuid,published jsonb);
CREATE TABLE pdv_screensaver_media(id uuid,tenant_id uuid,asset_id uuid,position int,media_type text,duration_seconds int,active boolean,starts_at timestamptz,ends_at timestamptz);
CREATE TABLE marketing_media_assets(id uuid,tenant_id uuid,public_path text,width_px int,height_px int,duration_seconds int,status text,kind text);
${extractFn('supabase/migrations/20261214000100_pdv_e16_cash_close.sql', 'CREATE FUNCTION public._pdv_cash_lock')}
DO $$ BEGIN EXECUTE replace(pg_get_functiondef('public._store_role_defaults(text)'::regprocedure),'''view_dashboard''','''pdv_sell'',''view_dashboard'''); END $$;
INSERT INTO store_role_permissions(tenant_id,role,permission,enabled) VALUES ('${T}','CASHIER','pdv_sell',true);
`);
await db.exec(up);
const save = (uid, number, name, tenant = T) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [
      tenant,
      number,
      name,
    ]),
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
        q(`SELECT public.pdv_create_pairing_code($1,$2,$3,NULL) c`, [
          tenant,
          kind,
          reg,
        ]),
      ),
    )
  ).c;
  const r = (
    await one(
      as(
        'anon',
        null,
        () =>
          q(`SELECT public.pdv_redeem_pairing_code($1,NULL,NULL) r`, [c.code]),
        `198.51.100.${ipN++}`,
      ),
    )
  ).r;
  if (!r.ok) throw new Error('pareamento falhou ' + JSON.stringify(r));
  return r;
};
const open = (uid, token, amount, reg = null) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_open_cash_session($1,$2,$3) s`, [token, amount, reg]),
  ).then((r) => r.rows[0].s);
await q('update pdv_registers set customer_display_enabled=true');
const pos = await pair(OWNER, R1),
  screen = await pair(OWNER, R1, 'CUSTOMER_DISPLAY');
const second = await pair(OWNER, R2, 'CUSTOMER_DISPLAY'),
  other = await pair(OTHER_OWNER, RO, 'CUSTOMER_DISPLAY', O);
const publish = async (state, device = pos) =>
  (
    await one(
      as('authenticated', CASHIER, () =>
        q('select pdv_display_publish($1,$2) v', [device.device_token, state]),
      ),
    )
  ).v;
const poll = async (device = screen, since = null) =>
  (
    await one(
      as('anon', null, () =>
        q('select pdv_display_poll($1,$2) v', [device.device_token, since]),
      ),
    )
  ).v;
const idle = { mode: 'IDLE' };
assert.equal((await publish(idle)).ok, false);
await open(CASHIER, pos.device_token, 0);
const item = {
  name: 'x'.repeat(100),
  quantity: 1.2345,
  unit: 'kg',
  unit_price: 2,
  total: 2.469,
  photo: 'http://bad',
  cost: 3,
};
const sale = {
  mode: 'SALE',
  operator: 'private',
  items: Array(61).fill(item),
  current: 70,
  total: 2,
  subtotal: 3,
  discount: 1,
};
assert.deepEqual(await publish(sale), { ok: true, seq: 1 });
const { state } = await poll();
assert.equal(state.items.length, 60);
assert.equal(state.current, 59);
assert.equal(state.operator, undefined);
assert.deepEqual(state.items[0], {
  name: 'x'.repeat(80),
  quantity: 1.235,
  unit: 'kg',
  unit_price: 2,
  total: 2.47,
  photo: null,
});
assert.deepEqual(await poll(screen, 1), { seq: 1 });
for (const d of [second, other]) assert.deepEqual((await poll(d)).state, idle);
assert.equal(
  (
    await publish({
      ...sale,
      items: Array(60).fill({ ...item, photo: 'https://a/' + 'x'.repeat(400) }),
    })
  ).ok,
  false,
);
assert.equal(
  (
    await publish({
      mode: 'PIX',
      pix: { brcode: 'abc', amount: 3, status: 'PENDING', customer: 'private' },
    })
  ).seq,
  2,
);
assert.equal((await poll()).state.pix.customer, undefined);
await q("update pdv_display_state set updated_at=now()-interval '4 min'");
assert.deepEqual((await poll(screen, 2)).state, idle);
await assert.rejects(poll(pos), /DEVICE_NOT_PAIRED/);
assert.equal((await publish(idle, screen)).ok, false);
for (const role of ['anon', 'authenticated'])
  for (const sql of ['select * from', 'delete from'])
    await assert.rejects(
      as(role, null, () => q(sql + ' pdv_display_state')),
      /permission denied/,
    );
for (const [table, col, error] of [
  ['pdv_registers', 'customer_display_enabled', 'DISPLAY_DISABLED'],
  ['tenant_modules', 'enabled', 'PDV_V2_DISABLED'],
]) {
  await q('update ' + table + ' set ' + col + '=false');
  await assert.rejects(poll(), new RegExp(error));
  assert.equal((await publish(idle)).ok, false);
  await q('update ' + table + ' set ' + col + '=true');
}
for (let i = 0; i < 120; i++) await poll(screen, 0);
assert.equal((await poll()).error, 'RATE_LIMITED');
await q('update pdv_devices set revoked_at=now()');
await assert.rejects(poll(), /DEVICE_NOT_PAIRED/);
await db.exec(
  'grant execute on function pdv_display_publish(text,jsonb) to anon',
);
await assert.rejects(db.exec(down), /PRECONDITION_FAILED/);
await db.exec(
  'rollback;revoke execute on function pdv_display_publish(text,jsonb) from anon',
);
await db.exec(down);
await db.exec(up);
await db.close();
