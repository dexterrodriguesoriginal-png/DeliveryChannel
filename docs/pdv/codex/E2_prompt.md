FIRST STEP: run `git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e2 origin/feat/pdv-v2` and confirm HEAD is at or after commit 5c450fd (it contains E3 squash-merged, plus E4/E5) before changing anything. If feat/pdv-v2 is not available, stop and say so. When opening the PR, the base branch must be feat/pdv-v2, never main.

Repo dexterrodriguesoriginal-png/DeliveryChannel. Base branch: feat/pdv-v2 (NOT main). Work on a new branch codex/pdv-e2 created from feat/pdv-v2 and open a PR targeting feat/pdv-v2. Never touch main. Never force push. Never touch production (qjmhlbipmwobnuctzpft); you have no staging access either: the owner applies your migrations to staging afterwards, so everything must be provable in PGlite. Read docs/pdv/plano_pdv.md (stage E2 row, section on quantity/peso) and the E3 files first (supabase/migrations/20261208000400..600, supabase/tests/pdv_products/run_e3_pglite.mjs and supabase/tests/pdv_registers/bootstrap.mjs, the faithful harness with real auth.uid()/auth.role(), SET ROLE and request.jwt.claims) because E2 builds on products.sold_by_weight / products.unit from E3.

STAGE E2: "Quantidade decimal" (decimal quantity). THIS IS THE RISKIEST STAGE OF THE WHOLE PDV PLAN: it changes the money/stock path of every sale channel (online checkout, POS, totem, salon tables, coupons, promotional checkout). A regression here silently mischarges customers or corrupts stock. Priority order: (1) integer sales behave bit-for-bit as today, (2) stock never drifts, (3) only then decimals.

GOAL
  order_items.quantity: integer -> numeric(14,3).
  public._price_items(uuid,jsonb,boolean): r_quantity integer -> numeric(14,3) and r_stock integer -> numeric(14,3).
  Every function/RPC that consumes those values or order_items.quantity must be made decimal-safe, listed below.
  Decimal quantities are accepted ONLY for products with products.sold_by_weight = true (E3). Every other product keeps today's rule: integer 1..999.
  Example target: 0.300 kg of a R$ 49,90/kg product -> line total 14,97, stock reduced by exactly 0.300, cancel restores exactly 0.300.
  Out of scope (do NOT do): any UI/client behavior change (the client still sends integers; src/lib/pricing/fulfillmentPricing.ts:215, src/lib/pricing/purchaseOrigin.ts:200, src/lib/customer/reorder.ts:34 and src/repositories/upsellRepository.ts:24 floor quantities on purpose and stay as they are), order_items.unit_cost (that is E6), order_item_options.qty, carousel_kit_components.quantity, carousel_kit_order_consumptions.quantity and campaign counters (they stay integer; campaign/carousel/kit/promotional lines stay integer-only), anything about printers/scales/payments.

STANDING RULES
  - Additive migrations only, small commits, one concern per commit, each migration with a separate rollback file in supabase/rollback/ (same layout as E3: supabase/migrations/<ts>_pdv_e2_*.sql and supabase/rollback/<ts>_pdv_e2_*_down.sql). Use timestamps 20261208000700, 20261208000800, 20261208000900 (E3 used 000400/500/600). Start each migration with SET LOCAL lock_timeout = '5s'.
  - NEVER redefine a live function blindly. For every function you replace, the migration must first verify the live definition still contains the exact expected text fragments (use pg_get_functiondef + position()/strpos or a md5 of the normalized text) and RAISE EXCEPTION 'PRECONDITION_FAILED: ...' if not; otherwise patch only by replace() of the exact fragments and RAISE if the replace changed nothing. This is mandatory for the functions that have no static source in migrations (marked LIVE-ONLY below): they were created at migration time by EXECUTE replace(pg_get_functiondef(...)) and any copy of their text would be a guess.
  - Rollbacks restore the previous definitions byte-for-byte (pg_get_functiondef equality is a required test) and REFUSE (RAISE 'ROLLBACK_REFUSED: ...') when data would be lost: any order_items.quantity that is not an integer value, or any product with sold_by_weight AND a non-integer-quantity order row.
  - SECURITY properties of every replaced function must be unchanged: same SECURITY DEFINER/INVOKER, same SET search_path (the live ones are search_path = ''), same owner, same EXECUTE grants (REVOKE/GRANT lists below). Test them by comparing proacl/prosecdef/proconfig before and after.
  - Do not touch order_items.unit_price/total_price/discount_amount types (numeric(10,2)). Do not touch main, other stages, or unrelated migrations.
  - Known flaky tests you may see in the full vitest run: ClientApp.upsell, TotemSalaoApp.reorder, WaiterApp.v2. Re-run once before blaming your change.

DELIVERY IN THREE INDEPENDENT STEPS (each deployable and rollbackable on its own, in this order; rollbacks run in reverse order)
  Step 1 - migration 20261208000700_pdv_e2_decimal_ready_functions.sql (+ rollback)
    Make every function below "decimal ready" WITHOUT changing behavior: variables/returns become numeric(14,3), validation stays integer-only 1..999, error codes and message TEXT stay identical, order_items.quantity is still integer. After this step all integer sales must be indistinguishable from before (golden master, see tests).
  Step 2 - migration 20261208000800_pdv_e2_order_items_quantity_numeric.sql (+ rollback)
    ALTER TABLE public.order_items ALTER COLUMN quantity TYPE numeric(14,3) USING quantity::numeric(14,3); keep order_items_quantity_check (quantity > 0) and the index menu_best_sellers_items_idx (order_id, product_id) INCLUDE (quantity) (ALTER TYPE rebuilds it; verify it exists afterwards with the same definition). The table has 122 rows on staging, but this is a full rewrite under ACCESS EXCLUSIVE: keep lock_timeout 5s and say so in the PR. REHEARSE FIRST: the real database has triggers on order_items (carousel_order_guard BEFORE INSERT, order_item_dine_in_station BEFORE INSERT, order_item_product_options_snapshot AFTER INSERT, trg_order_items_protect BEFORE UPDATE) and your PGlite base MUST include them with their REAL function bodies (extract them from the migrations like the E3 test extracts _stock_product_defaults), because in E3 the real trigger stock_product_defaults on products blocked ALTER COLUMN unit TYPE and only live staging caught it. Check pg_depend for anything depending on the column (today only the check constraint and menu_best_sellers_items_idx do; no views, no policies, no generated columns). Rollback: USING quantity::integer after the refusal guard above.
  Step 3 - migration 20261208000900_pdv_e2_enable_decimal_for_weighed_products.sql (+ rollback)
    Only now relax validation in _price_items for sold_by_weight products (rules below) and make the weighted-quantity paths accept them. Rolling this step back must return to integer-only validation and REFUSE if weighed-product order rows with fractional quantity exist.

REQUIRED BEHAVIOR (Step 3 validation inside _price_items)
  - The JSON quantity must be a JSON number (a string like "0.300" stays INVALID_QUANTITY). Parse it from its text with ::numeric (never via float): 0.1 and 0.2 on two lines of the same product must aggregate to exactly 0.300.
  - Product NOT sold_by_weight: exactly today's rule (integer, 1..999, aggregated per product <= 999); identical message text 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.' / 'INVALID_QUANTITY: quantidade máxima por produto é 999.'. NOTE the current shape check runs BEFORE the product is loaded; you must restructure so the product (sold_by_weight) is known first, WITHOUT changing the order in which errors surface for integer carts (EMPTY_CART, TOO_MANY_ITEMS, INVALID_ITEM, UNEXPECTED_FIELD, INVALID_QUANTITY, PRODUCT_NOT_FOUND ...). Add a test that asserts the first error for a set of malformed carts is the same before/after.
  - Product sold_by_weight (unit kg or g per E3): at most 3 decimals, 0.001 <= quantity <= 9999.999, aggregated per product <= 9999.999. New message for violations: 'INVALID_QUANTITY: a quantidade de produto vendido por peso deve ter no máximo 3 casas decimais e estar entre 0,001 e 9999,999.'
  - source = 'campaign' lines and kit/promotional items: integer only (fractional -> CAMPAIGN_ITEM_INVALID or INVALID_QUANTITY, your choice but test it). _carousel_terms and _resolve_promotional_terms keep their integer parameter.
  - Rounding: keep EXACTLY today's formula round(unit_price * quantity, 2) per line (numeric half-away-from-zero), subtotal = sum of the already rounded lines. Do not "improve" it. The places that compute it are listed below (grep for r_unit_price * r_quantity). Note _carousel_totem_base computes v_total:=v_total+r_quantity*r_unit_price WITHOUT round() and inserts total_price = quantity*unit_price without round: with decimals that must be round(...,2) like the other paths; for integer quantities the result must stay identical.
  - Stock: r_stock := v_prod.stock_quantity is assigned to an INTEGER today, which silently ROUNDS (stock 2.600 becomes 3, so a sale of 3 is accepted against 2.6 in stock). That is an existing bug the new numeric(14,3) fixes: compare exact numerics and keep it as a SEPARATE test labelled as an intentional fix. Error message text for integer products must be identical: e.g. STOCK message that prints r_stock/r_quantity must print "5" and not "5.000" -> format with trim_scale(...) (PostgreSQL 15+/17 on Supabase; check the exact minor available in PGlite and, if trim_scale is not there, use a helper) and test the exact text.
  - JSON emitted to clients: functions that put quantity into jsonb (see list) must keep emitting 2 (not 2.000) for integer quantities: use trim_scale(...) where needed, and test with exact JSON text comparison (jsonb::text) for integer data before/after.
  - Stock movements and reservations: stock_quantity, inventory_movements.quantity, stock_reservations.quantity, stock_incoming/stock_blocks are ALREADY numeric(14,3): selling 0.300 reduces stock by exactly 0.300; a cancellation restores exactly 0.300 (see _carousel_restock_base: `sum(oi.quantity)::int` WOULD ROUND 0.300 TO 0 AND LOSE THE RESTOCK; this one is the classic trap, fix it).

EXACT LIST OF FUNCTIONS / RPCs (verified on live staging xpplivujnumamospioto on 2026-12-08, pg_get_functiondef md5 first 8 chars in brackets; static source = latest migration that defines it)

A. THE FUNCTION ITSELF
  public._price_items(p_tenant uuid, p_items jsonb, p_lock boolean) [1971e689] SECURITY DEFINER, search_path ''. RETURNS TABLE(r_product_id uuid, r_quantity integer, r_notes text, r_name text, r_unit text, r_stock integer, r_unit_price numeric, r_original_price numeric, r_is_promotional boolean, r_price_source text). EXECUTE: postgres only (REVOKE ALL FROM PUBLIC, anon, authenticated). Static source versions: 20261006000200_n2_coupons_checkout_v2_pos_and_reversal.sql, 20261019002500_product_option_groups.sql, 20261019002600_dine_in.sql, 20261115000100_carousel_promotional_products.sql (latest). Changing the RETURNS TABLE column types requires DROP FUNCTION + CREATE (CREATE OR REPLACE cannot change the row type), which also means every function depending on its row type must be re-checked; do it inside one transaction together with Step 1 and re-apply the REVOKE.

B. THE DIRECT CALLERS OF _price_items (6 functions; every one must be reviewed, there are no others on live staging in any schema)
  1. public._checkout_core(...) [live md5 in the definition below] - used by online checkout. LIVE callers chain: public.process_checkout_atomic (v1: text,varchar,varchar,varchar,text,jsonb,varchar,varchar,text,varchar,jsonb,boolean), process_checkout_atomic_v2 and _v3 (text,text,text,text,jsonb,text,text,text,jsonb,text,uuid,uuid,boolean) -> private.antibot_process_checkout_atomic / _v2 / _v3 -> public._checkout_core. All EXECUTE: authenticated, postgres. Static source: 20261006000200..., 20261006000500..., 20261017001700_delivery_fee_split.sql (latest). Lines to change: stock check `v_line.r_stock < v_line.r_quantity` and its message, `v_subtotal := v_subtotal + round(v_line.r_unit_price * v_line.r_quantity, 2)`, the v_base accumulation, and the 'quantity' key put in v_lines.
  2. public.process_pos_sale_atomic(...) [def below] - POS sale. Wrapper: public.process_pos_sale_atomic_v2 (20261019002500_product_option_groups.sql) -> process_pos_sale_atomic. Static source: 20261017001400_pos_sale_notes.sql (latest).
  3. public.submit_round(...) [def below] - table round (salon / dine-in). Callers: public.staff_submit_table_round and public._salon_order_create_delivery_code (20261104000600_entrega1_3_c.sql). Static source 20261027004700_mesas_access.sql (latest); it builds the line json straight from r_quantity and does round(sum(r_unit_price * r_quantity), 2).
  4. public.validate_coupon_pos(...) [def below] - 20261006000200_n2_coupons_checkout_v2_pos_and_reversal.sql. Uses sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional).
  5. private.antibot_validate_coupon(text,text,jsonb) [def below] - LIVE-ONLY SNAPSHOT: created by migration 20261112000200_antibot.sql, which copied the definition of public.validate_coupon with EXECUTE replace(def,'FUNCTION public.','FUNCTION private.antibot_') and stored the original text in private.antibot_originals(signature, definition, private_signature). public.validate_coupon(text,text,jsonb) (anon not granted; authenticated, postgres) is now only a wrapper around it. A change to the static public.validate_coupon source would NOT take effect: you must patch the live private copy (guarded replace) AND keep private.antibot_originals consistent so the antibot rollback does not resurrect the old text (read 20261112000200_antibot.sql and supabase/tests/antibot/run_pglite.mjs to see how it is stored and tested). This function has its own EXECUTE grants (postgres only); do not widen them.
  6. public._carousel_totem_base(text,jsonb,uuid) [def below] - LIVE-ONLY: the renamed original of public.create_totem_order(text,jsonb,uuid) (anon, authenticated, postgres), made by 20261115000100_carousel_promotional_products.sql with EXECUTE replace(d,'public.create_totem_order(','public._carousel_totem_base('); create_totem_order is now a wrapper. Contains: v_qty integer, `IF v_line.r_quantity>99`, a stock guard using jsonb_to_recordset(... quantity integer) and `sum(l.quantity)>p.stock_quantity`, `v_total:=v_total+v_line.r_quantity*v_line.r_unit_price`, and its own direct INSERT INTO public.order_items(... quantity ...) with (v_item->>'quantity')::integer. All of those break or truncate with 0.300. Patch with guarded replace of exact fragments. Remember the 99 cap for totem lines: keep it for integer products; decide and document the cap for weighed items (suggest: weighed products are not sold by the totem in E2, reject them with a clear error, and test it).

