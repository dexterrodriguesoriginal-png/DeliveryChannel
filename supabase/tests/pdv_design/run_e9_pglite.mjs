import assert from 'node:assert/strict';
import { createDb, IDS, read } from '../pdv_registers/bootstrap.mjs';
const { db, q, as } = await createDb();
const { T, O, MANAGER, CASHIER, OWNER } = IDS;
const live = read('docs/pdv/codex/E9_live_definitions_staging.sql');
const up = read('supabase/migrations/20261212000100_pdv_e9_design.sql');
const down = read('supabase/rollback/20261212000100_pdv_e9_design_down.sql');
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
const definition = () => scalar("pg_get_functiondef('public._store_role_defaults(text)'::regprocedure)");
const original = await definition();
await db.exec("INSERT INTO store_tools SELECT id,'pos',true FROM tenants ON CONFLICT DO NOTHING");
await db.exec(up);
assert.deepEqual(
  await scalar('_pdv_design_default()'),
  JSON.parse(read('src/pdv/design/models/classico.json')),
);
for (const role of ['OWNER', 'MANAGER', 'CASHIER'])
  assert.equal(await scalar("'pdv_manage_design'=ANY(_store_role_defaults($1))", [role]), role !== 'CASHIER');
assert.match(
  await scalar(
    "(SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname='store_role_permissions_permission_check')",
  ),
  /pdv_manage_design/,
);
const doc = (overrides) => ({ schema_version: 1, model_id: 'classico', overrides });
const rpc = (user, fn, tenant = T, ...args) =>
  as('authenticated', user, () =>
    scalar(fn + '(' + [tenant, ...args].map((_, i) => '$' + (i + 1)).join(',') + ')', [tenant, ...args]),
  );
const get = (user = CASHIER, tenant = T) => rpc(user, 'get_pdv_design', tenant);
const save = (user, design, tenant = T) => rpc(user, 'save_pdv_design_draft', tenant, JSON.stringify(design));
const publish = (v) => rpc(MANAGER, 'publish_pdv_design', T, v);
assert.deepEqual(await get(), { version: 0, design: doc({}) });
await assert.rejects(rpc(CASHIER, 'get_pdv_design_admin'), /FORBIDDEN/);
await assert.rejects(
  as('authenticated', CASHIER, () => q('SELECT * FROM tenant_pdv_design')),
  /permission denied/,
);
await assert.rejects(
  as('authenticated', MANAGER, () => q('SELECT _pdv_design_default()')),
  /permission denied/,
);
await assert.rejects(
  as('anon', null, () => q('SELECT get_pdv_design($1)', [T])),
  /permission denied/,
);
const design = doc({ shape: { radius: 18 } });
await assert.rejects(save(CASHIER, design), /FORBIDDEN/);
await assert.rejects(get(MANAGER, O), /FORBIDDEN/);
await assert.rejects(save(MANAGER, design, O), /FORBIDDEN/);
for (const [valid, patch] of JSON.parse(read('src/pdv/design/__fixtures__/cases.json'))) {
  assert.equal(
    await scalar('_pdv_design_valid($1)', [JSON.stringify(doc(patch))]),
    valid,
    JSON.stringify(patch),
  );
  if (!valid) await assert.rejects(save(MANAGER, doc(patch)), /INVALID_INPUT/);
}
await assert.rejects(save(MANAGER, doc({ brand: { name: 'x'.repeat(16384) } })), /INVALID_INPUT/);
assert.equal((await save(MANAGER, design)).version, 1);
assert.deepEqual(await get(), { version: 1, design: doc({}) });
assert.deepEqual((await rpc(OWNER, 'get_pdv_design_admin')).draft, design);
await assert.rejects(publish(0), /VERSION_CONFLICT/);
assert.equal((await publish(1)).version, 2);
await assert.rejects(publish(1), /NO_DRAFT/);
assert.deepEqual(await get(), { version: 2, design });
await save(MANAGER, doc({}));
assert.equal((await rpc(MANAGER, 'discard_pdv_design_draft')).draft, null);
assert.deepEqual(await get(), { version: 2, design });
await q('UPDATE tenant_modules SET enabled=false WHERE tenant_id=$1', [T]);
await assert.rejects(get(), /PDV_V2_DISABLED/);
await assert.rejects(db.exec(down), /PRECONDITION_FAILED/);
await db.exec('ROLLBACK; DELETE FROM tenant_pdv_design;');
await db.exec('ALTER FUNCTION get_pdv_design(uuid) SECURITY INVOKER');
await assert.rejects(db.exec(down), /PRECONDITION_FAILED/);
await db.exec('ROLLBACK; ALTER FUNCTION get_pdv_design(uuid) SECURITY DEFINER');
await db.exec(down);
assert.equal(await definition(), original);
await db.close();
process.stdout.write('E9 PGlite OK\n');
