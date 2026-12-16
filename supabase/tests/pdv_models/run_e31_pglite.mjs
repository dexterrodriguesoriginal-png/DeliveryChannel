import assert from 'node:assert/strict';
import { createDb, IDS, read, extractFn } from '../pdv_registers/bootstrap.mjs';
const { db, q, as } = await createDb();
const { T, OWNER, OTHER_OWNER, CASHIER } = IDS;
const one = async (p) => (await p).rows[0];
for (const name of ['200_pdv_e4_registers_devices', '300_pdv_e5_cash_sessions'])
  await db.exec(read('supabase/migrations/20261208000' + name + '.sql'));
const live = read('docs/pdv/codex/E9_live_definitions_staging.sql');
const designMigration = read('supabase/migrations/20261212000100_pdv_e9_design.sql');
const scalar = async (sql, params = []) => (await q('SELECT ' + sql + ' AS result', params)).rows[0].result;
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
await q('update pdv_registers set customer_display_enabled=true');
const screen = await pair(OWNER, R1, 'CUSTOMER_DISPLAY');
const poll = () => as('anon', null, () => scalar('pdv_display_poll($1,null)', [screen.device_token]));
const up = read('supabase/migrations/20261227000100_pdv_e31_models.sql');
const down = read('supabase/rollback/20261227000100_pdv_e31_models_down.sql');
const source = read('docs/pdv/codex/E31_live_definitions_staging.sql').replaceAll('\r', '');
const names = ['_pdv_design_merge', '_pdv_design_valid', 'pdv_display_poll'];
const snapshot = async () =>
  (
    await q(
      'select proname,md5(pg_get_functiondef(oid)),proacl::text from pg_proc where proname=any($1) order by 1',
      [names],
    )
  ).rows;
const fail = async () => {
  await assert.rejects(db.exec(up), /PRECONDITION_FAILED/);
  await db.exec('ROLLBACK');
};
await fail();
await db.exec('create table private.pdv_e30_restore(id int)');
for (const cr of [false, true]) {
  for (const name of names) {
    const start = source.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
    const sql = source.slice(start, source.indexOf('\n;', start) + 2);
    const def = cr ? sql.replaceAll('\n', '\r\n') : sql;
    await db.exec(def.replace('BEGIN', 'BEGIN  '));
    await fail();
    await db.exec(def);
  }
  const before = await snapshot();
  await db.exec(up);
  await fail();
  await db.exec(down);
  assert.deepEqual(await snapshot(), before);
}
await db.exec(up);
assert.equal((await poll()).design.model_id, 'classico');
const doc = (model_id, overrides = {}) => ({ schema_version: 1, model_id, overrides });
const draft = (d, user = OWNER, t = T) =>
  as('authenticated', user, () => scalar('save_pdv_design_draft($1,$2)', [t, JSON.stringify(d)]));
const publish = (v) => as('authenticated', OWNER, () => scalar('publish_pdv_design($1,$2)', [T, v]));
for (const id of [
  'classico',
  'claro',
  'mercado',
  'toque',
  'lanchonete',
  'boutique',
  'neon',
  'tres-colunas',
  'palco',
  'teclado',
]) {
  assert.deepEqual(
    await scalar('private._pdv_model_base($1)', [id]),
    JSON.parse(read('src/pdv/design/models/' + id + '.json')),
  );
  const saved = await draft(doc(id));
  assert.deepEqual((await publish(saved.version)).published, doc(id));
  assert.deepEqual((await poll()).design, doc(id));
}
assert.equal(await scalar("private._pdv_model_base('classico')=_pdv_design_default()"), true);
await assert.rejects(draft(doc('novo')), /INVALID_INPUT/);
await q('update tenant_pdv_design set draft=$1', [JSON.stringify(doc('novo'))]);
await assert.rejects(publish(await scalar('(select version from tenant_pdv_design)')), /INVALID_INPUT/);
const colors = { text: '#ffffff' };
await draft(doc('classico', { colors }));
await assert.rejects(draft(doc('claro', { colors })), /INVALID_INPUT/);
for (const family of ['serif', 'monospace']) await draft(doc('classico', { type: { family } }));
await assert.rejects(draft(doc('classico', { type: { family: 'web' } })), /INVALID_INPUT/);
await assert.rejects(draft(doc('claro'), CASHIER), /FORBIDDEN/);
await assert.rejects(draft(doc('claro'), OTHER_OWNER), /FORBIDDEN/);
await assert.rejects(
  as('anon', null, () => q('select save_pdv_design_draft($1,$2)', [T, JSON.stringify(doc('claro'))])),
  /permission denied/,
);
await q("update tenant_users set role_id='OPERATOR' where user_id=$1", [IDS.MANAGER]);
await assert.rejects(draft(doc('claro'), IDS.MANAGER), /FORBIDDEN/);
await db.close();
console.log('E31 OK');
