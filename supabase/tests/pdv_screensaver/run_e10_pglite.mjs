import assert from "node:assert/strict";
import { createDb, IDS, read } from "../pdv_registers/bootstrap.mjs";
const { db, q, as } = await createDb();
const { T, O, MANAGER, CASHIER, OWNER } = IDS;
const live = read("docs/pdv/codex/E9_live_definitions_staging.sql");
const up = read("supabase/migrations/20261212000100_pdv_e9_design.sql");
const scalar = async (sql, params = []) =>
  (await q("SELECT " + sql + " AS result", params)).rows[0].result;
await db.exec(
  "CREATE SCHEMA IF NOT EXISTS private; ALTER TABLE store_role_permissions ADD CONSTRAINT store_role_permissions_permission_check " +
    live.match(/permission_check: (CHECK .*)/)[1],
);
for (const name of [
  "_store_role_defaults",
  "_pdv_v2_enabled",
  "_channel_contrast",
]) {
  const start = live.indexOf("CREATE OR REPLACE FUNCTION public." + name + "(");
  const sql = live.slice(start, live.indexOf("\n;", start) + 2);
  await db.exec(
    name === "_store_role_defaults" ? sql.replaceAll("\n", "\r\n") : sql,
  );
}
await db.exec(up);
const rpc = (user, fn, tenant = T, ...args) =>
  as("authenticated", user, () =>
    scalar(
      fn + "(" + [tenant, ...args].map((_, i) => "$" + (i + 1)).join(",") + ")",
      [tenant, ...args],
    ),
  );
const sql = read("docs/pdv/codex/E10_live_definitions_staging.sql");
const start = sql.indexOf(
  "CREATE OR REPLACE FUNCTION public._media_reference_check(",
);
await db.exec(
  `ALTER TABLE store_tools ADD CHECK(tool IN ('waiter','kitchen'));
CREATE TABLE marketing_media_assets(id uuid primary key default gen_random_uuid(), tenant_id uuid,kind text default 'CREATIVE',status text default 'PUBLISHED',media_type text default 'IMAGE',duration_seconds numeric,size_bytes bigint default 100,public_path text default 'x.jpg',width_px int,height_px int,unique(tenant_id,id));` +
    sql.slice(start, sql.indexOf("\n;", start) + 2),
);
const down = read(
  "supabase/rollback/20261213000100_pdv_e10_screensaver_down.sql",
);
await db.exec(
  read("supabase/migrations/20261213000100_pdv_e10_screensaver.sql"),
);
const asset = async (
  tenant = T,
  type = "IMAGE",
  duration = null,
  size = 100,
  status = "PUBLISHED",
) =>
  (
    await q(
      "insert into marketing_media_assets(tenant_id,media_type,duration_seconds,size_bytes,status) values($1,$2,$3,$4,$5) returning id",
      [tenant, type, duration, size, status],
    )
  ).rows[0].id;
const image = await asset(),
  foreign = await asset(O);
const save = (
  user = MANAGER,
  id = null,
  a = image,
  active = true,
  from = null,
  to = null,
  t = T,
) =>
  rpc(
    user,
    "upsert_pdv_screensaver_media",
    t,
    id,
    a,
    6,
    active,
    from,
    to,
    null,
  );
const get = (t = T) => rpc(CASHIER, "get_pdv_screensaver", t);
assert.deepEqual(await get(), { items: [] });
await assert.rejects(get(O), /FORBIDDEN/);
await assert.rejects(save(CASHIER), /FORBIDDEN/);
await assert.rejects(
  save(MANAGER, null, foreign, true, null, null, O),
  /FORBIDDEN/,
);
await assert.rejects(
  as("anon", null, () => q("select get_pdv_screensaver($1)", [T])),
  /permission denied/,
);
await q(
  "insert into pdv_screensaver_media(tenant_id,asset_id,position,media_type,duration_seconds) values($1,$2,0,'IMAGE',6)",
  [O, foreign],
);
await assert.rejects(
  save(OWNER, await scalar("(select id from pdv_screensaver_media)")),
  /NOT_FOUND/,
);
for (const a of [
  foreign,
  await asset(T, "VIDEO", 61),
  await asset(T, "VIDEO", 60, 31457281),
  ...(await Promise.all(
    ["ARCHIVED", "PRIVATE", "UNPUBLISHED"].map((s) =>
      asset(T, "IMAGE", null, 100, s),
    ),
  )),
])
  await assert.rejects(save(OWNER, null, a), /INVALID_INPUT/);
await save(OWNER, null, image, false);
await save(MANAGER, null, image, true, null, "2000-01-01");
await save(MANAGER, null, image, true, "2099-01-01");
await save(MANAGER, null, await asset(T, "VIDEO", 60, 31457280));
assert.deepEqual(
  (await get()).items.map((i) => i.position),
  [3],
);
let list;
for (let i = 4; i < 10; i++) list = await save();
await assert.rejects(save(), /LIMIT_REACHED/);
const ids = list.items.map((i) => i.id).reverse();
const order = (arr) => rpc(OWNER, "reorder_pdv_screensaver_media", T, arr);
await assert.rejects(order(ids.slice(1)), /INVALID_INPUT/);
await assert.rejects(order(ids.map(() => ids[0])), /INVALID_INPUT/);
assert.deepEqual(
  (await order(ids)).items.map((i) => i.id),
  ids,
);
assert.deepEqual(
  (await rpc(MANAGER, "delete_pdv_screensaver_media", T, ids[1])).items.map(
    (i) => i.position,
  ),
  [0, 1, 2, 3, 4, 5, 6, 7, 8],
);
await q("UPDATE tenant_modules SET enabled=false WHERE tenant_id=$1", [T]);
await assert.rejects(get(), /PDV_V2_DISABLED/);
await assert.rejects(save(), /PDV_V2_DISABLED/);
await assert.rejects(db.exec(down), /PRECONDITION_FAILED/);
await db.exec(
  "ROLLBACK; DELETE FROM pdv_screensaver_media; ALTER FUNCTION get_pdv_screensaver(uuid) SECURITY INVOKER",
);
await assert.rejects(db.exec(down), /PRECONDITION_FAILED/);
await db.exec(
  "ROLLBACK; ALTER FUNCTION get_pdv_screensaver(uuid) SECURITY DEFINER",
);
await db.exec(down);
assert.equal(await scalar("to_regclass('public.pdv_screensaver_media')"), null);
assert.equal(
  await scalar("to_regprocedure('public.get_pdv_screensaver(uuid)')"),
  null,
);
await db.close();
process.stdout.write("E10 PGlite OK\n");
