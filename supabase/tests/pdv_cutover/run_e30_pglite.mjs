import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readdirSync } from 'node:fs';
import { createDb, IDS, read, root } from '../pdv_registers/bootstrap.mjs';
import { prepareDecimalDb } from '../pdv_decimal/bootstrap.mjs';

const { db, ok, q, as, done } = await createDb();
const { T, O, OWNER, MANAGER, OTHER_OWNER, CASHIER } = IDS;
const one = async (p) => (await p).rows[0];
const { product, weighed } = await prepareDecimalDb(db);
const migrations = 'supabase/migrations/';
const files = readdirSync(root + '/' + migrations)
  .filter((f) => /^2026120800(0[2-9]|10)00_/.test(f))
  .sort();
assert.equal(files.length, 9);
const e6 = read(migrations + files.pop());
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
    "SELECT relname,relacl FROM pg_class WHERE relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY relname",
    "SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname",
    "SELECT * FROM information_schema.columns WHERE table_schema='public' ORDER BY table_name,ordinal_position",
    "SELECT conname,pg_get_constraintdef(oid) FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conrelid,conname",
  ])
    result.push((await q(sql)).rows);
  return result;
};
const unit = { productId: product, quantity: 2 };
async function golden() {
  await db.exec('BEGIN');
  try {
    await db.exec(
      "ALTER TABLE orders ALTER COLUMN id SET DEFAULT '70000000-0000-0000-0000-000000000001'",
    );
    return await as('authenticated', OWNER, async () => {
      const result = [];
      for (const suffix of ['', '_v2']) {
        await db.exec('SAVEPOINT sale');
        const sale = await one(
          q(`SELECT process_pos_sale_atomic${suffix}($1,$2,'CASH') summary`, [
            T,
            JSON.stringify([unit]),
          ]),
        );
        result.push(sale);
        await db.exec('RESET ROLE');
        result.push(
          await one(
            q(
              `SELECT product_id,quantity,total_price,stock_quantity FROM order_items i JOIN products p ON p.id=i.product_id`,
            ),
          ),
        );
        await db.exec('ROLLBACK TO sale');
      }
      return result;
    });
  } finally {
    await db.exec('ROLLBACK');
  }
}
await db.exec(e6);
const up = read('supabase/migrations/20261226000100_pdv_e30_cutover.sql');
const down = read('supabase/rollback/20261226000100_pdv_e30_cutover_down.sql');
const source = read('docs/pdv/codex/E30_live_definitions_staging.sql');
// Run the snapshot's actual v3 and cash opening code on E6's local fixtures.
for (const name of ['pos_sale_v3', 'pdv_open_cash_session', '_pdv_v2_enabled']) {
  const start = source.indexOf('CREATE OR REPLACE FUNCTION public.' + name + '(');
  const end = source.indexOf('\n$function$', start);
  assert.ok(start >= 0 && end > start);
  await db.exec(source.slice(start, end) + '\n$function$');
}
const definitions = [
  ...source.matchAll(
    /CREATE OR REPLACE FUNCTION public\.(process_pos_sale_atomic(?:_v2)?|set_tenant_module)\([\s\S]*?\$function\$[\s\S]*?\$function\$/g,
  ),
].map((m) => m[0]);
const pilot = '5a000000-0000-4000-8000-00000000000a';
const market = '69f2f7eb-560c-409c-8d68-cfcfbcbf83f5';
await db.exec(`
 create table private.pdv_e24_restore(signature text);
 create table tenant_pdv_design(tenant_id uuid,published_at timestamptz);
 create table pdv_scale_settings(tenant_id uuid,enabled boolean);
 alter table totem_payment_attempts add status text;
 create table audit(action text);
 create function public.log_audit_event(varchar,varchar,text,varchar,text,text,uuid) returns void language sql as $$ insert into public.audit values($1) $$;
 insert into tenants(id,slug,name) values('${pilot}','pilot','Piloto');
`);
const rpc = (sql, uid = OWNER) =>
  as('authenticated', uid, () => one(q('select ' + sql + ' as result'))).then((r) => r.result);
const check = (uid) => rpc(`pdv_migration_checklist('${T}')`, uid);
const toggle = (enabled, uid) => rpc(`pdv_set_v2('${T}',${enabled})`, uid);
const config = async () =>
  (await one(q("select config from tenant_modules where tenant_id=$1 and module_key='pos'", [T])))
    .config;
const write = async (cfg, key = 'pos') => {
  await rpc(`set_tenant_module('${T}','${key}',true,'${JSON.stringify(cfg)}')`);
  return (
    await one(q('select config from tenant_modules where tenant_id=$1 and module_key=$2', [T, key]))
  ).config;
};
for (const variant of [2, 3])
  for (const newline of ['\n', '\r\n']) {
    const defs = [...definitions.slice(0, 2), definitions[variant]].map((d) =>
      d.replaceAll('\n', newline),
    );
    await db.exec(defs.join(';'));
    for (const def of defs) {
      await db.exec(def.replace('BEGIN', 'BEGIN /* drift */'));
      await assert.rejects(db.exec(up), /PRECONDITION_FAILED/);
      await db.exec('rollback');
      await db.exec(def);
    }
    await q("update tenant_modules set config='{}' where tenant_id=$1 and module_key='pos'", [T]);
    const expected = await golden();
    const other = await write({ pdv_v2: true }, 'pickup');
    const normal = await write({ x: 1 });
    const before = await snapshot();
    await db.exec(up);
    assert.deepEqual(await golden(), expected);
    assert.deepEqual(await write({ pdv_v2: true }, 'pickup'), other);
    assert.deepEqual(await write({ pdv_v2: true, x: 1 }), normal);
    assert.deepEqual(await write({}), normal);
    for (const key of [null, false, 'true', { value: true }]) {
      await q("update tenant_modules set config=$2 where tenant_id=$1 and module_key='pos'", [
        T,
        JSON.stringify({ pdv_v2: key }),
      ]);
      assert.deepEqual(await write({ pdv_v2: true, x: 1 }), { pdv_v2: key, x: 1 });
    }
    await q(
      `update tenant_modules set config='{"pdv_v2":true}' where tenant_id=$1 and module_key='pos'`,
      [T],
    );
    for (const cfg of [{ pdv_v2: false }, { pdv_v2: 'x' }, {}])
      assert.deepEqual(await write({ ...cfg, x: 2 }), { pdv_v2: true, x: 2 });
    for (const suffix of ['', '_v2']) {
      await assert.rejects(rpc(`process_pos_sale_atomic${suffix}('${T}','[]','CASH')`), /PDV_V2_ACTIVE/);
      const row = await one(
        q(
          `select original,pg_get_functiondef(signature::regprocedure) def from private.pdv_e30_restore where signature like 'public.process_pos_sale_atomic${suffix}(%'`,
        ),
      );
      assert.equal(
        row.def.replace(/BEGIN\n    IF public\._pdv_v2_enabled[\s\S]*?END IF;/, 'BEGIN'),
        row.original,
      );
    }
    assert.deepEqual((await q('select tenant_id from private.pdv_v2_allowlist')).rows, [
      { tenant_id: pilot },
    ]);
    await db.exec(down);
    assert.deepEqual(await snapshot(), before);
  }
await db.exec(`insert into tenants(id,slug,name) values('${market}','market','Mercado')`);
await db.exec(up);
assert.deepEqual((await q('select tenant_id from private.pdv_v2_allowlist')).rows, [
  { tenant_id: market },
]);
for (const role of ['anon', 'authenticated', 'service_role'])
  await assert.rejects(
    as(role, OWNER, () => q('select * from private.pdv_v2_allowlist')),
    /permission denied/,
  );
await assert.rejects(
  as('anon', null, () => q(`select pdv_migration_checklist('${T}')`)),
  /permission denied/,
);
for (const uid of [OTHER_OWNER, CASHIER]) await assert.rejects(check(uid), /FORBIDDEN/);
await assert.rejects(toggle(false, MANAGER), /FORBIDDEN/);
const empty = await check(MANAGER);
assert.equal(empty.ready, false);
assert.doesNotMatch(JSON.stringify(empty), /@|Bia|phone|cpf|user_id/i);
await db.exec(`insert into private.pdv_v2_allowlist values('${T}')`);
await assert.rejects(toggle(true), /PDV_NOT_READY/);
const save = (uid, number, name, tenant = T) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [tenant, number, name]),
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
await pair(OWNER, R2);
await pair(OWNER, null);
await pair(OWNER, R3, 'CUSTOMER_DISPLAY');
await pair(OTHER_OWNER, RO, 'POS', O);
const open = (uid, token, amount, reg = null) =>
  as('authenticated', uid, () =>
    q(`SELECT public.pdv_open_cash_session($1,$2,$3) s`, [token, amount, reg]),
  ).then((r) => r.rows[0].s);
