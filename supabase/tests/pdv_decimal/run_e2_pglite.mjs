import assert from 'node:assert/strict';
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { createDb, IDS, read } from '../pdv_registers/bootstrap.mjs';

const { db, as } = await createDb();
const migrations = 'supabase/migrations/';
const rollbacks = 'supabase/rollback/';
const files = [
  '20261208000700_pdv_e2_decimal_ready_functions',
  '20261208000800_pdv_e2_order_items_quantity_numeric',
  '20261208000900_pdv_e2_enable_decimal_for_weighed_products',
];
const up = i => read(migrations + files[i] + '.sql');
const down = i => read(rollbacks + files[i] + '_down.sql');
const rows = async (sql, args) => (await db.query(sql, args)).rows;
let passed = 0;
async function check(name, test) {
  await test();
  passed++;
  console.log('PASS', name);
}
async function reject(sql, args, code, message) {
  await assert.rejects(db.query(sql, args), error => error.code === code && message.test(error.message));
}

const product = '20000000-0000-0000-0000-000000000001';
const weighed = '20000000-0000-0000-0000-000000000002';
const order = '50000000-0000-0000-0000-000000000001';
const tab = '51000000-0000-0000-0000-000000000001';
const diningTable = '52000000-0000-0000-0000-000000000001';
const offer = '55000000-0000-0000-0000-000000000001';
const campaign = '55000000-0000-0000-0000-000000000002';
const campaignItem = '55000000-0000-0000-0000-000000000003';
await db.exec(`
SET check_function_bodies = off;
CREATE SCHEMA private;
CREATE TABLE public.promotion_carousel_items(
 id uuid, carousel_id uuid, tenant_id uuid, product_id uuid, is_active boolean,
 discount_type text, discount_value numeric, unit_limit integer, units_sold integer,
 start_at timestamptz, end_at timestamptz
);
CREATE TABLE public.promotion_carousels(
 id uuid, tenant_id uuid, is_active boolean, show_in_store boolean, start_at timestamptz, end_at timestamptz
);
CREATE TABLE private.antibot_originals(signature text PRIMARY KEY, definition text NOT NULL, private_signature text NOT NULL);
CREATE TABLE public.products(
  id uuid PRIMARY KEY, tenant_id uuid NOT NULL, name text NOT NULL, unit text NOT NULL,
  price numeric(10,2), promotional_price numeric(10,2), stock_quantity numeric(14,3),
  stock_unit text DEFAULT 'un', updated_at timestamptz, is_active boolean NOT NULL DEFAULT true,
  sold_by_weight boolean NOT NULL DEFAULT false, carousel_only boolean NOT NULL DEFAULT false,
  category_id uuid
);
CREATE TABLE public.order_items(
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid REFERENCES public.orders(id),
  product_id uuid REFERENCES public.products(id), product_name text, quantity integer NOT NULL CHECK (quantity>0),
  unit_price numeric(10,2) CHECK (unit_price>=0), total_price numeric(10,2) CHECK (total_price>=0),
  discount_amount numeric(10,2) CHECK (discount_amount>=0), original_unit_price numeric(10,2),
  notes text, unit text, station text, offer_id uuid, card_id uuid, item_kind text
);
CREATE INDEX menu_best_sellers_items_idx ON public.order_items(order_id, product_id) INCLUDE(quantity);
CREATE TABLE public.tab_sessions(
 id uuid, tab_id uuid, tenant_id uuid, display_name text, auth_user_id uuid,
 expires_at timestamptz, ended_reason text, approved_at timestamptz
);
CREATE TABLE public.dining_tabs(id uuid, tenant_id uuid, table_id uuid, status text);
CREATE TABLE public.dining_tables(id uuid, active boolean);
INSERT INTO public.dining_tables VALUES ('${diningTable}',true);
INSERT INTO public.dining_tabs VALUES ('${tab}','${IDS.T}','${diningTable}','OPEN');
INSERT INTO public.tenant_modules(tenant_id,module_key,enabled,config)
 VALUES ('${IDS.T}','dine_in',true,'{"round_limit":100000}');
CREATE TABLE public.tenant_settings(
 tenant_id uuid, is_open boolean, min_order_value numeric, delivery_fee numeric,
 free_delivery_threshold numeric, default_prep_time_minutes integer
);
INSERT INTO public.tenant_settings VALUES ('${IDS.T}',true,0,0,NULL,15);
-- The standalone antibot suite exercises the request guard independently.
CREATE FUNCTION private.antibot_guard(text,text,text) RETURNS text LANGUAGE sql AS $$ SELECT NULL::text $$;
CREATE TABLE public.stock_reservations(
 id uuid NOT NULL DEFAULT gen_random_uuid(), order_item_id uuid PRIMARY KEY, tenant_id uuid, order_id uuid, product_id uuid,
 location_id uuid, quantity numeric(14,3), unit text, status text DEFAULT 'ACTIVE',
 created_at timestamptz DEFAULT now(), closed_at timestamptz
);
CREATE FUNCTION public._stock_default_location(uuid) RETURNS uuid LANGUAGE sql AS $$ SELECT $1 $$;
CREATE TABLE public.inventory_movements(
  created_at timestamptz DEFAULT now(), order_id uuid, location_id uuid, unit text, actor_user_id uuid,

  tenant_id uuid, product_id uuid, product_name text, quantity numeric(14,3), type text, reference_id text,
  reason text, previous_stock numeric(14,3), new_stock numeric(14,3), created_by_name text
);
CREATE TABLE public.totem_payment_settings(tenant_id uuid, timeout_seconds int, provider text);
CREATE TABLE public.totem_payment_attempts(tenant_id uuid, order_id uuid, device_id uuid, provider text, amount numeric, expires_at timestamptz);
CREATE FUNCTION public._totem_device_ok(text) RETURNS TABLE(o_device uuid,o_tenant uuid,o_label text)
LANGUAGE sql AS $$ SELECT '53000000-0000-0000-0000-000000000001'::uuid,'${IDS.T}'::uuid,'Totem'::text $$;
CREATE FUNCTION public._totem_payment_response(uuid,uuid,uuid) RETURNS jsonb
LANGUAGE sql AS $$ SELECT public._checkout_order_summary($1,false) $$;
CREATE TABLE public.tenant_payment_settings(tenant_id uuid, pix_enabled boolean);
CREATE TABLE public.customers(id uuid DEFAULT gen_random_uuid(), tenant_id uuid, user_id uuid, name text, phone text, email text, origin text,
 total_orders integer, ltv_amount numeric, first_order_date date, last_order_date date, updated_at timestamptz);
CREATE TABLE public.order_status_history(order_id uuid, status text, note text, changed_by text);
CREATE TABLE public.campaign_cards(
 id uuid, tenant_id uuid, campaign_id uuid, commercial_mode text, offer_id uuid, product_id uuid, card_promotional_price numeric,
 custom_name text, custom_price numeric, custom_original_price numeric, custom_fulfillment text, custom_max_qty_per_order integer,
 custom_usage_limit_per_customer integer, custom_times_used integer DEFAULT 0, custom_usage_limit integer
);
CREATE TABLE public.offers(
 id uuid, tenant_id uuid, product_id uuid, has_promo_checkout boolean, promo_price numeric, promo_fulfillment text,
 promo_max_qty_per_order integer, promo_usage_limit_per_customer integer, promo_times_used integer DEFAULT 0, promo_usage_limit integer
);
CREATE FUNCTION public._offer_is_live(uuid,timestamptz) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION public._record_server_campaign_event(uuid, text) RETURNS void LANGUAGE sql AS $$ SELECT $$;
CREATE TABLE public.carousel_kit_order_consumptions(
 tenant_id uuid, order_id uuid, product_id uuid, quantity integer, restored_at timestamptz
);
CREATE TABLE public.carousel_kit_components(tenant_id uuid, item_id uuid, product_id uuid, quantity integer);
ALTER TABLE public.orders
 ADD COLUMN customer_id uuid, ADD COLUMN customer_name text, ADD COLUMN customer_phone text,
 ADD COLUMN customer_email text, ADD COLUMN delivery_address text, ADD COLUMN address_details jsonb,
 ADD COLUMN subtotal numeric(10,2), ADD COLUMN delivery_fee numeric(10,2), ADD COLUMN discount numeric(10,2),
 ADD COLUMN payment_method text, ADD COLUMN payment_status text, ADD COLUMN fulfillment_type text,
 ADD COLUMN notes text, ADD COLUMN origin text, ADD COLUMN prep_time_minutes integer,
 ADD COLUMN idempotency_key uuid, ADD COLUMN coupon_id uuid, ADD COLUMN coupon_code text,
 ADD COLUMN tab_id uuid, ADD COLUMN round_no integer, ADD COLUMN ordered_by_session_id uuid,
 ADD COLUMN campaign_id uuid, ADD COLUMN card_id uuid, ADD COLUMN offer_id uuid, ADD COLUMN attribution_source text,
 ADD COLUMN awaiting_online_payment boolean;
CREATE TABLE public.categories(id uuid, tenant_id uuid, station text);
INSERT INTO public.products (id,tenant_id,name,unit,price,stock_quantity,sold_by_weight)
VALUES ('${product}','${IDS.T}','Unidade','un',1.00,1000,false),
       ('${weighed}','${IDS.T}','Peso','kg',49.90,5,true);
INSERT INTO public.offers (id,tenant_id,product_id,has_promo_checkout,promo_price,promo_usage_limit_per_customer)
 VALUES ('${offer}','${IDS.T}','${product}',true,0.75,2);
INSERT INTO public.promotion_carousels VALUES ('${campaign}','${IDS.T}',true,true,NULL,NULL);
INSERT INTO public.promotion_carousel_items
 (id,tenant_id,carousel_id,product_id,is_active,discount_type,discount_value,unit_limit,units_sold)
 VALUES ('${campaignItem}','${IDS.T}','${campaign}','${product}',true,'PROMOTIONAL_PRICE',0.70,100,0);
INSERT INTO public.carousel_kit_components VALUES ('${IDS.T}','${campaignItem}','${weighed}',1);
INSERT INTO public.orders (id, tenant_id) VALUES ('${order}', '${IDS.T}');
`);

