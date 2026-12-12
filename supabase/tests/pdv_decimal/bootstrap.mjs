import assert from 'node:assert/strict';
import { IDS, read } from '../pdv_registers/bootstrap.mjs';

const migrations = 'supabase/migrations/';
export async function prepareDecimalDb(db) {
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
return { product, weighed, order, tab, diningTable, offer, campaign, campaignItem };
}