assert.deepEqual(
  (await check()).items.filter((i) => i.status === 'pendente').map((i) => i.id),
  ['rules'],
);
assert.equal((await toggle(false)).enabled, false);
assert.equal((await toggle(false)).enabled, false);
assert.deepEqual(await config(), { x: 2 });
const rules = {
  pdv_show_difference: true,
  pdv_blind_close: true,
  pdv_withdrawal_limit: 100,
  pdv_close_diff_limit: 1,
  x: 2,
};
await write(rules);
assert.equal((await check()).ready, true);
for (const [item, setup] of [
  ['register', 'update pdv_registers set active=false'],
  ['device', 'update pdv_devices set revoked_at=now()'],
  [
    'operators',
    `update staff_profiles set active=false;
 insert into staff_profiles(tenant_id,user_id,username,display_name,role,active)
 values('${T}','${OWNER}','owner','Perfil A','MANAGER',false),('${T}','${MANAGER}','manager','Perfil B','MANAGER',false)`,
  ],
]) {
  await db.exec('begin;' + setup);
  const result = await check();
  assert.equal(result.items.find((i) => i.id === item).status, 'pendente');
  assert.equal(result.ready, false);
  await db.exec('rollback');
}
await db.exec(`update tenant_modules set enabled=false where tenant_id='${T}' and module_key='pos'`);
await assert.rejects(toggle(true), /PDV_NOT_READY/);
await write(rules);