C. SECOND-LEVEL: they receive the line JSON/rows produced by the callers above or read order_items.quantity (all must be checked; patch only the ones that truncate/round/cast to integer)
  - public._insert_order_lines(uuid,uuid,jsonb,numeric,numeric,text) [def below]: wrapper created by 20261115000100 (static versions: 20261006000200..., 20261006000500..., 20261115000100...): applies carousel plan: (x->>'quantity')::int, units_sold+..., kit consumption sum(c.quantity*(x.value->>'quantity')::int)::int, then calls public._carousel_insert_base. Campaign/kit lines stay integer: keep ::int ONLY there and make sure a fractional quantity can never reach them.
  - public._carousel_insert_base(uuid,uuid,jsonb,numeric,numeric,text) [def below] - LIVE-ONLY (renamed original of _insert_order_lines): `v_qty INT`, `(v_line ->> 'quantity')::int` (this raises on '0.300'), v_total := round(unit_price * v_qty, 2), the INSERT INTO order_items, the stock check `v_prev < v_qty`, `UPDATE products SET stock_quantity = v_prev - v_qty`, the inventory_movements row with -v_qty, and the returned JSON. THIS is where the atomic stock decrement for checkout/POS/round happens: v_qty must become numeric(14,3) and stock/ledger values must be exact.
  - public._carousel_restock_base(uuid,text) RETURNS integer - LIVE-ONLY (renamed original of _restock_order_items): `sum(oi.quantity)::int AS qty` then stock_quantity + qty and an inventory_movements 'ESTORNO' row. MUST become numeric: today it would turn a 0.300 kg cancel into 0 (silent stock loss). Its RETURNS integer value (rows/lines restored?) must be checked by reading the body; keep the return contract.
  - public._carousel_terms(uuid,uuid,uuid,integer,timestamptz,boolean) [def below]: integer p_quantity, compares p.stock_quantity < p_quantity and k.quantity*p_quantity. Campaign only: stays integer.
  - public._resolve_promotional_terms(uuid,uuid,uuid,uuid,integer,boolean) [def below]: RETURNS TABLE with r_stock integer and r_max_qty; p_qty must stay 1..999 integer. Its r_stock integer must become numeric(14,3) too (same rounding bug) - callers: private.antibot_process_promotional_checkout_atomic only.
  - private.antibot_process_promotional_checkout_atomic(text,uuid,uuid,uuid,integer,text,text,text,jsonb,text,text,text,text,uuid,boolean) - LIVE-ONLY SNAPSHOT of public.process_promotional_checkout_atomic (static source 20261017001700_delivery_fee_split.sql; public one is now a wrapper, EXECUTE authenticated, postgres). It has p_quantity integer, `v_terms.r_stock < p_quantity`, round(r_unit_price * p_quantity, 2), sum(oi.quantity) for per-customer limits and its own order_items insert. Promotional checkout stays integer; the point is that it must still work when r_stock and oi.quantity are numeric and that its error message text for integers is unchanged. Full definition in the appendix below.
  - public._checkout_order_summary(uuid,boolean) [def below]: 'quantity', oi.quantity inside jsonb_agg -> must keep emitting 2 not 2.000 (trim_scale) for integers.
  - public._stock_order_reservation_lifecycle() trigger function (20261020003100_stock_phase1.sql, already numeric: v_item.quantity numeric(14,3) arithmetic) and public._stock_reserve_legacy_sale() (same file): verify only, they should be fine; prove with tests that 0.300 reserves/releases exactly.
  - public._promo_counter_adjust(uuid,integer) (20261006000500...): `sum(quantity)::int` for card/offer counters. Promotional lines stay integer; verify that mixed orders (a weighed line + a promo line) don't make the sum round the wrong way (sum only the rows that have card_id/offer_id, which are integer-only).
  - public._product_option_snapshot_after_order_item() (20261019002600_dine_in.sql): AFTER INSERT trigger on order_items; uses qty integer from the option selections (order_item_options.qty stays integer) - verify it never multiplies by NEW.quantity into an integer column.
  - triggers/functions on order_items that must keep working with numeric: _carousel_order_guard (BEFORE INSERT, 20261115000100), _dine_in_station_before_order_item (BEFORE INSERT, 20261019002600), _order_items_protect (BEFORE UPDATE, 20261006000100_n1...).
  - Read-only consumers of order_items.quantity to check for casts/JSON formatting (change only if they cast to integer or the JSON text would change for integer data): _upsell_rank / recommend_upsell(text,uuid,jsonb,text) (anon,authenticated), get_customer_order_by_id, get_menu_best_sellers (uses the INCLUDE index), get_my_tab, get_promo_offer_performance, get_session_reorder_items, get_tenant_reports_summary, get_upsell_stats, kitchen_list_orders, export_my_customer_data, reserve_tab_receipt, expire_unpaid_online_orders, update_order_status, record_upsell_conversion, remove_demo_catalog_for_current_tenant, product_options_can_read_order_item. Find them by querying your PGlite catalog (prosrc ~ 'order_items') after loading all migrations, and list in the PR description what you checked and what you changed.
  - ENTRY RPCs the client can reach (the surface your tests must drive; EXECUTE: authenticated unless noted): process_checkout_atomic (v1/v2/v3), process_promotional_checkout_atomic, create_totem_order (anon+authenticated), process_pos_sale_atomic, process_pos_sale_atomic_v2, submit_round, staff_submit_table_round, _salon_order_create_delivery_code, validate_coupon, validate_coupon_pos.

D. CURRENT TABLE FACTS (live staging)
  order_items.quantity integer NOT NULL, order_items_quantity_check CHECK (quantity > 0); unit_price/total_price/discount_amount numeric(10,2) with CHECKs >= 0; index menu_best_sellers_items_idx ON order_items USING btree (order_id, product_id) INCLUDE (quantity); 122 rows. There is NO unit_cost on order_items yet (E6). Other quantity columns: order_item_options.qty integer; carousel_kit_components.quantity integer; carousel_kit_order_consumptions.quantity integer; stock_reservations/stock_incoming/stock_blocks/inventory_movements.quantity numeric(14,3); products.stock_quantity numeric(14,3).

REQUIRED TESTS (PGlite; new file supabase/tests/pdv_decimal/run_e2_pglite.mjs on top of supabase/tests/pdv_registers/bootstrap.mjs; build the DB from the REAL migration texts / extracted functions, never from hand-copied approximations; include the real order_items triggers, the stock triggers, the antibot snapshot generation (run the same EXECUTE replace steps as 20261112000200 and 20261115000100 in the test DB so that LIVE-ONLY functions exist exactly as they do live). Wire a package.json/CI script if the other pgtests have one. Report the case count.)
  1. INTEGER SALES IDENTICAL (golden master). Build one scenario script (at least 30 scenarios) and run it on TWO databases: BEFORE (current definitions, step 0) and AFTER (steps 1+2+3 applied). Compare everything: returned jsonb text, orders.subtotal/discount/total/delivery fee, every order_items row (quantity compared as numeric, unit_price, total_price, discount_amount, notes, unit), stock_quantity after, inventory_movements rows, coupon usage counters, exception code AND message text. Scenarios must cover: qty 1, 2, 5, 999; several lines of the same product merged; lines with notes; product options/addons; promotional price products; campaign/carousel lines and kits; percent and fixed coupons; delivery fee; minimum order; stock exactly sufficient and one unit short; PIX/online payment; POS sale (v1 and v2 wrapper); table round (submit_round and staff_submit_table_round) ; totem order (create_totem_order); promotional checkout; cancellation restock; coupon validation (validate_coupon and validate_coupon_pos). Malformed carts: 0, -1, 1.5 (integer product), "2" (string), 1000, null, missing, too many lines, empty cart: same first error before/after.
  2. 0.300 KG. A sold_by_weight kg product at R$ 49,90: quantity 0.300 via process_pos_sale_atomic_v2, process_checkout_atomic_v3, submit_round: line total 14.97, subtotal 14.97, order_items.quantity = 0.300, JSON quantity numerically 0.3, stock decreases by exactly 0.300, inventory_movements -0.300, reservation 0.300; cancel -> stock restored by exactly 0.300 (this is the _carousel_restock_base trap), no rounding drift after 100 alternating sale/cancel cycles. Same cart mixing an integer product and a weighed product. Weighed product in create_totem_order and in promotional/campaign context: rejected cleanly as specified.
  3. ROUNDING. Matrix: 49.90x0.300=14.97; 7.99x1.250=9.9875->9.99; 19.99x0.333=6.65667->6.66; 0.005 boundaries (e.g. 10.01x0.500=5.005->5.01 with half-away-from-zero); 0.001 minimum; 9999.999 maximum; 3 lines each rounded separately then summed (subtotal equals the sum of the rounded line totals, never round(sum)); a seeded property test of at least 500 random carts (integers and weighed, seed printed) asserting: subtotal = sum(order_items.total_price) + discounts consistency, order total = subtotal - discount + fee, discount allocation across lines sums exactly to the discount, and the same cart priced through _checkout_core, process_pos_sale_atomic and submit_round gives the same line totals. Also: 0.0005 rejected, 0 rejected, negative rejected, 10000 rejected, "0.300" string rejected, 1.5 on an integer product rejected with the OLD message, 0.1+0.2 on two lines -> 0.300 exactly.
  4. STOCK. Stock 2.500: sale of 2.500 ok (stock 0.000), 2.501 refused; integer product stock 5: sale 5 ok, 6 refused with the byte-identical old message ("5" not "5.000"); stock 2.600 vs sale of 3 -> now REFUSED (documented intentional fix, own test name); concurrent sales: two parallel transactions on the same weighed product never oversell (FOR UPDATE path unchanged; test with two PGlite connections or a deterministic lock-order test); stock_reservations lifecycle for decimal quantities (reserve, release, re-reserve on status flip); legacy sale trigger path; inventory ledger sum equals stock delta over a random sequence of sales and cancels (seeded); kit/campaign consumption unchanged.
  5. COUPON / PROMO. Percent and fixed coupons on a weighed line (coupon base excludes is_promotional lines exactly as today); fixed coupon bigger than the base is capped as today; validate_coupon, private.antibot_validate_coupon and validate_coupon_pos return the same discount as the checkout for the same cart; promotional-price product sold by weight uses the promotional unit price x 0.300; campaign/carousel item with a fractional quantity is rejected; promotional checkout (integer) with per-customer limit still counts sum(oi.quantity) correctly when numeric; _promo_counter_adjust on a mixed order; coupon usage counters and reversal (cancel) unchanged for integer sales and correct for weighed ones.
  6. MIGRATION SAFETY. For each of the 3 steps: apply, rollback, re-apply on a DB seeded with integer orders; schema/function fingerprints (pg_get_functiondef text, proacl, prosecdef, proconfig, column types, constraints, indexes) after rollback equal the fingerprint before apply; row data hash of order_items/orders/products/inventory_movements unchanged by Step 1 and by Step 2 (quantity compared as numeric); rollback of Step 2/3 REFUSES (and changes nothing) when a fractional quantity exists, and succeeds after those rows are removed; guards: each guarded live-function patch aborts with PRECONDITION_FAILED and leaves the database unchanged when the expected text is tampered with (one tamper test per patched function); privileges: REVOKE lists identical (_price_items not executable by anon/authenticated; entry RPC grants unchanged); a test asserting nothing outside the listed functions changed (diff the full set of pg_get_functiondef md5s before/after and compare to an allow-list).
  7. FULL RUNS. npx tsc --noEmit, the full vitest suite, and ALL PGlite suites under supabase/tests (pdv_registers, pdv_staff, pdv_products, antibot, carousel_products, reorder_best_sellers, reorder_totem, mesas_access, garcom_v2/v3, n1n6, kitchen, entrega*, ...) must stay green; list the exact commands and numbers in the PR. If an existing PGlite suite breaks because of the type change, fix the test setup, never weaken an assertion.

DELIVERABLES
  - Branch codex/pdv-e2 from feat/pdv-v2, small commits (tests+harness first against the unchanged DB, then Step 1, Step 2, Step 3, then docs), PR into feat/pdv-v2 (never main), with in the description: the checklist of every function above marked changed/verified-unchanged with a one-line reason, the golden-master result, the exact lock/rewrite warning for Step 2, the rollback instructions in reverse order, and what is NOT covered.
  - Update the E2 row in docs/pdv/plano_pdv.md. Do not change any client code.
  - Report: PR link, commit list, test numbers (tsc, vitest, every PGlite suite with case counts), known risks.