const dump = read('docs/pdv/codex/E2_live_definitions_staging.sql');
const readers = read('supabase/tests/pdv_decimal/staging_reader_definitions.sql');
const exported = text => [...text.matchAll(/^CREATE OR REPLACE FUNCTION ([\w.]+)\([\s\S]*?\$function\$[\s\S]*?\$function\$/gm)];
for (const [sql, name] of exported(dump).concat(exported(readers))) {
  if (name.startsWith('private.antibot_') && !name.startsWith('private.antibot_process_checkout_')) {
    // Reproduce the snapshot generation and original-definition row used by the antibot migration.
    const publicName = name.replace('private.antibot_', 'public.');
    const original = sql.replace('FUNCTION ' + name + '(', 'FUNCTION ' + publicName + '(');
    await db.exec(original);
    await db.query(`
      INSERT INTO private.antibot_originals
      SELECT $1 || '(' || pg_get_function_identity_arguments(oid) || ')', pg_get_functiondef(oid),
        $2 || '(' || pg_get_function_identity_arguments(oid) || ')'
      FROM pg_proc WHERE proname = $3 AND pronamespace = 'public'::regnamespace
    `, [publicName, name, publicName.split('.')[1]]);
    await db.exec(original.replace('FUNCTION ' + publicName + '(', 'FUNCTION ' + name + '('));
  } else {
    await db.exec(sql);
  }
}

await db.exec(`
ALTER TABLE public.customers ADD CONSTRAINT customers_tenant_id_id_key UNIQUE (tenant_id,id);
ALTER TABLE public.orders ADD CONSTRAINT orders_tenant_id_id_key UNIQUE (tenant_id,id);
`);
const couponMigration = '20261006000200_n2_coupons_checkout_v2_pos_and_reversal.sql';
const couponSource = read(migrations + couponMigration);
await db.exec(couponSource.slice(couponSource.indexOf('CREATE TABLE public.coupons ('),
  couponSource.indexOf('CREATE INDEX idx_coupon_redemptions_coupon ')));
async function extract(file, start) {
  const source = read(migrations + file);
  const offset = source.indexOf(start);
  assert.notEqual(offset, -1, start);
  const delimiter = source.slice(offset).match(/AS\s+(\$\w*\$)/i)[1];
  const body = source.indexOf(delimiter, offset);
  return source.slice(offset, source.indexOf(delimiter, body + delimiter.length) + delimiter.length);
}
const foundations = '20261006000100_n1_foundations_preflight_order_hardening_payment_settings.sql';
const carousel = read(migrations + '20261115000100_carousel_promotional_products.sql');
const stock = read(migrations + '20261020003100_stock_phase1.sql');
await db.exec(await extract(foundations, 'CREATE OR REPLACE FUNCTION public._restock_order_items('));
await db.exec(await extract('20261006000500_n5_campaigns_cards_analytics_attribution.sql',
  'CREATE OR REPLACE FUNCTION public._insert_order_lines('));
await db.exec(stock.slice(stock.indexOf('DO $widen$'), stock.indexOf('END\n$widen$;') + 'END\n$widen$;'.length));
await db.exec(`
CREATE TABLE public._carousel_20261115_restore(signature text PRIMARY KEY, definition text NOT NULL);
INSERT INTO public._carousel_20261115_restore
SELECT oid::regprocedure::text, pg_get_functiondef(oid) FROM pg_proc
WHERE pronamespace='public'::regnamespace AND proname IN ('_restock_order_items','_insert_order_lines');
`);
for (const base of ['_carousel_restock_base', '_carousel_insert_base']) {
  const rename = carousel.indexOf(`'public.${base}(');`);
  assert.notEqual(rename, -1);
  const start = carousel.lastIndexOf('DO $$ DECLARE d text;', rename);
  const end = carousel.indexOf('END $$;', rename) + 'END $$;'.length;
  await db.exec(carousel.slice(start, end));
}
const readerSources = [
  ['20261115000100_carousel_promotional_products.sql','CREATE OR REPLACE FUNCTION public._insert_order_lines('],
  ['20261115000100_carousel_promotional_products.sql','CREATE OR REPLACE FUNCTION public._restock_order_items('],
  ...['_coupon_compute_discount', '_coupon_evaluate', '_coupon_message', '_coupon_lock_and_quote',
    '_coupon_consume', '_coupon_reverse_for_order'].map(name => [couponMigration, 'CREATE OR REPLACE FUNCTION public.' + name + '(']),
  ['20261006000100_n1_foundations_preflight_order_hardening_payment_settings.sql','CREATE OR REPLACE FUNCTION public.has_tenant_scoped_role('],
  ['20261017001700_delivery_fee_split.sql','CREATE OR REPLACE FUNCTION public._delivery_fee_policy('],
  ['20261017001700_delivery_fee_split.sql','CREATE OR REPLACE FUNCTION public._delivery_fee_customer_part('],
  ['20261019002600_dine_in.sql','CREATE OR REPLACE FUNCTION public._dine_in_config('],
  ['20261104000600_entrega1_3_c.sql','CREATE FUNCTION public._salon_lock_tenant('],
  ['20261115000100_carousel_promotional_products.sql', 'CREATE OR REPLACE FUNCTION public._price_items('],
  ['20261017001400_pos_sale_notes.sql', 'CREATE OR REPLACE FUNCTION public.process_pos_sale_atomic('],
  ['20261019002500_product_option_groups.sql', 'CREATE OR REPLACE FUNCTION public.process_pos_sale_atomic_v2('],
  ['20261006000100_n1_foundations_preflight_order_hardening_payment_settings.sql', 'CREATE OR REPLACE FUNCTION public._tenant_role_of_caller('],
  ['20261006000200_n2_coupons_checkout_v2_pos_and_reversal.sql', 'CREATE OR REPLACE FUNCTION public.normalize_coupon_code('],
  ['20261024003700_legal_and_data_rights.sql', 'CREATE FUNCTION public.export_my_customer_data('],
  ['20261019002500_product_option_groups.sql', 'CREATE OR REPLACE FUNCTION public.get_customer_order_by_id('],
  ['20261112000100_reorder_best_sellers.sql', 'CREATE FUNCTION public.get_session_reorder_items('],
];
for (const [file, start] of readerSources) {
  await db.exec(await extract(file, start));
}
await db.exec(`
REVOKE ALL ON FUNCTION public._price_items(uuid,jsonb,boolean),
public._resolve_promotional_terms(uuid,uuid,uuid,uuid,integer,boolean) FROM PUBLIC, anon, authenticated;
`);
const triggers = [
  ['20261020003100_stock_phase1.sql', 'stock_reserve_legacy_sale'],
  ['20261020003100_stock_phase1.sql', 'stock_order_reservation_lifecycle'],
  ['20261115000100_carousel_promotional_products.sql', 'carousel_order_guard'],
  ['20261019002600_dine_in.sql', 'order_item_dine_in_station'],
  ['20261019002500_product_option_groups.sql', 'order_item_product_options_snapshot'],
  ['20261006000100_n1_foundations_preflight_order_hardening_payment_settings.sql', 'trg_order_items_protect'],
];
for (const [file, name] of triggers) {
  await db.exec(read(migrations + file).match(new RegExp('CREATE TRIGGER ' + name + '\\b[\\s\\S]*?;'))[0]);
}
await db.exec("SELECT set_config('app.product_option_items','[]',false)");
const sqlPrice = 'SELECT * FROM public._price_items($1,$2::jsonb,true)';
const args = lines => [IDS.T, JSON.stringify(lines)];
const line = (productId, quantity) => ({ productId, quantity });
const price = async lines => (await rows(sqlPrice, args(lines))).map(row => ({
  ...row, r_quantity: Number(row.r_quantity), r_stock: Number(row.r_stock),
}));
const defs = () => rows(`
  SELECT p.oid::regprocedure::text AS signature, pg_get_functiondef(p.oid), p.proacl, p.proconfig, p.prosecdef
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','private') AND prokind='f' ORDER BY 1
`);
const data = () => rows(`
  SELECT quantity::numeric(14,3) AS quantity, unit_price, total_price
  FROM order_items ORDER BY id
`);
async function write(quantity, orderId = order) {
  return rows(`SELECT public._carousel_insert_base($1,$2,jsonb_build_array(jsonb_build_object(
    'product_id',$3::uuid,'name','Peso','quantity',$4::numeric,'unit','kg','unit_price',49.90,'is_promotional',false)
    ),0,0,'Teste')::text AS result`, [orderId, IDS.T, weighed, quantity]);
}
const sell = (items, wrapper = true, coupon = null) => as('authenticated', IDS.OWNER, () => rows(
  `SELECT public.process_pos_sale_atomic${wrapper ? '_v2' : ''}($1,$2::jsonb,'CASH',p_coupon_code => $3)::text AS result`, [...args(items), coupon],
));
const checkout = (items, coupon = null) => as('authenticated', IDS.OWNER, () => rows(`
  SELECT public.process_checkout_atomic_v3(
    'adegaze','Cliente','11900000000','',NULL,'CASH','PICKUP',NULL,$1::jsonb,$2
  )::text AS result
`, [JSON.stringify(items), coupon]));
const round = items => as('authenticated', IDS.OWNER, () => rows(`
  SELECT public.submit_round($1::jsonb,gen_random_uuid(),NULL,$2)::text AS result
`, [JSON.stringify(items), tab]));
await write(2);
const goldenOrder = '54000000-0000-0000-0000-000000000001';
const checkoutSql = (version, method = 'CASH', fulfillment = 'PICKUP') =>
  `public.process_checkout_atomic_v${version}('adegaze','Cliente','11900000000','Rua A',NULL,'${method}','${fulfillment}',NULL,$1::jsonb,$2)`;
const posSql = (wrapper, method = 'CASH') =>
  `public.process_pos_sale_atomic${wrapper ? '_v2' : ''}('${IDS.T}',$1::jsonb,'${method}',p_coupon_code => $2)`;
const roundSql = `public.submit_round($1::jsonb,gen_random_uuid(),NULL,'${tab}')`;
const totemSql = "public.create_totem_order('fixture',$1::jsonb,gen_random_uuid())";
const promotionalSql = `public.process_promotional_checkout_atomic(
  'adegaze',NULL,NULL,'${offer}',2,'Cliente','11900000000','',NULL,'CASH','PICKUP',NULL
)`;
const goldenSales = [
  ...[1, 2, 5, 999].flatMap(quantity =>
    [posSql(false), posSql(true), checkoutSql(2), checkoutSql(3), roundSql]
      .map(sql => ({ sql, items: [line(product, quantity)] }))),
  ...[posSql(false), checkoutSql(3), roundSql, totemSql].map(sql => ({
    sql, items: [{ ...line(product, 2), notes: 'A' }, { ...line(product, 1), notes: 'B' }],
  })),
  { sql: checkoutSql(3, 'PIX'), items: [line(product, 2)] },
  { sql: checkoutSql(2, 'CASH', 'DELIVERY'), items: [line(product, 2)] },
  { sql: checkoutSql(3), items: [line(product, 1)], minimum: 5 },
  { sql: posSql(true), items: [line(product, 5)], stock: 5 },
  { sql: posSql(true), items: [line(product, 6)], stock: 5 },
  { sql: checkoutSql(3), items: [line(product, 3)], coupon: 'PERCENT' },
  { sql: posSql(true), items: [line(product, 3)], coupon: 'FIXED' },
  { sql: checkoutSql(3), items: [line(product, 2)], promotional: true },
  { sql: checkoutSql(3), items: [line(product, 2)], cancel: true },
  { sql: totemSql, items: [line(product, 100)] },
  { sql: promotionalSql, items: [] },
  { sql: checkoutSql(3), items: [{ ...line(product, 2), source: 'campaign', campaignItemId: campaignItem }] },
];
async function observeSale(database, scenario) {
  const query = async (sql, params) => (await database.query(sql, params)).rows;
  await database.exec('BEGIN');
  try {
    await database.exec(`
      ALTER TABLE orders ALTER COLUMN id SET DEFAULT '${goldenOrder}';
      DELETE FROM public.security_rate_limits;
      INSERT INTO coupons(tenant_id,code,discount_type,discount_value) VALUES
        ('${IDS.T}','PERCENT','PERCENTAGE',10),('${IDS.T}','FIXED','FIXED_AMOUNT',2);
    `);
    await query('UPDATE products SET stock_quantity=$2,promotional_price=$3 WHERE id=$1',
      [product, scenario.stock ?? 1000, scenario.promotional ? 0.75 : null]);
    await query('UPDATE tenant_settings SET min_order_value=$1,delivery_fee=5', [scenario.minimum ?? 0]);
    await query("SELECT set_config('request.jwt.claims',$1,true)", [JSON.stringify({ sub: IDS.OWNER, role: 'authenticated' })]);
    await database.exec('SET LOCAL ROLE authenticated');
    const params = scenario.sql.includes('$1') ? [JSON.stringify(scenario.items)] : [];
    if (scenario.sql.includes('$2')) params.push(scenario.coupon ?? null);
    const [{ result }] = await query('SELECT ' + scenario.sql + '::text AS result', params);
    await database.exec('RESET ROLE');
    if (scenario.cancel) {
      await query("SELECT public._carousel_restock_base($1,'Teste')", [goldenOrder]);
      await query("UPDATE orders SET status='CANCELLED' WHERE id=$1", [goldenOrder]);
    }
    return {
      result,
      orders: await query('SELECT subtotal,discount,total_amount,delivery_fee,status FROM orders WHERE id=$1', [goldenOrder]),
      items: await query(`SELECT product_id, quantity::numeric(14,3), unit_price,total_price,discount_amount,notes,unit
                          FROM order_items WHERE order_id=$1 ORDER BY product_id,notes`, [goldenOrder]),
      stock: await query('SELECT stock_quantity FROM products ORDER BY id'),
      ledger: await query(`SELECT product_id, quantity, type, reason, previous_stock, new_stock, created_by_name
                           FROM inventory_movements WHERE reference_id=$1 ORDER BY product_id,type`, [goldenOrder]),
      coupons: await query('SELECT code,times_used FROM coupons ORDER BY code'),
      promotion: await query('SELECT promo_times_used FROM offers ORDER BY id'),
      carousel: await query('SELECT units_sold FROM promotion_carousel_items ORDER BY id'),
      kit: await query('SELECT product_id,quantity FROM carousel_kit_order_consumptions WHERE order_id=$1 ORDER BY product_id', [goldenOrder]),
    };
  } catch (error) { return { code: error.code, message: error.message }; }
  finally { await database.exec('ROLLBACK'); }
}
const baseline = new PGlite({ loadDataDir: await db.dumpDataDir(), extensions: { pgcrypto } });
const preSales = [];
for (const scenario of goldenSales) preSales.push(await observeSale(baseline, scenario));
await baseline.close();
for (const [index, scenario] of goldenSales.entries()) {
  if (scenario.minimum || scenario.stock === 5 && scenario.items[0].quantity === 6
      || scenario.sql === totemSql && scenario.items[0].quantity === 100) continue;
  assert.equal(preSales[index].orders?.length, 1, JSON.stringify({scenario, baseline: preSales[index]}));
}
if (process.argv.includes('--baseline')) {
  await db.close();
  console.log(`${preSales.length} baseline sale scenarios captured`);
  process.exit(0);
}
const initialDefs = await defs();
const initialData = await data();
const initialStock = await rows('SELECT stock_quantity FROM products ORDER BY id');
const initialSnapshots = await rows('SELECT * FROM private.antibot_originals ORDER BY signature');
const index = await rows("SELECT pg_get_indexdef('menu_best_sellers_items_idx'::regclass)");
const valid = [
  ...[1, 2, 5, 999].flatMap(q => [[line(product, q)], [line(weighed, q)]]),
  [line(product, 1), line(product, 2)],
  [line(product, 1), line(weighed, 2)],
  [{ ...line(product, 1), notes: '  sem sal  ' }],
  [{ ...line(product, 1), notes: 'A' }, { ...line(product, 2), notes: 'B' }],
  [{ ...line(weighed, 1), notes: '' }],
  [{ ...line(product, 3), options: [] }],
  [{ ...line(product, 1), source: 'catalog' }],
];
const invalid = [
  [], [null], [{}], [{ ...line(product, 2), extra: true }], [line('unknown', 1)],
  [line(product, 0)], [line(product, -1)], [line(product, 1.5)], [line(product, '2')],
  [line(product, null)], [line(product, undefined)], [line(product, 1000)],
  [line(product, 500), line(product, 500)],
  Array.from({ length: 101 }, () => line(product, 1)),
  [line('20000000-0000-0000-0000-000000000099', 1)],
];
const capture = async cart => {
  try { return { rows: await price(cart) }; }
  catch (error) { return { code: error.code, message: error.message }; }
};
const golden = await Promise.all([...valid, ...invalid].map(capture));
// Tamper with one required fragment per routine. Full fingerprints must also
// reject body changes outside the edited fragments.
const guards = new Map();
for (const [, signature, fingerprint, fragment] of up(0).matchAll(/\(\$e2text\$([^$]+)\$e2text\$, (NULL|\$e2text\$[a-f0-9,]+\$e2text\$), \$e2text\$([\s\S]*?)\$e2text\$/g)) {
  if (!guards.has(signature)) guards.set(signature, { fingerprint, fragment });
}
assert.equal(guards.size, 22);
for (const [signature, { fingerprint, fragment }] of guards) {
  await check('definition guard: ' + signature, async () => {
    const [{ definition }] = await rows('SELECT pg_get_functiondef($1::regprocedure) AS definition', [signature]);
    const altered = fingerprint === 'NULL'
      ? definition.replace(fragment, fragment.replace(',', ' ,'))
      : definition.replace('AS $function$', 'AS $function$ /* E2 tamper test */');
    assert.notEqual(altered, definition);
    await db.exec(altered);
    const before = await defs();
    await assert.rejects(db.exec(up(0)), error =>
      error.message.startsWith('PRECONDITION_FAILED:') && error.message.includes(signature));
    await db.exec('ROLLBACK');
    assert.deepEqual(await defs(), before);
    await db.exec(definition);
  });
}
// Production had six functions whose bodies were deployed with Windows line endings (CRLF).
// The guard fingerprints the text without CR, the patched text is clean LF, and rollback must
// restore the exact CRLF bytes (in the function and in the antibot snapshot).
await check('CRLF production definitions: 00700 -> 00800 -> 00900 -> rollback restores CRLF byte for byte', async () => {
  const crlfSignatures = [
    'private.antibot_validate_coupon(text, text, jsonb)',
    'public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)',
    'public._carousel_restock_base(uuid, text)',
    'public._checkout_order_summary(uuid, boolean)',
    'public._resolve_promotional_terms(uuid, uuid, uuid, uuid, integer, boolean)',
    'public.validate_coupon_pos(uuid, text, jsonb, uuid)',
  ];
  const marker = '$function$';
  const toCrlf = text => {
    const start = text.indexOf(marker) + marker.length, end = text.lastIndexOf(marker);
    return text.slice(0, start) + text.slice(start, end).replace(/\n/g, '\r\n') + text.slice(end);
  };
  const originals = new Map();
  for (const signature of crlfSignatures) {
    const [{ definition }] = await rows('SELECT pg_get_functiondef($1::regprocedure) AS definition', [signature]);
    assert.ok(!definition.includes('\r'));
    originals.set(signature, definition);
    await db.exec(toCrlf(definition));
    if (signature.startsWith('private.antibot_')) {
      const body = definition.slice(definition.indexOf(marker) + marker.length, definition.lastIndexOf(marker));
      const updated = await rows(
        "UPDATE private.antibot_originals SET definition = replace(definition, $1, $2) WHERE split_part(private_signature, '(', 1) = $3 AND strpos(definition, $1) > 0 RETURNING 1",
        [body, body.replace(/\n/g, '\r\n'), signature.split('(')[0]]);
      assert.equal(updated.length, 1);
    }
  }
  const crlfDefs = await defs();
  const crlfSnapshots = await rows('SELECT * FROM private.antibot_originals ORDER BY signature');
  assert.ok(crlfDefs.some(row => row.pg_get_functiondef.includes('\r')));
  assert.ok(crlfSnapshots.some(row => row.definition.includes('\r')));
  await db.exec(up(0));
  await db.exec(up(1));
  await db.exec(up(2));
  for (const signature of crlfSignatures) {
    const [{ definition }] = await rows('SELECT pg_get_functiondef($1::regprocedure) AS definition', [signature]);
    assert.ok(!definition.includes('\r'), signature + ' keeps CR after E2');
  }
  assert.ok(!(await rows('SELECT definition FROM private.antibot_originals')).some(row =>
    row.definition.includes('E2 tamper')));
  const stored = await rows('SELECT signature, definition FROM private.pdv_e2_step_7_restore WHERE signature = ANY($1)', [crlfSignatures]);
  assert.equal(stored.length, crlfSignatures.length);
  assert.ok(stored.every(row => row.definition.includes('\r')), 'rollback copy keeps the original CR');
  await db.exec(down(2));
  await db.exec(down(1));
  await db.exec(down(0));
  assert.deepEqual(await defs(), crlfDefs);
  assert.deepEqual(await rows('SELECT * FROM private.antibot_originals ORDER BY signature'), crlfSnapshots);
  for (const [signature, definition] of originals) await db.exec(definition);
  await db.exec('TRUNCATE private.antibot_originals');
  for (const row of initialSnapshots) {
    await db.query('INSERT INTO private.antibot_originals(signature, definition, private_signature) VALUES ($1,$2,$3)',
      [row.signature, row.definition, row.private_signature]);
  }
  assert.deepEqual(await defs(), initialDefs);
  assert.deepEqual(await rows('SELECT * FROM private.antibot_originals ORDER BY signature'), initialSnapshots);
});
await check('stage 1 apply and rollback restores definitions, grants, snapshots and integer rows', async () => {
  await db.exec(up(0));
  assert.deepEqual(await data(), initialData);
  const after = await defs();
  const changed = after.filter((row, index) => row.pg_get_functiondef !== initialDefs[index].pg_get_functiondef);
  assert.equal(changed.length, guards.size);
  assert.deepEqual(after.map(({ pg_get_functiondef, ...metadata }) => metadata),
    initialDefs.map(({ pg_get_functiondef, ...metadata }) => metadata));
  await db.exec(down(0));
  assert.deepEqual(await defs(), initialDefs);
  assert.deepEqual(await rows('SELECT * FROM private.antibot_originals ORDER BY signature'), initialSnapshots);
  await db.exec(up(0));
});
await check('stage 2 keeps the index, triggers and integer rows through up/down/up', async () => {
  const triggerDefs = () => rows("SELECT pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid='order_items'::regclass AND NOT tgisinternal ORDER BY tgname");
  const expectedTriggers = await triggerDefs();
  assert.equal(expectedTriggers.length, 4);
  for (const sql of [up(1), down(1), up(1)]) {
    await db.exec(sql);
    assert.deepEqual(await triggerDefs(), expectedTriggers);
    assert.deepEqual(await rows("SELECT pg_get_indexdef('menu_best_sellers_items_idx'::regclass)"), index);
    assert.deepEqual(await data(), initialData);
    assert.deepEqual(await rows('SELECT stock_quantity FROM products ORDER BY id'), initialStock);
  }
});
await check('stage 3 rollback and reapply restore integer-only validation', async () => {
  const before = await defs();
  await db.exec(up(2));
  await db.exec(down(2));
  assert.deepEqual(await defs(), before);
  await reject(sqlPrice, args([line(weighed, 0.3)]), 'P0001', /INVALID_QUANTITY/);
  await db.exec(up(2));
});
for (const [index, cart] of [...valid, ...invalid].entries()) {
  await check('integer or malformed cart ' + (index + 1), async () => {
    const expected = golden[index];
    if (expected.rows) {
      for (const row of expected.rows) {
        if (row.r_product_id === weighed) row.r_stock = Number(initialStock[1].stock_quantity);
      }
    }
    assert.deepEqual(await capture(cart), expected);
  });
}
for (const [index, scenario] of goldenSales.entries()) {
  await check('integer sale golden master ' + (index + 1), async () => {
    assert.deepEqual(await observeSale(db, scenario), preSales[index]);
  });
}
await check('totem rejects weighed products', async () => {
  const scenario = { sql: totemSql, items: [line(weighed, 0.3)] };
  assert.deepEqual(await observeSale(db, scenario), {
    code: '22023', message: 'INVALID_TOTEM_ORDER: produto vendido por peso indisponível no totem',
  });
});
await check('exact decimal aggregation, limits and campaign rejection', async () => {
  const [item] = await price([line(weighed, 0.1), line(weighed, 0.2)]);
  assert.equal(item.r_quantity, 0.3);
  assert.equal((await price([line(weighed, 0.001)]))[0].r_quantity, 0.001);
  assert.equal((await price([line(weighed, 9999.999)]))[0].r_quantity, 9999.999);
  for (const q of [0, -1, 0.0005, '0.300', 10000]) {
    await reject(sqlPrice, args([line(weighed, q)]), 'P0001', /INVALID_QUANTITY/);
  }
  await reject(sqlPrice, args([{...line(weighed, 0.3), source: 'campaign'}]), 'P0001', /INVALID_QUANTITY/);
});
await check('decimal order line, ledger and refusal guards', async () => {
  const before = (await rows('SELECT stock_quantity FROM products WHERE id=$1', [weighed]))[0].stock_quantity;
  const [{ result }] = await write(0.3);
  assert.match(result, /"quantity": 0\.3[,}]/);
  const [item] = await rows('SELECT quantity,total_price FROM order_items WHERE quantity=0.3');
  assert.deepEqual(item, { quantity: '0.300', total_price: '14.97' });
  const [ledger] = await rows("SELECT quantity,previous_stock,new_stock FROM inventory_movements WHERE quantity=-0.3");
  assert.equal(ledger.previous_stock, before);
  assert.equal(ledger.quantity, '-0.300');
  assert.equal(Number(ledger.new_stock), Number(before) - 0.3);
  for (const i of [2, 1]) {
    await assert.rejects(db.exec(down(i)), /ROLLBACK_REFUSED/);
    await db.exec('ROLLBACK');
  }
  assert.equal((await rows('SELECT quantity FROM order_items WHERE quantity=0.3')).length, 1);
  await rows('SELECT public._carousel_restock_base($1,$2)', [order, 'Teste']);
  const [restock] = await rows("SELECT quantity FROM inventory_movements WHERE type='ESTORNO'");
  assert.equal(restock.quantity, '2.300');
});
await check('authenticated POS v2 persists and returns a weighed quantity', async () => {
  const [{ result }] = await sell([line(weighed, 0.3)]);
  assert.match(result, /"quantity": 0\.3[,}]/);
  const sale = JSON.parse(result);
  assert.equal(sale.subtotal, 14.97);
  assert.equal(sale.total_amount, 14.97);
  assert.equal(sale.items[0].quantity, 0.3);
  await rows('SELECT public._carousel_restock_base($1,$2)', [sale.order_id, 'Teste']);
});
await check('integer POS stock error preserves the original message', async () => {
  await db.query('UPDATE products SET stock_quantity=5 WHERE id=$1', [product]);
  await assert.rejects(sell([line(product, 6)], false), {
    code: 'P0001',
    message: 'OUT_OF_STOCK: estoque insuficiente para o produto "Unidade". Disponível: 5, solicitado: 6',
  });
});
await check('intentional stock fix refuses a sale of 3 against 2.600', async () => {
  await db.query('UPDATE products SET stock_quantity=2.6 WHERE id=$1', [product]);
  await assert.rejects(sell([line(product, 3)]), /OUT_OF_STOCK/);
});
await check('checkout v3 and salon round persist 0.300 kg at R$ 14.97', async () => {
  for (const channel of [checkout, round]) {
    const [{ result }] = await channel([line(weighed, 0.3)]);
    const sale = JSON.parse(result);
    assert.equal(sale.subtotal, 14.97, result);
    const orderId = sale.order_id ?? sale.orderId;
    assert.deepEqual(await rows('SELECT quantity,total_price FROM order_items WHERE order_id=$1', [orderId]),
      [{ quantity: '0.300', total_price: '14.97' }]);
    if (channel === checkout) {
      assert.deepEqual(await rows('SELECT quantity,status FROM stock_reservations WHERE order_id=$1', [orderId]),
        [{ quantity: '0.300', status: 'ACTIVE' }]);
      await rows("UPDATE orders SET status='CONFIRMED' WHERE id=$1", [orderId]);
    }
    await rows('SELECT public._carousel_restock_base($1,$2)', [orderId, 'Teste']);
    await rows("UPDATE orders SET status='CANCELLED' WHERE id=$1", [orderId]);
    if (channel === checkout) {
      assert.deepEqual(await rows('SELECT quantity,status FROM stock_reservations WHERE order_id=$1', [orderId]),
        [{ quantity: '0.300', status: 'RELEASED' }]);
      await rows("UPDATE orders SET status='PENDING' WHERE id=$1", [orderId]);
      await rows("UPDATE orders SET status='CONFIRMED' WHERE id=$1", [orderId]);
      assert.deepEqual(await rows('SELECT quantity,status FROM stock_reservations WHERE order_id=$1', [orderId]),
        [{ quantity: '0.300', status: 'ACTIVE' }]);
      await rows("UPDATE orders SET status='CANCELLED' WHERE id=$1", [orderId]);
    }
  }
});
await check('100 sale and cancellation cycles conserve stock and ledger', async () => {
  await db.exec('BEGIN');
  try {
    const before = await rows('SELECT stock_quantity FROM products WHERE id=$1', [weighed]);
    const ledger = () => rows('SELECT sum(quantity) AS quantity FROM inventory_movements WHERE product_id=$1', [weighed]);
    const beforeLedger = await ledger();
    for (let i = 0; i < 100; i++) {
      await db.exec("DELETE FROM public.security_rate_limits WHERE scope='pos_sale'");
      const [{ result }] = await sell([line(weighed, 0.3)]);
      const { order_id } = JSON.parse(result);
      await rows('SELECT public._carousel_restock_base($1,$2)', [order_id, 'Teste']);
    }
    assert.deepEqual(await rows('SELECT stock_quantity FROM products WHERE id=$1', [weighed]), before);
    assert.deepEqual(await ledger(), beforeLedger);
  } finally { await db.exec('ROLLBACK'); }
});
for (const [code, type, amount, expectedDiscount] of [
  ['PERCENT', 'PERCENTAGE', 10, 1.50],
  ['FIXED', 'FIXED_AMOUNT', 50, 14.97],
]) {
  await check('weighed checkout coupon ' + code + ' agrees with previews and reverses', async () => {
    await db.exec('BEGIN');
    try {
      await db.exec('DELETE FROM public.security_rate_limits');
      await rows('INSERT INTO coupons(tenant_id,code,discount_type,discount_value) VALUES ($1,$2,$3,$4)',
        [IDS.T, code, type, amount]);
      const items = [line(weighed, 0.3)];
      const previews = await as('authenticated', IDS.OWNER, () => rows(
        "SELECT public.validate_coupon('adegaze',$2,$3::jsonb) online, public.validate_coupon_pos($1,$2,$3::jsonb) pos",
        [IDS.T, code, JSON.stringify(items)],
      ));
      const [direct] = await rows("SELECT private.antibot_validate_coupon('adegaze',$1,$2::jsonb) AS result",
        [code, JSON.stringify(items)]);
      for (const preview of [previews[0].online, previews[0].pos, direct.result]) {
        assert.equal(preview.discount, expectedDiscount);
        assert.equal(preview.eligible_base, 14.97);
      }
      const [{ result }] = await checkout(items, code);
      const sale = JSON.parse(result);
      assert.equal(sale.discount, expectedDiscount, result);
      assert.equal(sale.items[0].discount_amount, expectedDiscount);
      assert.deepEqual(await rows('SELECT times_used FROM coupons WHERE code=$1', [code]), [{ times_used: 1 }]);
      await rows("SELECT public._coupon_reverse_for_order($1,'ORDER_CANCELLED')", [sale.order_id]);
      assert.deepEqual(await rows('SELECT times_used FROM coupons WHERE code=$1', [code]), [{ times_used: 0 }]);
    } finally { await db.exec('ROLLBACK'); }
  });
}
await check('promotional customer limit counts integer quantities stored as numeric', async () => {
  await db.exec('BEGIN');
  try {
    await db.exec('DELETE FROM public.security_rate_limits');
    await rows('UPDATE products SET stock_quantity=5 WHERE id=$1', [product]);
    const buy = () => as('authenticated', IDS.OWNER, () => rows('SELECT ' + promotionalSql + ' AS result'));
    const [{ result: first }] = await buy();
    assert.equal(first.items[0].quantity, 2, JSON.stringify(first));
    const [{ result: second }] = await buy();
    assert.match(second.message, /PROMO_CUSTOMER_LIMIT/);
    await write(0.3, first.order_id);
    await rows('SELECT public._promo_counter_adjust($1,1)', [first.order_id]);
    assert.deepEqual(await rows('SELECT promo_times_used FROM offers'), [{ promo_times_used: 4 }]);
  } finally { await db.exec('ROLLBACK'); }
});
await check('a three-cent coupon across five weighed lines stays nonnegative and adds up', async () => {
  await db.exec('BEGIN');
  try {
    const orderItems = Array.from({ length: 5 }, () => ({
      name: 'Peso', quantity: 0.1, unit_price: 10, unit: 'kg', is_promotional: false,
    }));
    const [created] = await rows('INSERT INTO orders(tenant_id) VALUES ($1) RETURNING id', [IDS.T]);
    await rows("SELECT public._carousel_insert_base($1,$2,$3::jsonb,0.03,5,'Teste')",
      [created.id, IDS.T, JSON.stringify(orderItems)]);
    assert.deepEqual(await rows('SELECT sum(discount_amount) total, min(discount_amount) minimum FROM order_items WHERE order_id=$1',
      [created.id]), [{ total: '0.03', minimum: '0.00' }]);
  } finally { await db.exec('ROLLBACK'); }
});
const seed = 20261208;
let state = seed;
const random = max => (state = (Math.imul(state, 1664525) + 1013904223) >>> 0) % max;
console.log('Rounding seed', seed);
for (let i = 0; i < 500; i++) {
  await check('cross-channel rounding cart ' + (i + 1), async () => {
    const milli = random(2500) + 1;
    const units = random(20) + 1;
    const cart = [line(product, units), line(weighed, milli / 1000)];
    const weightedCents = Math.floor((4990 * milli + 500) / 1000);
    const expectedCents = units * 100 + weightedCents;
    await db.exec('BEGIN');
    try {
      await db.exec('UPDATE public.products SET stock_quantity=1000; DELETE FROM public.security_rate_limits');
      await rows("INSERT INTO coupons(tenant_id,code,discount_type,discount_value) VALUES ($1,'MATRIX','PERCENTAGE',17)", [IDS.T]);
      for (const channel of [checkout, sell, round]) {
        const [{ result }] = channel === sell ? await sell(cart, true, 'MATRIX') : await channel(cart, 'MATRIX');
        const sale = JSON.parse(result);
        assert.equal(Math.round(sale.subtotal * 100), expectedCents, result);
        const orderId = sale.order_id ?? sale.orderId;
        const [total] = await rows(`
          SELECT sum(i.total_price)*100 AS lines, sum(i.discount_amount)*100 AS allocated,
            (o.subtotal-o.discount+o.delivery_fee)*100 AS expected, o.total_amount*100 AS total
          FROM public.orders o JOIN public.order_items i ON i.order_id=o.id
          WHERE o.id=$1 GROUP BY o.id
        `, [orderId]);
        assert.equal(Number(total.lines), expectedCents);
        const expectedDiscount = channel === round ? 0 : Math.floor((expectedCents * 17 + 50) / 100);
        assert.equal(Number(total.allocated), expectedDiscount);
        assert.equal(Number(total.total), Number(total.expected));
      }
    } finally { await db.exec('ROLLBACK'); }
  });
}
await db.close();
console.log(`${passed} passed`);