await db.exec(`delete from private.pdv_v2_allowlist where tenant_id='${T}'`);
await assert.rejects(toggle(true), /PDV_V2_NOT_RELEASED/);
await db.exec(`insert into private.pdv_v2_allowlist values('${T}'); truncate audit`);
for (let i = 0; i < 2; i++) assert.equal((await toggle(true)).enabled, true);
assert.deepEqual(await config(), { ...rules, pdv_v2: true });
assert.equal((await q("select * from audit where action='PDV_V2_CHANGED'")).rows.length, 1);
await open(CASHIER, P1.device_token, 0);
const sale = await one(
  as('authenticated', CASHIER, () =>
    q('select pos_sale_v3($1,$2,$3,$4) result', [
      P1.device_token,
      JSON.stringify([unit]),
      JSON.stringify([{ method: 'PIX', amount: 2 }]),
      randomUUID(),
    ]),
  ),
);
assert.ok(sale.result.cashSessionId);
assert.equal((await check()).open, true);
await assert.rejects(toggle(false), /CASH_SESSION_OPEN/);
await db.exec('grant execute on function pdv_set_v2(uuid,boolean) to anon');
await assert.rejects(db.exec(down), /ROLLBACK_REFUSED/);
await db.exec('rollback');
ok('E30', true);
done();