APPENDIX: CURRENT DEFINITIONS FROM LIVE STAGING (xpplivujnumamospioto, read on 2026-12-08 with pg_get_functiondef; the md5 in each appendix header is the first 8 chars of the md5 of the stored text file, one trailing newline; the [xxxxxxxx] values in sections A-C are pg_get_functiondef md5 on live). They are the source of truth for the guarded patches: the migration precondition must match these fragments. The appendix holds the functions that matter most; a dump of all 37 related functions (including entry wrappers, recommend_upsell, antibot wrappers, the stock triggers, salon/totem wrappers) exists as E2_live_definitions_staging.sql next to this prompt and may be attached to the task.

===== [A] public._price_items(uuid,jsonb,boolean)   md5(first 8)=1971e689  =====
CREATE OR REPLACE FUNCTION public._price_items(p_tenant uuid, p_items jsonb, p_lock boolean)
 RETURNS TABLE(r_product_id uuid, r_quantity integer, r_notes text, r_name text, r_unit text, r_stock integer, r_unit_price numeric, r_original_price numeric, r_is_promotional boolean, r_price_source text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_elem jsonb;
  v_key text;
  v_agg record;
  v_prod record;
  v_price record;
  v_addon_cents integer;
  v_campaign record;
  v_plan jsonb := '[]'::jsonb;
BEGIN
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART: a sacola de compras não pode estar vazia.';
  END IF;
  IF jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'TOO_MANY_ITEMS: máximo de 100 linhas por pedido.';
  END IF;
  PERFORM set_config('app.carousel_plan', '[]', true);
  PERFORM set_config('app.product_option_items', p_items::text, true);
  PERFORM set_config('app.product_option_used', '[]', true);
  FOR v_elem IN SELECT value FROM jsonb_array_elements(p_items) LOOP
    IF jsonb_typeof(v_elem) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'INVALID_ITEM: item do pedido inválido.';
    END IF;
    FOR v_key IN SELECT jsonb_object_keys(v_elem) LOOP
      IF v_key NOT IN ('productId', 'quantity', 'notes', 'options', 'source', 'campaignItemId') THEN
        RAISE EXCEPTION 'UNEXPECTED_FIELD: campo "%" não é aceito nos itens.', v_key;
      END IF;
    END LOOP;
    IF jsonb_typeof(v_elem -> 'productId') IS DISTINCT FROM 'string'
       OR (v_elem ->> 'productId') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION 'INVALID_ITEM: ID do produto inválido no pedido.';
    END IF;
    IF jsonb_typeof(v_elem -> 'quantity') IS DISTINCT FROM 'number'
       OR (v_elem ->> 'quantity') !~ '^[0-9]+$'
       OR (v_elem ->> 'quantity')::numeric NOT BETWEEN 1 AND 999 THEN
      RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.';
    END IF;
    IF v_elem ? 'notes' AND jsonb_typeof(v_elem -> 'notes') NOT IN ('string', 'null') THEN
      RAISE EXCEPTION 'INVALID_ITEM: observação do item inválida.';
    END IF;
    IF length(COALESCE(v_elem ->> 'notes', '')) > 300 THEN
      RAISE EXCEPTION 'INVALID_ITEM: observação do item com mais de 300 caracteres.';
    END IF;
    IF v_elem ? 'options' AND jsonb_typeof(v_elem -> 'options') IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION 'ADICIONAIS_INVALIDOS: As opções selecionadas são inválidas.';
    END IF;
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) e
    GROUP BY e.value ->> 'productId'
    HAVING sum((e.value ->> 'quantity')::integer) > 999
  ) THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: quantidade máxima por produto é 999.';
  END IF;

  FOR v_agg IN
    SELECT (line.value ->> 'productId')::uuid AS pid,
           sum((line.value ->> 'quantity')::integer)::integer AS qty,
           string_agg(NULLIF(btrim(line.value ->> 'notes'), ''), ' | ') AS notes,
           line.value ->> 'source' AS source, line.value ->> 'campaignItemId' AS campaign_id,
           line.normalized_options AS selections
    FROM (
      SELECT e.value, public._normalize_product_option_selections(e.value -> 'options') AS normalized_options
      FROM jsonb_array_elements(p_items) e
    ) line
    GROUP BY (line.value ->> 'productId')::uuid, line.normalized_options, line.value ->> 'source', line.value ->> 'campaignItemId'
    ORDER BY (line.value ->> 'productId')::uuid, line.normalized_options::text
  LOOP
    IF p_lock THEN
      SELECT p.* INTO v_prod FROM public.products p
      WHERE p.id = v_agg.pid AND p.tenant_id = p_tenant FOR UPDATE;
    ELSE
      SELECT p.* INTO v_prod FROM public.products p
      WHERE p.id = v_agg.pid AND p.tenant_id = p_tenant;
    END IF;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'PRODUCT_NOT_FOUND: produto não encontrado no catálogo deste estabelecimento.';
    END IF;
    IF NOT v_prod.is_active THEN
      RAISE EXCEPTION 'PRODUCT_UNAVAILABLE: o produto "%" está temporariamente indisponível.', v_prod.name;
    END IF;
    SELECT * INTO v_price FROM public._effective_product_price(p_tenant, v_agg.pid, now());
    IF v_agg.source = 'campaign' THEN
      SELECT * INTO v_campaign FROM public._carousel_terms(p_tenant, v_agg.campaign_id::uuid, v_agg.pid, v_agg.qty, now(), p_lock);
      v_price.unit_price := v_campaign.unit_price;
      v_price.original_price := v_prod.price;
      -- Coupon eligibility follows the validated origin, even without a reference price.
      v_price.is_promotional := true;
      v_price.price_source := 'CAROUSEL';
      v_plan := v_plan || jsonb_build_object('item', v_agg.campaign_id, 'product', v_agg.pid, 'quantity', v_agg.qty);
    ELSIF v_agg.campaign_id IS NOT NULL OR COALESCE(v_agg.source, 'catalog') <> 'catalog' OR v_prod.carousel_only THEN
      RAISE EXCEPTION 'CAMPAIGN_ITEM_INVALID: origem promocional obrigatória ou inválida.';
    END IF;
    v_addon_cents := public._product_option_selection_price(p_tenant, v_agg.pid, v_agg.selections);
    r_product_id := v_agg.pid;
    r_quantity := v_agg.qty;
    r_notes := v_agg.notes;
    r_name := v_prod.name;
    r_unit := v_prod.unit;
    r_stock := v_prod.stock_quantity;
    r_unit_price := v_price.unit_price + (v_addon_cents::numeric / 100);
    r_original_price := v_price.original_price + (v_addon_cents::numeric / 100);
    r_is_promotional := v_price.is_promotional;
    r_price_source := v_price.price_source;
    RETURN NEXT;
  END LOOP;
  PERFORM set_config('app.carousel_plan', v_plan::text, true);
END;
$function$

===== [B1] public._checkout_core(...)   md5(first 8)=7fed345b  =====
CREATE OR REPLACE FUNCTION public._checkout_core(p_tenant_slug text, p_customer_name text, p_customer_phone text, p_delivery_address text, p_address_details jsonb, p_payment_method text, p_fulfillment_type text, p_notes text, p_origin text, p_items jsonb, p_coupon_code text, p_idempotency_key uuid, p_card_id uuid, p_customer_email_fallback text DEFAULT NULL::text, p_online_payment boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_email TEXT;
    v_phone TEXT;
    v_address TEXT;
    v_tenant RECORD;
    v_existing UUID;
    v_lines JSONB := '[]'::jsonb;
    v_line RECORD;
    v_subtotal NUMERIC := 0;
    v_base NUMERIC := 0;
    v_delivery_fee NUMERIC := 0;
    v_discount NUMERIC := 0;
    v_total NUMERIC;
    v_coupon RECORD;
    v_coupon_id UUID;
    v_coupon_code TEXT;
    v_customer_id UUID;
    v_order_id UUID;
    v_items_out JSONB;
    v_card RECORD;
    v_attr_campaign UUID;
    v_attr_card UUID;
BEGIN
    -- 1. Identidade: somente auth.uid() (não existe checkout anônimo)
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: é necessário estar conectado para finalizar o pedido.' USING ERRCODE = '42501';
    END IF;
    -- 2. Rate limit por usuário
    IF NOT public._rate_limit_hit('checkout', public._sha256_hex(v_user_id::text), NULL, 10, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas tentativas de pedido; aguarde um minuto.';
    END IF;
    -- Dados do cliente (mesmas regras da 009)
    IF p_customer_name IS NULL OR btrim(p_customer_name) = '' OR length(btrim(p_customer_name)) > 120 THEN
        RAISE EXCEPTION 'INVALID_CUSTOMER: o nome do cliente é obrigatório (até 120 caracteres).';
    END IF;
    v_phone := regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g');
    IF length(v_phone) < 10 OR length(v_phone) > 15 THEN
        RAISE EXCEPTION 'INVALID_PHONE: número de WhatsApp inválido. Informe um número com DDD.';
    END IF;
    IF p_fulfillment_type IS NULL OR p_fulfillment_type NOT IN ('DELIVERY','PICKUP') THEN
        RAISE EXCEPTION 'INVALID_FULFILLMENT: tipo de entrega "%" inválido. Valores aceitos: DELIVERY, PICKUP.', p_fulfillment_type;
    END IF;
    IF p_payment_method IS NULL OR p_payment_method NOT IN ('PIX','CREDIT_CARD','DEBIT_CARD','CASH') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_METHOD: forma de pagamento "%" inválida.', p_payment_method;
    END IF;
    v_address := btrim(COALESCE(p_delivery_address, ''));
    IF length(v_address) > 500 OR length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_INPUT: endereço ou observação com mais de 500 caracteres.';
    END IF;
    IF p_fulfillment_type = 'DELIVERY' AND v_address = '' THEN
        RAISE EXCEPTION 'ADDRESS_REQUIRED: endereço de entrega é obrigatório para DELIVERY.';
    ELSIF v_address = '' THEN
        v_address := 'Retirada no Balcão';
    END IF;
    SELECT email INTO v_email FROM auth.users WHERE id = v_user_id;
    v_email := COALESCE(NULLIF(btrim(v_email), ''), NULLIF(btrim(p_customer_email_fallback), ''));

    -- 3. Tenant ACTIVE pelo slug e loja aberta
    SELECT t.id, s.is_open, COALESCE(s.min_order_value, 0) AS min_order_value, COALESCE(s.delivery_fee, 0) AS delivery_fee,
           s.free_delivery_threshold, s.default_prep_time_minutes
    INTO v_tenant
    FROM public.tenants t LEFT JOIN public.tenant_settings s ON s.tenant_id = t.id
    WHERE t.slug = p_tenant_slug AND t.status = 'ACTIVE';
    IF v_tenant.id IS NULL THEN
        RAISE EXCEPTION 'STORE_UNAVAILABLE: estabelecimento não encontrado ou indisponível para pedidos.';
    END IF;
    IF v_tenant.is_open IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'STORE_CLOSED: a loja está fechada no momento.';
    END IF;

    -- 4. Idempotência
    IF p_idempotency_key IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(v_tenant.id::text || ':' || p_idempotency_key::text, 0));
        SELECT o.id INTO v_existing FROM public.orders o WHERE o.tenant_id = v_tenant.id AND o.idempotency_key = p_idempotency_key;
        IF v_existing IS NOT NULL THEN
            IF NOT EXISTS (SELECT 1 FROM public.orders o JOIN public.customers c ON c.id = o.customer_id
                           WHERE o.id = v_existing AND c.user_id = v_user_id) THEN
                RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave de idempotência já utilizada.';
            END IF;
            RETURN public._checkout_order_summary(v_existing, true);
        END IF;
    END IF;

    -- 5–8. Itens, lock em ordem de id, preço autoritativo e estoque
    FOR v_line IN SELECT * FROM public._price_items(v_tenant.id, p_items, true) LOOP
        IF v_line.r_stock < v_line.r_quantity THEN
            RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
                v_line.r_name, v_line.r_stock, v_line.r_quantity;
        END IF;
        v_subtotal := v_subtotal + round(v_line.r_unit_price * v_line.r_quantity, 2);
        IF NOT v_line.r_is_promotional THEN
            v_base := v_base + round(v_line.r_unit_price * v_line.r_quantity, 2);
        END IF;
        v_lines := v_lines || jsonb_build_object('product_id', v_line.r_product_id, 'quantity', v_line.r_quantity,
            'notes', v_line.r_notes, 'name', v_line.r_name, 'unit', v_line.r_unit, 'unit_price', v_line.r_unit_price,
            'original_price', v_line.r_original_price, 'is_promotional', v_line.r_is_promotional, 'item_kind', 'PRODUCT');
    END LOOP;

    IF v_tenant.min_order_value > 0 AND v_subtotal < v_tenant.min_order_value THEN
        RAISE EXCEPTION 'MIN_ORDER_NOT_MET: valor mínimo do pedido é R$ % (subtotal R$ %).', v_tenant.min_order_value, v_subtotal;
    END IF;

    -- 9. Taxa de entrega (regra da 009)
    IF p_fulfillment_type = 'DELIVERY' THEN
        -- 1700: taxa fixa da plataforma; cliente paga a parte dele (3,50). Frete grátis da loja = cliente 0.
        v_delivery_fee := public._delivery_fee_customer_part(v_tenant.delivery_fee);
        IF v_tenant.free_delivery_threshold IS NOT NULL AND v_subtotal >= v_tenant.free_delivery_threshold THEN
            v_delivery_fee := 0;
        END IF;
    END IF;

    -- 10. Cliente pelo vínculo customers.user_id (modelo 009, anti-takeover)
    SELECT id INTO v_customer_id FROM public.customers WHERE tenant_id = v_tenant.id AND user_id = v_user_id;

    -- 12a. Cupom: trava e calcula (base = itens não promocionais)
    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(v_tenant.id, p_coupon_code, v_customer_id, v_base, false);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;

    -- N5: atribuição a card (não financeira). Card de outro tenant, invisível ou inexistente é ignorado.
    IF p_card_id IS NOT NULL THEN
        SELECT c.id, c.campaign_id INTO v_card FROM public.campaign_cards c
        WHERE c.id = p_card_id AND c.tenant_id = v_tenant.id;
        IF v_card.id IS NOT NULL AND public._campaign_card_visible_at(v_card.id, now()) THEN
            v_attr_campaign := v_card.campaign_id;
            v_attr_card := v_card.id;
        END IF;
    END IF;

    v_total := v_subtotal - v_discount + v_delivery_fee;

    PERFORM set_config('app.internal_customer_update', 'true', true);
    IF v_customer_id IS NULL THEN
        INSERT INTO public.customers (tenant_id, user_id, name, phone, email, origin, total_orders, ltv_amount,
                                      first_order_date, last_order_date)
        VALUES (v_tenant.id, v_user_id, btrim(p_customer_name), v_phone, v_email,
                -- customers.origin tem CHECK próprio (001): origens fora da lista viram 'direct'
                CASE WHEN p_origin IN ('qr_code','whatsapp','instagram','direct','marketplace','google','indicacao','direto','outros')
                     THEN p_origin ELSE 'direct' END, 1, v_total,
                CURRENT_DATE, CURRENT_DATE)
        RETURNING id INTO v_customer_id;
    ELSE
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total, last_order_date = CURRENT_DATE,
            name = COALESCE(NULLIF(btrim(p_customer_name), ''), name), phone = v_phone, email = COALESCE(v_email, email),
            updated_at = now()
        WHERE id = v_customer_id AND user_id = v_user_id;
    END IF;
    PERFORM set_config('app.internal_customer_update', 'false', true);

    -- 11. Pedido
    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code
                               , campaign_id, card_id, attribution_source, awaiting_online_payment)
    VALUES (v_tenant.id, v_customer_id, btrim(p_customer_name), v_phone, v_email, v_address, p_address_details,
            v_subtotal, v_delivery_fee, v_discount, v_total, p_payment_method,
            CASE WHEN p_payment_method = 'PIX' THEN 'PENDING' ELSE 'PAYMENT_ON_DELIVERY' END,
            p_fulfillment_type, 'PENDING', NULLIF(btrim(COALESCE(p_notes, '')), ''), COALESCE(p_origin, 'direct'),
            v_tenant.default_prep_time_minutes, p_idempotency_key, v_coupon_id, v_coupon_code
            , v_attr_campaign, v_attr_card,
            CASE WHEN v_attr_card IS NOT NULL THEN 'CARD' WHEN v_coupon_id IS NOT NULL THEN 'COUPON' ELSE 'DIRECT' END, coalesce(p_online_payment,false) OR p_payment_method='PIX')
    RETURNING id INTO v_order_id;

    v_items_out := public._insert_order_lines(v_order_id, v_tenant.id, v_lines, v_discount, v_base, 'Sistema (checkout)');

    -- 12b. Consumo do cupom (contador com guarda + histórico)
    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(v_tenant.id, v_coupon_id, v_order_id, v_customer_id, v_discount, 'ONLINE', NULL);
    END IF;

    -- 15. Histórico
    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'PENDING', 'Pedido confirmado com sucesso pelo checkout online', 'Checkout Público');
    IF v_attr_card IS NOT NULL THEN
        PERFORM public._record_server_campaign_event(v_order_id, 'PURCHASE');
    END IF;

    RETURN public._checkout_order_summary(v_order_id, false);
END;
$function$

===== [B2] public.process_pos_sale_atomic(...)   md5(first 8)=b4969089  =====
CREATE OR REPLACE FUNCTION public.process_pos_sale_atomic(p_tenant_id uuid, p_items jsonb, p_payment_method text, p_customer_name text DEFAULT NULL::text, p_customer_phone text DEFAULT NULL::text, p_customer_id uuid DEFAULT NULL::uuid, p_coupon_code text DEFAULT NULL::text, p_idempotency_key uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user UUID := auth.uid();
    v_role TEXT;
    v_actor TEXT;
    v_existing UUID;
    v_cust_id UUID;
    v_cust_name TEXT;
    v_cust_phone TEXT;
    v_name TEXT;
    v_phone TEXT;
    v_lines JSONB := '[]'::jsonb;
    v_line RECORD;
    v_subtotal NUMERIC := 0;
    v_base NUMERIC := 0;
    v_discount NUMERIC := 0;
    v_coupon RECORD;
    v_coupon_id UUID;
    v_coupon_code TEXT;
    v_total NUMERIC;
    v_order_id UUID;
    v_result JSONB;
BEGIN
    IF v_user IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: autenticação necessária.' USING ERRCODE = '42501';
    END IF;
    v_role := public._tenant_role_of_caller(p_tenant_id);
    IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','CASHIER') THEN
        RAISE EXCEPTION 'POS_FORBIDDEN: somente OWNER, MANAGER ou CASHIER da loja podem registrar vendas no PDV.' USING ERRCODE = '42501';
    END IF;
    IF p_payment_method IS NULL OR p_payment_method NOT IN ('PIX','CREDIT_CARD','DEBIT_CARD','CASH') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_METHOD: forma de pagamento "%" inválida.', p_payment_method;
    END IF;
    IF length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_NOTE: observação com mais de 500 caracteres.';
    END IF;
    IF NOT public._rate_limit_hit('pos_sale', public._sha256_hex(v_user::text), p_tenant_id, 60, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas vendas em sequência; aguarde.';
    END IF;

    IF p_idempotency_key IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(p_tenant_id::text || ':' || p_idempotency_key::text, 0));
        SELECT id INTO v_existing FROM public.orders WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key;
        IF v_existing IS NOT NULL THEN
            RETURN public._checkout_order_summary(v_existing, true);
        END IF;
    END IF;

    IF p_customer_id IS NOT NULL THEN
        SELECT id, name, phone INTO v_cust_id, v_cust_name, v_cust_phone
        FROM public.customers WHERE id = p_customer_id AND tenant_id = p_tenant_id;
        IF v_cust_id IS NULL THEN
            RAISE EXCEPTION 'CUSTOMER_NOT_FOUND: cliente não encontrado nesta loja.';
        END IF;
    END IF;
    v_name := left(COALESCE(NULLIF(btrim(p_customer_name), ''), v_cust_name, 'Cliente Balcão'), 120);
    v_phone := left(COALESCE(NULLIF(regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g'), ''), v_cust_phone, ''), 32);

    FOR v_line IN SELECT * FROM public._price_items(p_tenant_id, p_items, true) LOOP
        IF v_line.r_stock < v_line.r_quantity THEN
            RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
                v_line.r_name, v_line.r_stock, v_line.r_quantity;
        END IF;
        v_subtotal := v_subtotal + round(v_line.r_unit_price * v_line.r_quantity, 2);
        IF NOT v_line.r_is_promotional THEN
            v_base := v_base + round(v_line.r_unit_price * v_line.r_quantity, 2);
        END IF;
        v_lines := v_lines || jsonb_build_object('product_id', v_line.r_product_id, 'quantity', v_line.r_quantity,
            'notes', v_line.r_notes, 'name', v_line.r_name, 'unit', v_line.r_unit, 'unit_price', v_line.r_unit_price,
            'original_price', v_line.r_original_price, 'is_promotional', v_line.r_is_promotional, 'item_kind', 'PRODUCT');
    END LOOP;

    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(p_tenant_id, p_coupon_code, p_customer_id, v_base, true);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;
    v_total := v_subtotal - v_discount;

    SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') INTO v_actor FROM public.users u WHERE u.id = v_user;
    v_actor := COALESCE(v_actor, 'Equipe') || ' (' || v_role || ')';

    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code)
    VALUES (p_tenant_id, p_customer_id, v_name, v_phone, NULL, 'Venda no Balcão (PDV)', NULL,
            v_subtotal, 0, v_discount, v_total, p_payment_method,
            CASE WHEN p_payment_method = 'PIX' THEN 'PENDING' ELSE 'PAID' END,
            'PICKUP', 'DELIVERED', NULLIF(btrim(COALESCE(p_notes, '')), ''), 'pos', NULL, p_idempotency_key, v_coupon_id, v_coupon_code)
    RETURNING id INTO v_order_id;

    PERFORM public._insert_order_lines(v_order_id, p_tenant_id, v_lines, v_discount, v_base, v_actor);

    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(p_tenant_id, v_coupon_id, v_order_id, p_customer_id, v_discount, 'POS', v_user);
    END IF;

    IF p_customer_id IS NOT NULL THEN
        PERFORM set_config('app.internal_customer_update', 'true', true);
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total,
            first_order_date = COALESCE(first_order_date, CURRENT_DATE), last_order_date = CURRENT_DATE, updated_at = now()
        WHERE id = p_customer_id AND tenant_id = p_tenant_id;
        PERFORM set_config('app.internal_customer_update', 'false', true);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'DELIVERED', 'Venda registrada no PDV', v_actor);

    v_result := public._checkout_order_summary(v_order_id, false);
    RETURN v_result;
END;
$function$

===== [B3] public.submit_round(...)   md5(first 8)=04ea25d0  =====
CREATE OR REPLACE FUNCTION public.submit_round(p_items jsonb, p_idempotency_key uuid, p_session_id uuid DEFAULT NULL::uuid, p_tab_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_tenant uuid;
  v_tab uuid := p_tab_id;
  v_session uuid := p_session_id;
  v_table uuid;
  v_name text;
  v_role text;
  v_config jsonb;
  v_round integer;
  v_subtotal numeric;
  v_limit numeric;
  v_order uuid;
  v_number integer;
  v_lines jsonb;
  v_existing record;
BEGIN
 PERFORM public._salon_lock_tenant((SELECT tenant_id FROM public.dining_tabs WHERE id=COALESCE(p_tab_id,(SELECT tab_id FROM public.tab_sessions WHERE id=p_session_id))));

  IF v_user IS NULL OR p_idempotency_key IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: sessão e chave de envio são obrigatórias.' USING ERRCODE = '42501';
  END IF;
  IF v_session IS NOT NULL THEN
    SELECT ts.tenant_id, ts.tab_id, ts.display_name INTO v_tenant, v_tab, v_name
    FROM public.tab_sessions ts WHERE ts.id = v_session AND ts.auth_user_id = v_user AND (ts.expires_at > now() OR ts.ended_reason = 'TAB_CLOSED');
    IF v_tenant IS NULL THEN RAISE EXCEPTION 'SESSION_INVALID: sessão da mesa inválida ou expirada.'; END IF;
  ELSE
    SELECT tb.tenant_id, ts.id, ts.display_name INTO v_tenant, v_session, v_name
    FROM public.dining_tabs tb
    LEFT JOIN LATERAL (
      SELECT x.id, x.display_name FROM public.tab_sessions x
      WHERE x.tab_id = tb.id AND x.tenant_id = tb.tenant_id ORDER BY x.expires_at DESC LIMIT 1
    ) ts ON true
    WHERE tb.id = v_tab;
    v_role := public._tenant_role_of_caller(v_tenant);
    IF v_tenant IS NULL OR COALESCE(v_role, '') NOT IN ('OWNER', 'MANAGER', 'WAITER', 'CASHIER') THEN
      RAISE EXCEPTION 'FORBIDDEN: acesso à comanda negado.' USING ERRCODE = '42501';
    END IF;
  END IF;
  v_config := public._dine_in_config(v_tenant);
  IF v_config IS NULL THEN RAISE EXCEPTION 'MODULE_DISABLED: salão indisponível.'; END IF;
  IF v_role IS NULL AND COALESCE((v_config ->> 'release_required')::boolean, true) THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.tab_sessions ts WHERE ts.id = v_session AND ts.approved_at IS NOT NULL
        AND (ts.expires_at > now() OR ts.ended_reason = 'TAB_CLOSED')
    ) THEN
      RAISE EXCEPTION 'SESSION_NOT_APPROVED: aguardando o garçom liberar sua mesa.';
    END IF;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':' || p_idempotency_key::text, 0));
  SELECT o.id, o.order_number INTO v_existing FROM public.orders o
  WHERE o.tenant_id = v_tenant AND o.fulfillment_type = 'DINE_IN' AND o.idempotency_key = p_idempotency_key;
  IF FOUND THEN
    IF NOT EXISTS (SELECT 1 FROM public.orders o WHERE o.id = v_existing.id AND o.tab_id = v_tab)
       OR (v_role IS NULL AND NOT EXISTS (SELECT 1 FROM public.tab_sessions ts
            WHERE ts.id = v_session AND ts.auth_user_id = v_user AND ts.tab_id = v_tab)) THEN
      RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave de envio já utilizada.';
    END IF;
    RETURN jsonb_build_object('orderId', v_existing.id, 'orderNumber', v_existing.order_number, 'replayed', true);
  END IF;
  SELECT tb.table_id INTO v_table FROM public.dining_tabs tb
  WHERE tb.id = v_tab AND tb.tenant_id = v_tenant AND tb.status = 'OPEN' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'TAB_CLOSED: conta encerrada. Para pedir de novo, chame o garçom.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.dining_tables dt WHERE dt.id = v_table AND dt.active) THEN
    RAISE EXCEPTION 'TABLE_UNAVAILABLE: mesa indisponível.';
  END IF;
  IF NOT public._rate_limit_hit('dine_in_submit', public._sha256_hex(v_user::text), v_tenant, 30, 60) THEN
    RAISE EXCEPTION 'RATE_LIMITED: aguarde antes de enviar outra rodada.';
  END IF;
  SELECT COALESCE(max(o.round_no), 0) + 1 INTO v_round
  FROM public.orders o WHERE o.tenant_id = v_tenant AND o.tab_id = v_tab AND o.fulfillment_type = 'DINE_IN';
  SELECT COALESCE((v_config ->> 'round_limit')::numeric, 300) INTO v_limit;
  SELECT jsonb_agg(jsonb_build_object(
           'product_id', x.r_product_id, 'quantity', x.r_quantity, 'notes', x.r_notes, 'name', x.r_name,
           'unit', x.r_unit, 'unit_price', x.r_unit_price, 'original_price', x.r_original_price,
           'is_promotional', x.r_is_promotional, 'item_kind', 'PRODUCT'
         )),
         round(sum(x.r_unit_price * x.r_quantity), 2)
  INTO v_lines, v_subtotal FROM public._price_items(v_tenant, p_items, true) x;
  IF v_subtotal > v_limit THEN
    RAISE EXCEPTION 'ROUND_LIMIT: limite por rodada é R$ %.', v_limit;
  END IF;
  INSERT INTO public.orders (
    tenant_id, customer_name, customer_phone, delivery_address, subtotal, delivery_fee, discount, total_amount,
    payment_method, payment_status, fulfillment_type, status, origin, tab_id, round_no, ordered_by_session_id,
    idempotency_key
  ) VALUES (
    v_tenant, COALESCE(NULLIF(v_name, ''), 'Atendimento'), '', '', v_subtotal, 0, 0, v_subtotal,
    'CASH', 'PENDING', 'DINE_IN', 'CONFIRMED', 'qr_code', v_tab, v_round, v_session,
    p_idempotency_key
  ) RETURNING id, order_number INTO v_order, v_number;
  PERFORM public._insert_order_lines(v_order, v_tenant, v_lines, 0, v_subtotal, 'Salão');
  INSERT INTO public.order_status_history (order_id, status, note, changed_by)
  VALUES (v_order, 'CONFIRMED', 'Rodada enviada pelo salão.', COALESCE(v_name, 'Salão'));
  RETURN jsonb_build_object('orderId', v_order, 'orderNumber', v_number, 'roundNo', v_round,
    'subtotal', v_subtotal, 'replayed', false);
END;
$function$

===== [B4] public.validate_coupon_pos(...)   md5(first 8)=14b96719  =====
CREATE OR REPLACE FUNCTION public.validate_coupon_pos(p_tenant_id uuid, p_code text, p_items jsonb, p_customer_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_code TEXT := public.normalize_coupon_code(p_code);
    v_coupon public.coupons;
    v_base NUMERIC := 0;
    v_res JSONB;
BEGIN
    IF auth.uid() IS NULL OR NOT public.has_tenant_scoped_role(p_tenant_id, ARRAY['OWNER','MANAGER','CASHIER']) THEN
        RAISE EXCEPTION 'POS_FORBIDDEN: somente OWNER, MANAGER ou CASHIER da loja.' USING ERRCODE = '42501';
    END IF;
    IF NOT public._rate_limit_hit('validate_coupon_pos', public._sha256_hex(auth.uid()::text), p_tenant_id, 30, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas tentativas; aguarde um minuto.';
    END IF;
    IF p_customer_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.customers WHERE id = p_customer_id AND tenant_id = p_tenant_id) THEN
        RAISE EXCEPTION 'CUSTOMER_NOT_FOUND: cliente não encontrado nesta loja.';
    END IF;
    SELECT COALESCE(sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional), 0) INTO v_base
    FROM public._price_items(p_tenant_id, p_items, false);
    IF v_code IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public.coupons WHERE tenant_id = p_tenant_id AND code = v_code;
    END IF;
    v_res := public._coupon_evaluate(v_coupon, p_customer_id, v_base, true);
    RETURN jsonb_build_object('valid', (v_res ->> 'ok')::boolean, 'reason', v_res ->> 'reason',
                              'message', CASE WHEN (v_res ->> 'ok')::boolean THEN 'Cupom aplicado.' ELSE public._coupon_message(v_res ->> 'reason') END,
                              'code', CASE WHEN (v_res ->> 'ok')::boolean THEN v_coupon.code END,
                              'discount', COALESCE((v_res ->> 'discount')::numeric, 0),
                              'eligible_base', v_base);
END;
$function$

===== [B5] private.antibot_validate_coupon(text,text,jsonb) [LIVE-ONLY SNAPSHOT]   md5(first 8)=43fe31dd  =====
CREATE OR REPLACE FUNCTION private.antibot_validate_coupon(p_tenant_slug text, p_code text, p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_tenant UUID;
    v_code TEXT := public.normalize_coupon_code(p_code);
    v_coupon public.coupons;
    v_customer UUID;
    v_base NUMERIC := 0;
    v_res JSONB;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: faça login para usar cupons.' USING ERRCODE = '42501';
    END IF;
    IF NOT public._rate_limit_hit('validate_coupon', public._sha256_hex(auth.uid()::text), NULL, 10, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas tentativas; aguarde um minuto.';
    END IF;
    SELECT id INTO v_tenant FROM public.tenants WHERE slug = p_tenant_slug AND status = 'ACTIVE';
    IF v_tenant IS NULL THEN
        RAISE EXCEPTION 'STORE_UNAVAILABLE: loja indisponível.';
    END IF;
    SELECT COALESCE(sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional), 0) INTO v_base
    FROM public._price_items(v_tenant, p_items, false);
    IF v_code IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public.coupons WHERE tenant_id = v_tenant AND code = v_code;
    END IF;
    SELECT id INTO v_customer FROM public.customers WHERE tenant_id = v_tenant AND user_id = auth.uid();
    v_res := public._coupon_evaluate(v_coupon, v_customer, v_base, false);
    RETURN jsonb_build_object('valid', (v_res ->> 'ok')::boolean, 'reason', v_res ->> 'reason',
                              'message', CASE WHEN (v_res ->> 'ok')::boolean THEN 'Cupom aplicado.' ELSE public._coupon_message(v_res ->> 'reason') END,
                              'code', CASE WHEN (v_res ->> 'ok')::boolean THEN v_coupon.code END,
                              'discount', COALESCE((v_res ->> 'discount')::numeric, 0),
                              'eligible_base', v_base);
END;
$function$

===== [B6] public._carousel_totem_base(text,jsonb,uuid) [LIVE-ONLY]   md5(first 8)=5ad1c9e1  =====
CREATE OR REPLACE FUNCTION public._carousel_totem_base(p_token text, p_items jsonb, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_device uuid;v_tenant uuid;v_label text;v_existing uuid;v_order uuid;
 v_item jsonb;v_pid uuid;v_qty integer;v_name text;v_price numeric(10,2);
 v_total numeric(10,2):=0;v_notes text;v_timeout integer;v_provider text;v_result jsonb;
 v_lines jsonb:='[]'::jsonb;v_line record;
BEGIN
 SELECT d.o_device,d.o_tenant,d.o_label INTO v_device,v_tenant,v_label FROM public._totem_device_ok(p_token) d;
 IF p_idempotency_key IS NULL THEN RAISE EXCEPTION 'INVALID_TOTEM_ORDER: chave obrigatória' USING ERRCODE='22023'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_tenant::text),pg_catalog.hashtext(p_idempotency_key::text));
 SELECT id INTO v_existing FROM public.orders WHERE tenant_id=v_tenant AND totem_device_id=v_device AND idempotency_key=p_idempotency_key LIMIT 1;
 IF v_existing IS NOT NULL THEN
  v_result:=public._totem_payment_response(v_existing,v_device,v_tenant);
  RETURN v_result||jsonb_build_object('idempotent',true);
 END IF;
 IF NOT public._rate_limit_hit('totem_order_device',v_device::text,v_tenant,12,300) THEN
  RAISE EXCEPTION 'RATE_LIMITED: muitos pedidos' USING ERRCODE='P0001';
 END IF;
 IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 50 THEN
  RAISE EXCEPTION 'INVALID_TOTEM_ORDER: 1 a 50 itens' USING ERRCODE='22023';
 END IF;
 -- Price each cart line separately: repeated configurations may have different notes.
 -- Keep intermediates local to this invocation of the SECURITY DEFINER function.
 FOR v_item IN SELECT value FROM jsonb_array_elements(p_items) ORDER BY value->>'productId' LOOP
  SELECT * INTO v_line FROM public._price_items(v_tenant,jsonb_build_array(v_item),true);
  IF v_line.r_quantity>99 OR length(coalesce(v_line.r_notes,''))>200 THEN
   RAISE EXCEPTION 'INVALID_TOTEM_ORDER: quantidade ou observação inválida' USING ERRCODE='22023';
  END IF;
  v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
   'product_id',v_line.r_product_id,'product_name',v_line.r_name,'quantity',v_line.r_quantity,
   'unit_price',v_line.r_unit_price,'notes',v_line.r_notes,'input',v_item));
  v_total:=v_total+v_line.r_quantity*v_line.r_unit_price;
 END LOOP;
 IF EXISTS(SELECT 1 FROM jsonb_to_recordset(v_lines) l(product_id uuid,quantity integer)
 JOIN (SELECT * FROM public.products WHERE NOT carousel_only) p ON p.id=l.product_id AND p.tenant_id=v_tenant
 GROUP BY p.id,p.stock_quantity HAVING sum(l.quantity)>p.stock_quantity) THEN
  RAISE EXCEPTION 'OUT_OF_STOCK: item indisponível na quantidade solicitada.';
 END IF;
 SELECT coalesce(timeout_seconds,240),coalesce(provider,'manual') INTO v_timeout,v_provider
 FROM public.totem_payment_settings WHERE tenant_id=v_tenant;
 v_timeout:=coalesce(v_timeout,240);v_provider:=coalesce(v_provider,'manual');
 -- All automated terminal adapters are disabled until an authenticated backend exists.
 IF v_provider<>'manual' THEN v_provider:='manual'; END IF;
 INSERT INTO public.orders(tenant_id,customer_name,customer_phone,delivery_address,subtotal,delivery_fee,discount,total_amount,payment_method,payment_status,fulfillment_type,status,notes,origin,totem_device_id,idempotency_key,awaiting_online_payment)
 VALUES(v_tenant,'Totem','-','Totem do salão',v_total,0,0,v_total,'CASH','PENDING','PICKUP','PENDING','Aguardando pagamento na maquininha','direct',v_device,p_idempotency_key,true)
 RETURNING id INTO v_order;
 FOR v_item IN SELECT value FROM jsonb_array_elements(v_lines) LOOP
  -- The snapshot trigger must see only this line, including identical options
  -- repeated with different notes or configurations with the same price.
  PERFORM set_config('app.product_option_items',jsonb_build_array(v_item->'input')::text,true);
  PERFORM set_config('app.product_option_used','[]',true);
  INSERT INTO public.order_items(order_id,product_id,product_name,quantity,unit_price,total_price,notes)
  VALUES(v_order,(v_item->>'product_id')::uuid,v_item->>'product_name',(v_item->>'quantity')::integer,
   (v_item->>'unit_price')::numeric,(v_item->>'quantity')::integer*(v_item->>'unit_price')::numeric,v_item->>'notes');
 END LOOP;
 PERFORM set_config('app.product_option_items','',true);
 PERFORM set_config('app.product_option_used','',true);
 INSERT INTO public.totem_payment_attempts(tenant_id,order_id,device_id,provider,amount,expires_at)
 VALUES(v_tenant,v_order,v_device,v_provider,v_total,now()+make_interval(secs=>v_timeout));
 RETURN public._totem_payment_response(v_order,v_device,v_tenant)||jsonb_build_object('idempotent',false);
END $function$

===== [C] public._insert_order_lines(uuid,uuid,jsonb,numeric,numeric,text)   md5(first 8)=a7d9575a  =====
CREATE OR REPLACE FUNCTION public._insert_order_lines(p_order_id uuid, p_tenant uuid, p_lines jsonb, p_discount numeric, p_eligible_base numeric, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE plan jsonb; x jsonb; k record; result jsonb; previous numeric;
BEGIN
 plan:=COALESCE(NULLIF(current_setting('app.carousel_plan',true),'')::jsonb,'[]');
 FOR x IN SELECT value FROM jsonb_array_elements(plan) ORDER BY value->>'item' LOOP
  PERFORM public._carousel_terms(p_tenant,(x->>'item')::uuid,(x->>'product')::uuid,(x->>'quantity')::int,now(),true);
  UPDATE public.promotion_carousel_items SET units_sold=units_sold+(x->>'quantity')::int WHERE tenant_id=p_tenant AND id=(x->>'item')::uuid;
 END LOOP;
 FOR k IN SELECT c.product_id,sum(c.quantity*(x.value->>'quantity')::int)::int qty
 FROM jsonb_array_elements(plan) x JOIN public.carousel_kit_components c ON c.item_id=(x.value->>'item')::uuid AND c.tenant_id=p_tenant
 GROUP BY c.product_id ORDER BY c.product_id LOOP
  SELECT stock_quantity INTO previous FROM public.products WHERE tenant_id=p_tenant AND id=k.product_id AND is_active FOR UPDATE;
  IF previous IS NULL OR previous<k.qty THEN RAISE EXCEPTION 'OUT_OF_STOCK: componentes do kit.'; END IF;
  INSERT INTO public.carousel_kit_order_consumptions(tenant_id,order_id,product_id,quantity)
  VALUES(p_tenant,p_order_id,k.product_id,k.qty);
  UPDATE public.products SET stock_quantity=previous-k.qty WHERE tenant_id=p_tenant AND id=k.product_id;
  INSERT INTO public.inventory_movements(tenant_id,product_id,product_name,quantity,type,reference_id,reason,previous_stock,new_stock,created_by_name)
  SELECT p_tenant,id,name,-k.qty,'VENDA',p_order_id::text,'Componentes de kit promocional',previous,previous-k.qty,p_actor
  FROM public.products WHERE tenant_id=p_tenant AND id=k.product_id;
 END LOOP;
 result:=public._carousel_insert_base(p_order_id,p_tenant,p_lines,p_discount,p_eligible_base,p_actor);
 PERFORM set_config('app.carousel_plan','[]',true);
 RETURN result;
END $function$

===== [C] public._carousel_insert_base(uuid,uuid,jsonb,numeric,numeric,text) [LIVE-ONLY]   md5(first 8)=b07855d7  =====
CREATE OR REPLACE FUNCTION public._carousel_insert_base(p_order_id uuid, p_tenant uuid, p_lines jsonb, p_discount numeric, p_eligible_base numeric, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_line JSONB;
    v_total NUMERIC;
    v_share NUMERIC;
    v_allocated NUMERIC := 0;
    v_eligible_left INT;
    v_prev numeric(14,3);
    v_out JSONB := '[]'::jsonb;
    v_pid UUID;
    v_qty INT;
BEGIN
    SELECT count(*) INTO v_eligible_left FROM jsonb_array_elements(p_lines) l WHERE NOT (l ->> 'is_promotional')::boolean;
    FOR v_line IN SELECT l FROM jsonb_array_elements(p_lines) l ORDER BY l ->> 'product_id' NULLS LAST, l ->> 'card_id' LOOP
        v_pid := NULLIF(v_line ->> 'product_id', '')::uuid;
        v_qty := (v_line ->> 'quantity')::int;
        v_total := round((v_line ->> 'unit_price')::numeric * v_qty, 2);
        v_share := 0;
        IF COALESCE(p_discount, 0) > 0 AND NOT (v_line ->> 'is_promotional')::boolean THEN
            v_eligible_left := v_eligible_left - 1;
            IF v_eligible_left = 0 THEN
                v_share := p_discount - v_allocated;
            ELSE
                v_share := round(p_discount * v_total / p_eligible_base, 2);
            END IF;
            v_allocated := v_allocated + v_share;
        END IF;

        INSERT INTO public.order_items (order_id, product_id, product_name, quantity, unit_price, total_price, notes, unit,
                                        original_unit_price, discount_amount, item_kind, offer_id, card_id)
        VALUES (p_order_id, v_pid, v_line ->> 'name', v_qty, (v_line ->> 'unit_price')::numeric, v_total,
                v_line ->> 'notes', COALESCE(v_line ->> 'unit', 'un'), (v_line ->> 'original_price')::numeric, v_share,
                COALESCE(v_line ->> 'item_kind', 'PRODUCT'), NULLIF(v_line ->> 'offer_id', '')::uuid,
                NULLIF(v_line ->> 'card_id', '')::uuid);

        IF v_pid IS NOT NULL THEN
            SELECT stock_quantity INTO v_prev FROM public.products WHERE id = v_pid AND tenant_id = p_tenant FOR UPDATE;
            IF v_prev < v_qty THEN
                RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
                    v_line ->> 'name', v_prev, v_qty;
            END IF;
            UPDATE public.products SET stock_quantity = v_prev - v_qty, updated_at = now() WHERE id = v_pid AND tenant_id = p_tenant;
            INSERT INTO public.inventory_movements (tenant_id, product_id, product_name, quantity, type, reference_id, reason,
                                                    previous_stock, new_stock, created_by_name)
            VALUES (p_tenant, v_pid, v_line ->> 'name', -v_qty, 'VENDA', p_order_id::text,
                    'Baixa atômica por venda - Pedido #' || p_order_id::text, v_prev, v_prev - v_qty, p_actor);
        END IF;

        v_out := v_out || jsonb_build_object('product_id', v_pid, 'quantity', v_qty,
            'unit_price', (v_line ->> 'unit_price')::numeric, 'original_unit_price', (v_line ->> 'original_price')::numeric,
            'is_promotional', (v_line ->> 'is_promotional')::boolean, 'discount_amount', v_share);
    END LOOP;
    RETURN v_out;
END;
$function$

===== [C] public._carousel_restock_base(uuid,text) [LIVE-ONLY]   md5(first 8)=7b7e70d2  =====
CREATE OR REPLACE FUNCTION public._carousel_restock_base(p_order_id uuid, p_actor text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_tenant UUID;
    v_item RECORD;
    v_prev numeric(14,3);
    v_count INT := 0;
BEGIN
    SELECT tenant_id INTO v_tenant FROM public.orders WHERE id = p_order_id;
    IF EXISTS (SELECT 1 FROM public.inventory_movements
               WHERE reference_id = p_order_id::text AND type = 'ESTORNO' AND tenant_id = v_tenant) THEN
        RETURN 0; -- já devolvido
    END IF;
    FOR v_item IN
        SELECT oi.product_id, oi.product_name, sum(oi.quantity)::int AS qty
        FROM public.order_items oi
        WHERE oi.order_id = p_order_id AND oi.product_id IS NOT NULL
        GROUP BY oi.product_id, oi.product_name
        ORDER BY oi.product_id
    LOOP
        SELECT stock_quantity INTO v_prev FROM public.products
        WHERE id = v_item.product_id AND tenant_id = v_tenant FOR UPDATE;
        IF NOT FOUND THEN
            CONTINUE; -- produto removido ou de outro tenant: nada a devolver
        END IF;
        UPDATE public.products SET stock_quantity = v_prev + v_item.qty, updated_at = now()
        WHERE id = v_item.product_id AND tenant_id = v_tenant;
        INSERT INTO public.inventory_movements (tenant_id, product_id, product_name, quantity, type, reference_id,
                                                reason, previous_stock, new_stock, created_by_name)
        VALUES (v_tenant, v_item.product_id, v_item.product_name, v_item.qty, 'ESTORNO', p_order_id::text,
                'Devolução de estoque por cancelamento do pedido', v_prev, v_prev + v_item.qty, COALESCE(p_actor, 'Sistema'));
        v_count := v_count + 1;
    END LOOP;
    RETURN v_count;
END;
$function$

===== [C] public._carousel_terms(...)   md5(first 8)=e3ba22e7  =====
CREATE OR REPLACE FUNCTION public._carousel_terms(p_tenant uuid, p_item uuid, p_product uuid, p_quantity integer, p_at timestamp with time zone, p_lock boolean)
 RETURNS TABLE(unit_price numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE i public.promotion_carousel_items; c public.promotion_carousels; p public.products; v numeric;
BEGIN
 IF p_lock THEN
  SELECT * INTO i FROM public.promotion_carousel_items WHERE tenant_id=p_tenant AND id=p_item FOR UPDATE;
 ELSE
  SELECT * INTO i FROM public.promotion_carousel_items WHERE tenant_id=p_tenant AND id=p_item;
 END IF;
 SELECT * INTO c FROM public.promotion_carousels WHERE tenant_id=p_tenant AND id=i.carousel_id;
 SELECT * INTO p FROM public.products WHERE tenant_id=p_tenant AND id=p_product;
 IF i.id IS NULL OR p.id IS NULL OR i.product_id<>p_product OR NOT p.is_active OR NOT i.is_active OR NOT c.is_active OR NOT c.show_in_store
  OR (i.start_at IS NOT NULL AND i.start_at>p_at) OR (i.end_at IS NOT NULL AND i.end_at<=p_at)
  OR (c.start_at IS NOT NULL AND c.start_at>p_at) OR (c.end_at IS NOT NULL AND c.end_at<=p_at)
  OR (i.unit_limit IS NOT NULL AND i.units_sold+p_quantity>i.unit_limit) OR p.stock_quantity<p_quantity THEN
  RAISE EXCEPTION 'CAMPAIGN_ITEM_INVALID: promoção vencida, indisponível ou sem unidades.';
 END IF;
 v := round(CASE i.discount_type WHEN 'PERCENTAGE' THEN p.price*(1-i.discount_value/100)
 WHEN 'FIXED_AMOUNT' THEN p.price-i.discount_value WHEN 'PROMOTIONAL_PRICE' THEN i.discount_value ELSE p.price END,2);
 IF v::text='NaN' OR v<=0 OR v>p.price THEN RAISE EXCEPTION 'CAMPAIGN_PRICE_INVALID'; END IF;
 IF EXISTS(SELECT 1 FROM public.carousel_kit_components k JOIN public.products cp ON cp.tenant_id=k.tenant_id AND cp.id=k.product_id
 WHERE k.item_id=i.id AND (NOT cp.is_active OR cp.carousel_only OR cp.stock_quantity<k.quantity*p_quantity)) THEN
  RAISE EXCEPTION 'CAMPAIGN_ITEM_INVALID: componentes do kit indisponíveis.';
 END IF;
 RETURN QUERY SELECT v;
END $function$

===== [C] public._resolve_promotional_terms(...)   md5(first 8)=d5d25fa1  =====
CREATE OR REPLACE FUNCTION public._resolve_promotional_terms(p_tenant uuid, p_campaign_id uuid, p_card_id uuid, p_offer_id uuid, p_qty integer, p_lock boolean)
 RETURNS TABLE(r_campaign_id uuid, r_card_id uuid, r_offer_id uuid, r_product_id uuid, r_item_kind text, r_name text, r_unit text, r_unit_price numeric, r_original_price numeric, r_is_promotional boolean, r_fulfillment text, r_max_qty integer, r_limit_per_customer integer, r_limit_scope text, r_stock integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_card public.campaign_cards;
    v_offer public.offers;
    v_prod public.products;
    v_ep RECORD;
    v_unavailable CONSTANT TEXT := 'PROMO_UNAVAILABLE: promoção indisponível.';
BEGIN
    IF p_qty IS NULL OR p_qty < 1 OR p_qty > 999 THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: quantidade deve estar entre 1 e 999.';
    END IF;
    IF p_card_id IS NOT NULL THEN
        IF p_campaign_id IS NULL THEN
            RAISE EXCEPTION '%', v_unavailable;
        END IF;
        IF p_lock THEN
            SELECT * INTO v_card FROM public.campaign_cards WHERE id = p_card_id AND tenant_id = p_tenant FOR UPDATE;
        ELSE
            SELECT * INTO v_card FROM public.campaign_cards WHERE id = p_card_id AND tenant_id = p_tenant;
        END IF;
        IF v_card.id IS NULL OR v_card.campaign_id <> p_campaign_id OR v_card.commercial_mode = 'BANNER_ONLY'
           OR NOT public._campaign_card_visible_at(v_card.id, now()) THEN
            RAISE EXCEPTION '%', v_unavailable;
        END IF;
        IF v_card.commercial_mode = 'OFFER' THEN
            IF p_offer_id IS NOT NULL AND p_offer_id <> v_card.offer_id THEN
                RAISE EXCEPTION '%', v_unavailable;
            END IF;
            p_offer_id := v_card.offer_id;
        ELSIF p_offer_id IS NOT NULL THEN
            RAISE EXCEPTION '%', v_unavailable;
        END IF;
    ELSIF p_campaign_id IS NOT NULL OR p_offer_id IS NULL THEN
        RAISE EXCEPTION '%', v_unavailable;
    END IF;

    r_campaign_id := v_card.campaign_id;
    r_card_id := v_card.id;

    IF v_card.id IS NOT NULL AND v_card.commercial_mode = 'CUSTOM' THEN
        r_item_kind := 'CUSTOM';
        r_name := v_card.custom_name;
        r_unit := 'un';
        r_unit_price := v_card.custom_price;
        r_original_price := COALESCE(v_card.custom_original_price, v_card.custom_price);
        r_is_promotional := true; -- termo promocional próprio: cupom não acumula (decisão 8)
        r_fulfillment := COALESCE(v_card.custom_fulfillment, 'BOTH');
        r_max_qty := v_card.custom_max_qty_per_order;
        r_limit_per_customer := v_card.custom_usage_limit_per_customer;
        r_limit_scope := 'CARD';
        r_stock := NULL;
        RETURN NEXT;
        RETURN;
    END IF;

    IF p_offer_id IS NOT NULL THEN
        IF p_lock THEN
            SELECT * INTO v_offer FROM public.offers WHERE id = p_offer_id AND tenant_id = p_tenant FOR UPDATE;
        ELSE
            SELECT * INTO v_offer FROM public.offers WHERE id = p_offer_id AND tenant_id = p_tenant;
        END IF;
        IF v_offer.id IS NULL OR NOT v_offer.has_promo_checkout OR v_offer.product_id IS NULL
           OR NOT public._offer_is_live(v_offer.id, now()) THEN
            RAISE EXCEPTION '%', v_unavailable;
        END IF;
        r_product_id := v_offer.product_id;
    ELSE
        r_product_id := v_card.product_id; -- modo PRODUCT
    END IF;

    -- Produto do MESMO tenant (F1-A: vínculo legado inválido nunca é comprável)
    IF p_lock THEN
        SELECT * INTO v_prod FROM public.products WHERE id = r_product_id AND tenant_id = p_tenant FOR UPDATE;
    ELSE
        SELECT * INTO v_prod FROM public.products WHERE id = r_product_id AND tenant_id = p_tenant;
    END IF;
    IF v_prod.id IS NULL OR NOT v_prod.is_active THEN
        RAISE EXCEPTION '%', v_unavailable;
    END IF;
    SELECT * INTO v_ep FROM public._effective_product_price(p_tenant, v_prod.id, now());

    r_offer_id := v_offer.id;
    r_name := v_prod.name;
    r_unit := COALESCE(v_prod.unit, 'un');
    r_original_price := v_prod.price;
    r_stock := v_prod.stock_quantity;
    IF v_offer.id IS NOT NULL THEN
        r_item_kind := 'OFFER';
        r_unit_price := LEAST(v_offer.promo_price, v_ep.unit_price); -- menor preço vence; nunca acumula
        r_fulfillment := COALESCE(v_offer.promo_fulfillment, 'BOTH');
        r_max_qty := v_offer.promo_max_qty_per_order;
        r_limit_per_customer := v_offer.promo_usage_limit_per_customer;
        r_limit_scope := 'OFFER';
    ELSE
        r_item_kind := 'CARD_PRODUCT';
        r_unit_price := LEAST(COALESCE(v_card.card_promotional_price, v_ep.unit_price), v_ep.unit_price);
        r_fulfillment := COALESCE(v_card.custom_fulfillment, 'BOTH');
        r_max_qty := v_card.custom_max_qty_per_order;
        r_limit_per_customer := v_card.custom_usage_limit_per_customer;
        r_limit_scope := 'CARD';
    END IF;
    r_is_promotional := r_unit_price < r_original_price;
    RETURN NEXT;
END;
$function$

===== [C] public._checkout_order_summary(uuid,boolean)   md5(first 8)=48ac1c83  =====
CREATE OR REPLACE FUNCTION public._checkout_order_summary(p_order_id uuid, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT jsonb_build_object(
        'order_id', o.id, 'order_number', o.order_number, 'subtotal', o.subtotal, 'discount', o.discount,
        'delivery_fee', o.delivery_fee, 'total_amount', o.total_amount, 'status', o.status,
        'payment_status', o.payment_status,
        'coupon', CASE WHEN o.coupon_code IS NULL THEN NULL ELSE jsonb_build_object('code', o.coupon_code, 'discount', o.discount) END,
        'prep_time_minutes', o.prep_time_minutes,
        'items', COALESCE((SELECT jsonb_agg(jsonb_build_object('product_id', oi.product_id, 'quantity', oi.quantity,
                     'unit_price', oi.unit_price, 'original_unit_price', oi.original_unit_price,
                     'is_promotional', (oi.original_unit_price IS NOT NULL AND oi.unit_price < oi.original_unit_price),
                     'discount_amount', oi.discount_amount) ORDER BY oi.product_id)
                   FROM public.order_items oi WHERE oi.order_id = o.id), '[]'::jsonb),
        'payment', jsonb_build_object('method', o.payment_method,
                     'pix_available', (o.payment_method = 'PIX' AND EXISTS (SELECT 1 FROM public.tenant_payment_settings ps
                                       WHERE ps.tenant_id = o.tenant_id AND ps.pix_enabled))),
        'replayed', p_replayed)
    FROM public.orders o WHERE o.id = p_order_id;
$function$

===== [C] public._promo_counter_adjust(uuid,integer)   md5(first 8)=f4007d4a  =====
CREATE OR REPLACE FUNCTION public._promo_counter_adjust(p_order_id uuid, p_direction integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    r RECORD;
BEGIN
    IF p_direction NOT IN (1, -1) THEN
        RAISE EXCEPTION 'INVALID_DIRECTION';
    END IF;
    FOR r IN SELECT card_id AS id, sum(quantity)::int AS q FROM public.order_items
             WHERE order_id = p_order_id AND card_id IS NOT NULL AND item_kind IN ('CUSTOM','CARD_PRODUCT')
             GROUP BY card_id ORDER BY card_id LOOP
        IF p_direction = 1 THEN
            UPDATE public.campaign_cards SET custom_times_used = custom_times_used + r.q
            WHERE id = r.id AND (custom_usage_limit IS NULL OR custom_times_used + r.q <= custom_usage_limit);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'PROMO_EXHAUSTED: limite de uso da promoção atingido.';
            END IF;
        ELSE
            UPDATE public.campaign_cards SET custom_times_used = GREATEST(custom_times_used - r.q, 0) WHERE id = r.id;
        END IF;
    END LOOP;
    FOR r IN SELECT offer_id AS id, sum(quantity)::int AS q FROM public.order_items
             WHERE order_id = p_order_id AND offer_id IS NOT NULL AND item_kind = 'OFFER'
             GROUP BY offer_id ORDER BY offer_id LOOP
        IF p_direction = 1 THEN
            UPDATE public.offers SET promo_times_used = promo_times_used + r.q
            WHERE id = r.id AND (promo_usage_limit IS NULL OR promo_times_used + r.q <= promo_usage_limit);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'PROMO_EXHAUSTED: limite de uso da promoção atingido.';
            END IF;
        ELSE
            UPDATE public.offers SET promo_times_used = GREATEST(promo_times_used - r.q, 0) WHERE id = r.id;
        END IF;
    END LOOP;
END;
$function$

===== [C] public._product_option_snapshot_after_order_item()   md5(first 8)=c0b8655b  =====
CREATE OR REPLACE FUNCTION public._product_option_snapshot_after_order_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_items jsonb;
  v_line jsonb;
  v_selection jsonb;
  v_tenant uuid;
  v_used jsonb := '[]'::jsonb;
  v_signature text;
BEGIN
  v_items := NULLIF(current_setting('app.product_option_items', true), '')::jsonb;
  IF v_items IS NULL THEN RETURN NEW; END IF;
  v_used := COALESCE(NULLIF(current_setting('app.product_option_used', true), '')::jsonb, '[]'::jsonb);
  SELECT e.value,
         NEW.product_id::text || ':' || COALESCE(e.value->>'campaignItemId','catalog') || ':' || public._normalize_product_option_selections(e.value -> 'options')::text
  INTO v_line, v_signature
  FROM jsonb_array_elements(v_items) AS e(value)
  WHERE e.value ->> 'productId' = NEW.product_id::text
    AND jsonb_array_length(COALESCE(e.value -> 'options', '[]'::jsonb)) > 0
    AND NOT (v_used @> jsonb_build_array(
      NEW.product_id::text || ':' || COALESCE(e.value->>'campaignItemId','catalog') || ':' || public._normalize_product_option_selections(e.value -> 'options')::text
    ))
    AND NEW.unit_price = (
      SELECT CASE WHEN e.value->>'source'='campaign' THEN (SELECT unit_price FROM public._carousel_terms((SELECT tenant_id FROM public.orders WHERE id=NEW.order_id),(e.value->>'campaignItemId')::uuid,NEW.product_id,0,now(),false)) ELSE price.unit_price END + public._product_option_selection_price(
        (SELECT o.tenant_id FROM public.orders o WHERE o.id = NEW.order_id),
        NEW.product_id, e.value -> 'options'
      )::numeric / 100
      FROM public._effective_product_price(
        (SELECT o.tenant_id FROM public.orders o WHERE o.id = NEW.order_id),
        NEW.product_id, now()
      ) price
    )
  ORDER BY public._normalize_product_option_selections(e.value -> 'options')::text
  LIMIT 1;
  IF v_line IS NULL OR jsonb_typeof(v_line -> 'options') <> 'array' THEN RETURN NEW; END IF;
  SELECT o.tenant_id INTO v_tenant FROM public.orders o WHERE o.id = NEW.order_id;
  FOR v_selection IN SELECT s FROM jsonb_array_elements(v_line -> 'options') s LOOP
    INSERT INTO public.order_item_options (
      tenant_id, order_item_id, group_id, option_id, group_name_snapshot, option_name_snapshot,
      qty, unit_price_cents, fraction
    )
    SELECT v_tenant, NEW.id, g.id, o.id, g.name, o.name,
           (v_selection ->> 'qty')::integer, o.extra_price_cents,
           NULLIF(v_selection ->> 'fraction', '')::numeric
    FROM public.product_options o
    JOIN public.product_option_groups g ON g.id = o.group_id AND g.tenant_id = o.tenant_id
    WHERE o.tenant_id = v_tenant AND g.id = (v_selection ->> 'group_id')::uuid
      AND o.id = (v_selection ->> 'option_id')::uuid;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'ADICIONAL_INDISPONIVEL: A opção mudou durante a criação do pedido.';
    END IF;
  END LOOP;
  PERFORM set_config('app.product_option_used', (v_used || jsonb_build_array(v_signature))::text, true);
  RETURN NEW;
END;
$function$

===== [C] private.antibot_process_promotional_checkout_atomic(...) [LIVE-ONLY SNAPSHOT]   md5(first 8)=906fb87b  =====
CREATE OR REPLACE FUNCTION private.antibot_process_promotional_checkout_atomic(p_store_slug text, p_campaign_id uuid, p_card_id uuid, p_offer_id uuid, p_quantity integer, p_customer_name text, p_customer_phone text, p_delivery_address text, p_address_details jsonb, p_payment_method text, p_fulfillment_type text, p_notes text, p_coupon_code text DEFAULT NULL::text, p_idempotency_key uuid DEFAULT NULL::uuid, p_online_payment boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_email TEXT;
    v_phone TEXT;
    v_address TEXT;
    v_tenant RECORD;
    v_existing UUID;
    v_terms RECORD;
    v_subtotal NUMERIC;
    v_base NUMERIC := 0;
    v_delivery_fee NUMERIC := 0;
    v_discount NUMERIC := 0;
    v_total NUMERIC;
    v_coupon RECORD;
    v_coupon_id UUID;
    v_coupon_code TEXT;
    v_customer_id UUID;
    v_used INT;
    v_order_id UUID;
    v_result JSONB;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: é necessário estar conectado para finalizar o pedido.' USING ERRCODE = '42501';
    END IF;
    IF NOT public._rate_limit_hit('promo_checkout', public._sha256_hex(v_user_id::text), NULL, 10, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas tentativas de pedido; aguarde um minuto.';
    END IF;
    IF p_customer_name IS NULL OR btrim(p_customer_name) = '' OR length(btrim(p_customer_name)) > 120 THEN
        RAISE EXCEPTION 'INVALID_CUSTOMER: o nome do cliente é obrigatório (até 120 caracteres).';
    END IF;
    v_phone := regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g');
    IF length(v_phone) < 10 OR length(v_phone) > 15 THEN
        RAISE EXCEPTION 'INVALID_PHONE: número de WhatsApp inválido. Informe um número com DDD.';
    END IF;
    IF p_fulfillment_type IS NULL OR p_fulfillment_type NOT IN ('DELIVERY','PICKUP') THEN
        RAISE EXCEPTION 'INVALID_FULFILLMENT: tipo de entrega "%" inválido. Valores aceitos: DELIVERY, PICKUP.', p_fulfillment_type;
    END IF;
    IF p_payment_method IS NULL OR p_payment_method NOT IN ('PIX','CREDIT_CARD','DEBIT_CARD','CASH') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_METHOD: forma de pagamento "%" inválida.', p_payment_method;
    END IF;
    v_address := btrim(COALESCE(p_delivery_address, ''));
    IF length(v_address) > 500 OR length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_INPUT: endereço ou observação com mais de 500 caracteres.';
    END IF;
    IF p_fulfillment_type = 'DELIVERY' AND v_address = '' THEN
        RAISE EXCEPTION 'ADDRESS_REQUIRED: endereço de entrega é obrigatório para DELIVERY.';
    ELSIF v_address = '' THEN
        v_address := 'Retirada no Balcão';
    END IF;
    SELECT NULLIF(btrim(email), '') INTO v_email FROM auth.users WHERE id = v_user_id;

    SELECT t.id, s.is_open, COALESCE(s.min_order_value, 0) AS min_order_value, COALESCE(s.delivery_fee, 0) AS delivery_fee,
           s.free_delivery_threshold, s.default_prep_time_minutes
    INTO v_tenant
    FROM public.tenants t LEFT JOIN public.tenant_settings s ON s.tenant_id = t.id
    WHERE t.slug = p_store_slug AND t.status = 'ACTIVE';
    IF v_tenant.id IS NULL THEN
        RAISE EXCEPTION 'STORE_UNAVAILABLE: estabelecimento não encontrado ou indisponível para pedidos.';
    END IF;
    IF v_tenant.is_open IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'STORE_CLOSED: a loja está fechada no momento.';
    END IF;

    IF p_idempotency_key IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(v_tenant.id::text || ':' || p_idempotency_key::text, 0));
        SELECT o.id INTO v_existing FROM public.orders o WHERE o.tenant_id = v_tenant.id AND o.idempotency_key = p_idempotency_key;
        IF v_existing IS NOT NULL THEN
            IF NOT EXISTS (SELECT 1 FROM public.orders o JOIN public.customers c ON c.id = o.customer_id
                           WHERE o.id = v_existing AND c.user_id = v_user_id) THEN
                RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave de idempotência já utilizada.';
            END IF;
            RETURN public._checkout_order_summary(v_existing, true);
        END IF;
    END IF;
    -- Serializa compras promocionais do mesmo cliente nesta loja (limite por cliente)
    PERFORM pg_advisory_xact_lock(hashtextextended('promo:' || v_tenant.id::text || ':' || v_user_id::text, 0));

    -- Cadeia + locks (cards -> offers -> products)
    SELECT * INTO v_terms FROM public._resolve_promotional_terms(v_tenant.id, p_campaign_id, p_card_id, p_offer_id, p_quantity, true);
    IF v_terms.r_fulfillment <> 'BOTH' AND v_terms.r_fulfillment <> p_fulfillment_type THEN
        RAISE EXCEPTION 'PROMO_FULFILLMENT: esta promoção só vale para %.', v_terms.r_fulfillment;
    END IF;
    IF v_terms.r_max_qty IS NOT NULL AND p_quantity > v_terms.r_max_qty THEN
        RAISE EXCEPTION 'PROMO_QTY_EXCEEDED: máximo de % unidade(s) por pedido.', v_terms.r_max_qty;
    END IF;
    IF v_terms.r_stock IS NOT NULL AND v_terms.r_stock < p_quantity THEN
        RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
            v_terms.r_name, v_terms.r_stock, p_quantity;
    END IF;

    v_subtotal := round(v_terms.r_unit_price * p_quantity, 2);
    IF NOT v_terms.r_is_promotional THEN
        v_base := v_subtotal;
    END IF;
    IF v_tenant.min_order_value > 0 AND v_subtotal < v_tenant.min_order_value THEN
        RAISE EXCEPTION 'MIN_ORDER_NOT_MET: valor mínimo do pedido é R$ % (subtotal R$ %).', v_tenant.min_order_value, v_subtotal;
    END IF;
    IF p_fulfillment_type = 'DELIVERY' THEN
        -- 1700: taxa fixa da plataforma; cliente paga a parte dele (3,50). Frete grátis da loja = cliente 0.
        v_delivery_fee := public._delivery_fee_customer_part(v_tenant.delivery_fee);
        IF v_tenant.free_delivery_threshold IS NOT NULL AND v_subtotal >= v_tenant.free_delivery_threshold THEN
            v_delivery_fee := 0;
        END IF;
    END IF;

    -- Cupom (depois dos produtos na ordem de locks). Com preço promocional: recusado (decisão 8).
    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        IF v_terms.r_is_promotional THEN
            RAISE EXCEPTION 'COUPON_NOT_APPLICABLE_PROMO: %', public._coupon_message('COUPON_NOT_APPLICABLE_PROMO');
        END IF;
    END IF;

    -- Cliente (lock por último)
    SELECT id INTO v_customer_id FROM public.customers WHERE tenant_id = v_tenant.id AND user_id = v_user_id FOR UPDATE;

    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(v_tenant.id, p_coupon_code, v_customer_id, v_base, false);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;

    -- Limite por cliente: soma das quantidades em pedidos VÁLIDOS anteriores + esta compra
    IF v_terms.r_limit_per_customer IS NOT NULL THEN
        SELECT COALESCE(sum(oi.quantity), 0) INTO v_used
        FROM public.order_items oi JOIN public.orders o ON o.id = oi.order_id
        WHERE o.tenant_id = v_tenant.id AND o.customer_id = v_customer_id AND v_customer_id IS NOT NULL
          AND o.status <> 'CANCELLED' AND o.payment_status <> 'REFUNDED'
          AND ((v_terms.r_limit_scope = 'OFFER' AND oi.offer_id = v_terms.r_offer_id AND oi.item_kind = 'OFFER')
            OR (v_terms.r_limit_scope = 'CARD' AND oi.card_id = v_terms.r_card_id AND oi.item_kind IN ('CUSTOM','CARD_PRODUCT')));
        IF v_used + p_quantity > v_terms.r_limit_per_customer THEN
            RAISE EXCEPTION 'PROMO_CUSTOMER_LIMIT: limite por cliente desta promoção atingido.';
        END IF;
    END IF;

    v_total := v_subtotal - v_discount + v_delivery_fee;

    PERFORM set_config('app.internal_customer_update', 'true', true);
    IF v_customer_id IS NULL THEN
        INSERT INTO public.customers (tenant_id, user_id, name, phone, email, origin, total_orders, ltv_amount,
                                      first_order_date, last_order_date)
        VALUES (v_tenant.id, v_user_id, btrim(p_customer_name), v_phone, v_email, 'direct', 1, v_total, CURRENT_DATE, CURRENT_DATE)
        RETURNING id INTO v_customer_id;
    ELSE
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total, last_order_date = CURRENT_DATE,
            name = COALESCE(NULLIF(btrim(p_customer_name), ''), name), phone = v_phone, email = COALESCE(v_email, email),
            updated_at = now()
        WHERE id = v_customer_id AND user_id = v_user_id;
    END IF;
    PERFORM set_config('app.internal_customer_update', 'false', true);

    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code,
                               campaign_id, card_id, offer_id, attribution_source, awaiting_online_payment)
    VALUES (v_tenant.id, v_customer_id, btrim(p_customer_name), v_phone, v_email, v_address, p_address_details,
            v_subtotal, v_delivery_fee, v_discount, v_total, p_payment_method,
            CASE WHEN p_payment_method = 'PIX' THEN 'PENDING' ELSE 'PAYMENT_ON_DELIVERY' END,
            p_fulfillment_type, 'PENDING', NULLIF(btrim(COALESCE(p_notes, '')), ''), 'storefront_promo',
            v_tenant.default_prep_time_minutes, p_idempotency_key, v_coupon_id, v_coupon_code,
            v_terms.r_campaign_id, v_terms.r_card_id, v_terms.r_offer_id,
            CASE WHEN v_terms.r_card_id IS NOT NULL THEN 'CARD' ELSE 'OFFER' END, coalesce(p_online_payment,false) OR p_payment_method='PIX')
    RETURNING id INTO v_order_id;

    PERFORM public._insert_order_lines(v_order_id, v_tenant.id,
        jsonb_build_array(jsonb_build_object('product_id', v_terms.r_product_id, 'quantity', p_quantity, 'notes', NULL,
            'name', v_terms.r_name, 'unit', v_terms.r_unit, 'unit_price', v_terms.r_unit_price,
            'original_price', v_terms.r_original_price, 'is_promotional', v_terms.r_is_promotional,
            'item_kind', v_terms.r_item_kind, 'offer_id', v_terms.r_offer_id, 'card_id', v_terms.r_card_id)),
        v_discount, v_base, 'Sistema (checkout promocional)');

    -- Contadores promocionais com guarda de limite (UPDATE ... WHERE times_used + q <= limite)
    PERFORM public._promo_counter_adjust(v_order_id, 1);
    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(v_tenant.id, v_coupon_id, v_order_id, v_customer_id, v_discount, 'ONLINE', NULL);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'PENDING', 'Pedido promocional confirmado pelo checkout online', 'Checkout Público');
    PERFORM public._record_server_campaign_event(v_order_id, 'PURCHASE');

    v_result := public._checkout_order_summary(v_order_id, false);
    RETURN v_result || jsonb_build_object('promotion', jsonb_build_object(
        'campaign_id', v_terms.r_campaign_id, 'card_id', v_terms.r_card_id, 'offer_id', v_terms.r_offer_id,
        'item_kind', v_terms.r_item_kind));
END;
$function$

===== [C] public._stock_order_reservation_lifecycle()   md5(first 8)=5846a4d5  =====
CREATE OR REPLACE FUNCTION public._stock_order_reservation_lifecycle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_item record;
    v_product public.products%ROWTYPE;
    v_reservation public.stock_reservations%ROWTYPE;
    v_location uuid;
    v_actor text;
    v_restore numeric(14,3);
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status = 'CONFIRMED' AND OLD.status = 'PENDING' THEN
        v_location := public._stock_default_location(NEW.tenant_id);
        SELECT COALESCE(NULLIF(name, ''), email, 'Equipe') INTO v_actor
        FROM public.users WHERE id = auth.uid();
        FOR v_item IN SELECT oi.id, oi.product_id, oi.quantity, p.name, p.stock_unit
            FROM public.order_items oi
            JOIN public.products p ON p.id = oi.product_id AND p.tenant_id = NEW.tenant_id
            WHERE oi.order_id = NEW.id
            ORDER BY oi.product_id
        LOOP
            IF EXISTS (SELECT 1 FROM public.stock_reservations
                       WHERE order_item_id = v_item.id AND status = 'ACTIVE') THEN
                CONTINUE;
            END IF;
            SELECT * INTO v_product FROM public.products
            WHERE id = v_item.product_id AND tenant_id = NEW.tenant_id FOR UPDATE;
            IF v_product.stock_quantity < v_item.quantity THEN
                RAISE EXCEPTION 'OUT_OF_STOCK: produto "%"; disponível %, solicitado %',
                    v_product.name, v_product.stock_quantity, v_item.quantity;
            END IF;
            UPDATE public.products
            SET stock_quantity = stock_quantity - v_item.quantity, updated_at = now()
            WHERE id = v_item.product_id AND tenant_id = NEW.tenant_id;
            INSERT INTO public.inventory_movements
                (tenant_id, product_id, product_name, quantity, type, reference_id, order_id, reason,
                 previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id)
            VALUES (NEW.tenant_id, v_item.product_id, v_product.name, -v_item.quantity,
                    'RESERVATION', NEW.id::text, NEW.id, 'Reserva atômica na aceitação do pedido',
                    v_product.stock_quantity, v_product.stock_quantity - v_item.quantity,
                    COALESCE(v_actor, 'Sistema'), v_location, v_product.stock_unit, auth.uid());
            INSERT INTO public.stock_reservations
                (tenant_id, order_id, order_item_id, product_id, location_id, quantity, unit, status, closed_at)
            VALUES (NEW.tenant_id, NEW.id, v_item.id, v_item.product_id, v_location,
                    v_item.quantity, v_product.stock_unit, 'ACTIVE', NULL)
            ON CONFLICT (order_item_id) DO UPDATE
                SET status = 'ACTIVE', quantity = EXCLUDED.quantity, closed_at = NULL,
                    location_id = EXCLUDED.location_id, created_at = now()
                WHERE public.stock_reservations.status = 'RELEASED';
        END LOOP;
    ELSIF NEW.status IS DISTINCT FROM OLD.status AND NEW.status = 'CANCELLED' THEN
        FOR v_reservation IN SELECT * FROM public.stock_reservations
            WHERE tenant_id = NEW.tenant_id AND order_id = NEW.id AND status = 'ACTIVE'
            FOR UPDATE
        LOOP
            SELECT * INTO v_product FROM public.products
            WHERE id = v_reservation.product_id AND tenant_id = NEW.tenant_id FOR UPDATE;
            v_restore := CASE WHEN EXISTS (
                SELECT 1 FROM public.inventory_movements e
                WHERE e.tenant_id = NEW.tenant_id AND e.reference_id = NEW.id::text
                  AND e.type = 'ESTORNO' AND e.created_at < v_reservation.created_at
            ) THEN v_reservation.quantity ELSE 0 END;
            IF v_restore > 0 THEN
                UPDATE public.products SET stock_quantity = stock_quantity + v_restore, updated_at = now()
                WHERE id = v_reservation.product_id AND tenant_id = NEW.tenant_id;
            END IF;
            INSERT INTO public.inventory_movements
                (tenant_id, product_id, product_name, quantity, type, reference_id, order_id, reason,
                 previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id)
            VALUES (NEW.tenant_id, v_reservation.product_id, v_product.name, v_restore,
                    'CANCEL_RELEASE', NEW.id::text, NEW.id, 'Reserva liberada pelo cancelamento do pedido',
                    v_product.stock_quantity, v_product.stock_quantity + v_restore, 'Sistema',
                    v_reservation.location_id, v_reservation.unit, auth.uid());
            UPDATE public.stock_reservations SET status = 'RELEASED', closed_at = now()
            WHERE id = v_reservation.id;
        END LOOP;
    ELSIF NEW.status IS DISTINCT FROM OLD.status AND NEW.status = 'DELIVERED' THEN
        FOR v_reservation IN SELECT * FROM public.stock_reservations
            WHERE tenant_id = NEW.tenant_id AND order_id = NEW.id AND status = 'ACTIVE'
            FOR UPDATE
        LOOP
            SELECT * INTO v_product FROM public.products
            WHERE id = v_reservation.product_id AND tenant_id = NEW.tenant_id;
            INSERT INTO public.inventory_movements
                (tenant_id, product_id, product_name, quantity, type, reference_id, order_id, reason,
                 previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id)
            VALUES (NEW.tenant_id, v_reservation.product_id, v_product.name, 0,
                    'SALE', NEW.id::text, NEW.id, 'Reserva convertida em venda na conclusão do pedido',
                    v_product.stock_quantity, v_product.stock_quantity, 'Sistema',
                    v_reservation.location_id, v_reservation.unit, auth.uid());
            UPDATE public.stock_reservations SET status = 'CONVERTED', closed_at = now()
            WHERE id = v_reservation.id;
        END LOOP;
    END IF;
    RETURN NEW;
END
$function$

===== [C] public._carousel_order_guard()   md5(first 8)=82ed606e  =====
CREATE OR REPLACE FUNCTION public._carousel_order_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE tenant uuid;
BEGIN
 SELECT tenant_id INTO tenant FROM public.orders WHERE id=NEW.order_id;
 IF EXISTS(SELECT 1 FROM public.products WHERE id=NEW.product_id AND tenant_id=tenant AND carousel_only)
 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(COALESCE(NULLIF(current_setting('app.carousel_plan',true),'')::jsonb,'[]')) x
 WHERE (x->>'product')::uuid=NEW.product_id) THEN RAISE EXCEPTION 'CAMPAIGN_SOURCE_REQUIRED'; END IF;
 RETURN NEW;
END $function$

===== END OF PROMPT =====
