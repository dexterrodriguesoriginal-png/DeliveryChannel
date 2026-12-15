-- E28 (Produtos e Estoque): definições vivas lidas do STAGING (xpplivujnumamospioto) e PRODUÇÃO (qjmhlbipmwobnuctzpft) em 14/12/2026, após E6..E23 + E26 + E27 no staging.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=AUSENTE = chega com o pacote E6..E27. prod=MESMO = md5 igual. prod=DIFERENTE = existe com outro texto.
-- A E28 NÃO deve alterar nenhuma função/view/tabela/policy/constraint existente (só CRIAR report_stock, report_stock_detail, stock_low_summary e objetos novos). Se achar que precisa alterar, PARE e explique no PR.
-- Se mesmo assim houver patch: guarda por md5 normalizado + texto original exato (com \r) em private.pdv_e28_restore + rollback byte-idêntico + PGlite LF e CRLF.
-- NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen').
-- Permissões vivas: view_reports = OWNER e MANAGER; manage_inventory = OWNER, MANAGER e OPERATOR (ver _store_role_defaults); _stock_staff = manage_inventory; _stock_manager = manage_inventory + papel OWNER/MANAGER.
-- PRODUÇÃO ainda não tem E6..E27 (ordem do pacote: E6 -> E9 -> E10 -> E16 -> E17 -> E15 -> E18 -> E21 -> E22 -> E23 -> E26 -> E27 -> E28). Produção: última migração 20261208000900. Staging: última 20261222000100 (E27).
-- Fuso do banco: UTC nos dois ambientes; agrupar/datar com AT TIME ZONE 'America/Sao_Paulo' explicitamente.
--
-- ATENÇÃO — fonte do saldo: public.stock_location_balances (VIEW, por produto × local; definição abaixo). O resumo atual do estoque (stock_dashboard) usa:
--   OUT_OF_STOCK = available_quantity <= 0; BELOW_MINIMUM = available_quantity <= min_stock; inventoryValue = sum(greatest(physical_quantity,0) * coalesce(cost_price,0));
--   só produtos is_active; loja com tenants.category = 'SALAO_BARBEARIA' considera só stock_is_resale. O relatório DEVE bater com stock_dashboard(...)->'summary' (activeSkus, criticalStock, inventoryValue) — prove no PGlite.
-- ATENÇÃO — livro: public.inventory_movements é só-anexar (trigger _stock_reject_movement_mutation bloqueia UPDATE/DELETE; _stock_prepare_movement prepara/assina o movimento — LEIA antes de somar).
--   Tipos vivos (constraint inventory_movements_type_check): ENTRADA, SAIDA, VENDA, ESTORNO, AJUSTE, PERDA, OPENING_BALANCE, RECEIPT, RESERVATION, SALE, CONSUMPTION, CANCEL_RELEASE,
--   CUSTOMER_RETURN, LOSS, DAMAGE, EXPIRY, COUNT_ADJUSTMENT, TRANSFER_IN, TRANSFER_OUT, WEIGHT_CORRECTION (tipos antigos em pt e novos em inglês CONVIVEM — mapeie os dois).
--   Sinal real por tipo nos dados (min..max de sign(quantity)): staging {"VENDA":"-1..-1","ENTRADA":"1..1","ESTORNO":"1..1","OPENING_BALANCE":"0..1"}; produção {"SALE":"0..0","VENDA":"-1..-1","ESTORNO":"1..1","CANCEL_RELEASE":"0..0","OPENING_BALANCE":"1..1"}.
--   Em produção SALE e CANCEL_RELEASE aparecem com quantidade 0 (fluxo de reserva: RESERVATION/SALE/CANCEL_RELEASE mexem em reservado, não no físico — confira em _stock_prepare_movement/_stock_order_reservation_lifecycle).
--   "Movimentos batem com o livro": para cada produto, soma das quantidades físicas do período = variação do saldo físico no período.
-- ATENÇÃO — custo: products.cost_price (custo atual, numeric(10,2)); product_cost_history existe nos dois ambientes; order_items.unit_cost só no staging (E6) — custo da época é da E29, NÃO use aqui.
-- ATENÇÃO — sino do painel: public.owner_notifications tem CHECK de kind fechado E uma policy RESTRICTIVE online_payment_gate que só mostra kind='DRIVER_JOIN_REQUEST' ou ref_id que é um pedido.
--   Uma notificação de estoque com ref_id = produto ficaria INVISÍVEL e exigiria alterar constraint + policy vivas. Por isso a E28 NÃO grava em owner_notifications: o sino consulta uma RPC nova (stock_low_summary).
-- ATENÇÃO — PDV: o catálogo do PDV v2 lê public.products direto (src/pdv/sale/pdvCatalogApi.ts, select explícito de colunas); stock_quantity/min_stock ainda não vêm no select.
-- ATENÇÃO — produtos: min_stock numeric(14,3) DEFAULT 5 é o mínimo vigente; min_stock_alert integer é LEGADO (não use). stock_unit (un/kg/g/l/ml) e sold_by_weight definem a unidade/casas.
-- public.tenants (só colunas; category = segmento da loja): id uuid NOT NULL; slug character varying(64) NOT NULL; name character varying(255) NOT NULL; legal_name character varying(255); document character varying(32) NOT NULL; phone character varying(32) NOT NULL; email character varying(255) NOT NULL; category character varying(64) NOT NULL; status character varying(32) NOT NULL; plan_tier character varying(32) NOT NULL; created_at timestamp with time zone NOT NULL; updated_at timestamp with time zone NOT NULL; business_type text; channel_theme_default boolean NOT NULL
--
-- === DADOS REAIS ===
-- staging: {"lots":0,"active":35,"products":64,"locations":2,"notif_kinds":null,"cost_history":72,"balances_rows":64,"last_migration":"20261222000100","movements_by_type":{"VENDA":122,"ENTRADA":1,"ESTORNO":11,"OPENING_BALANCE":64},"tenant_categories":{"ADEGA":2},"movement_sign_by_type":{"VENDA":"-1..-1","ENTRADA":"1..1","ESTORNO":"1..1","OPENING_BALANCE":"0..1"},"active_below_min_products":8}
-- produção: {"lots":0,"active":330,"products":330,"locations":38,"notif_kinds":{"ORDER_NEW":24,"TABLE_MOVED":2,"TAB_REOPENED":1},"cost_history":330,"balances_rows":330,"last_migration":"20261208000900","movements_by_type":{"SALE":19,"VENDA":73,"ESTORNO":26,"CANCEL_RELEASE":26,"OPENING_BALANCE":322},"tenant_categories":{"BAR":2,"ADEGA":23,"OUTRO":1,"MERCADO":6,"RESTAURANTE":1,"CONVENIENCIA":5},"movement_sign_by_type":{"SALE":"0..0","VENDA":"-1..-1","ESTORNO":"1..1","CANCEL_RELEASE":"0..0","OPENING_BALANCE":"1..1"},"active_below_min_products":8}
--
-- === FUNÇÕES (só leitura/reuso; NÃO alterar) ===
-- public.stock_dashboard(uuid)  md5=7934459efcdb1309203b8b44a4194158  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._stock_manager(uuid)  md5=e59447eb9816cd01736e7c226f3e53b2  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_staff(uuid)  md5=08aab3fc8163cdf0eebbec328b4a8662  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public.has_tenant_scoped_role(uuid,text[])  md5=15c4e1ca78a5ee394deaaddf4fc8bbd6  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- public._store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=DIFERENTE (md5 prod=a86ebfbcb10dad04fa2f8994fe8c058d)  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_prepare_movement()  md5=ce960015ebd73251867a1d2af3c5f681  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_reject_movement_mutation()  md5=1d3aeb0f2a1d8c51189992aaa966d4f9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_open_product_balance()  md5=08195387b268d051f9e0780f03c12528  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_product_defaults()  md5=312a38b5f65c4a695f321841e817dee8  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_reserve_legacy_sale()  md5=c48aee3f71688edd577007b99cd635c2  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_default_location(uuid)  md5=d10a91e88faa124ebe67ed99bc69ea0a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._stock_order_reservation_lifecycle()  md5=5d72f5424ff4d9cccd98036c8541f816  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._pdv_record_product_cost()  md5=a1f17bc89e40fc72316a98a785e14d5d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._demo_pack_product_opening_balance()  md5=d87e80bce6833796d8ccef72076e187b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._pdv_sync_barcode_key()  md5=eff119e8a2f7a2e5076d52db7684b6e9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public.stock_record_movement(uuid,uuid,uuid,text,numeric,text,text,text,uuid,numeric)  md5=400d6ee86baefd0d5723b80be6fd9f0d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.stock_update_product_settings(uuid,uuid,text,numeric,numeric,boolean,boolean)  md5=1ee1580da79019bc07032d8607b35676  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.adjust_inventory(uuid,integer,character varying,text,character varying)  md5=9060e456dfa0929674ed791a231abb8e  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._pr_b_staff(uuid,text[])  md5=f92b5d53c2ae9fb8db5e068cdb33dbc8  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._pr_b_notify()  md5=32dbcc27cf30050803fe791e0310df1a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public.report_sales(uuid,timestamptz,timestamptz,jsonb)  md5=74d6cf019b9b9267f227128503757683  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.report_commission(uuid,timestamptz,timestamptz,jsonb)  md5=9a38eaf3ccb603396ac0e49b41e5cbcc  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._pdv_operator_name(uuid,uuid)  md5=e003aac862fa1da5c876d2d517e1886b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
--
-- === TABELAS / VIEWS (colunas, constraints, índices, policies, triggers, acl) ===
--
-- public.products  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; category_id uuid; name character varying(255) NOT NULL; description text; image_url text NOT NULL; price numeric(10,2) NOT NULL; promotional_price numeric(10,2); cost_price numeric(10,2); sku character varying(64); unit character varying(16) NOT NULL DEFAULT 'un'::character varying; stock_quantity numeric(14,3) NOT NULL DEFAULT 0; min_stock_alert integer DEFAULT 5; is_active boolean NOT NULL DEFAULT true; is_featured boolean NOT NULL DEFAULT false; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); is_demo boolean NOT NULL DEFAULT false; stock_unit character varying(2) NOT NULL DEFAULT 'un'::character varying; min_stock numeric(14,3) NOT NULL DEFAULT 5; safety_stock numeric(14,3) NOT NULL DEFAULT 0; track_lots boolean NOT NULL DEFAULT false; stock_is_resale boolean NOT NULL DEFAULT false; carousel_only boolean NOT NULL DEFAULT false; sold_by_weight boolean NOT NULL DEFAULT false; scale_plu text; barcode text
--   constraints: products_barcode_check: CHECK (((barcode <> ''::text) AND (barcode = btrim(barcode)))) | products_category_id_fkey: FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL | products_cost_price_check: CHECK ((cost_price >= (0)::numeric)) | products_min_stock_check: CHECK ((min_stock >= (0)::numeric)) | products_pdv_plu_check: CHECK (((scale_plu IS NULL) OR sold_by_weight)) | products_pdv_unit_check: CHECK ((((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying])::text[])) OR ((NOT sold_by_weight) AND (scale_plu IS NULL) AND (barcode IS NULL)))) | products_pdv_weight_check: CHECK (((NOT sold_by_weight) OR ((unit)::text = ANY ((ARRAY['kg'::character varying, 'g'::character varying])::text[])))) | products_pkey: PRIMARY KEY (id) | products_price_check: CHECK ((price >= (0)::numeric)) | products_promotional_price_check: CHECK ((promotional_price >= (0)::numeric)) | products_safety_stock_check: CHECK ((safety_stock >= (0)::numeric)) | products_scale_plu_check: CHECK ((scale_plu ~ '^[0-9]{4,6}$'::text)) | products_stock_quantity_check: CHECK (((stock_quantity)::numeric >= (0)::numeric)) | products_stock_unit_check: CHECK (((stock_unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[]))) | products_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | products_tenant_id_id_key: UNIQUE (tenant_id, id) | products_tenant_id_id_stock_key: UNIQUE (tenant_id, id)
--   índices: CREATE INDEX idx_products_category ON public.products USING btree (category_id) | CREATE INDEX idx_products_demo ON public.products USING btree (tenant_id, is_demo) | CREATE INDEX idx_products_tenant ON public.products USING btree (tenant_id, is_active) | CREATE UNIQUE INDEX products_pkey ON public.products USING btree (id) | CREATE UNIQUE INDEX products_tenant_id_id_key ON public.products USING btree (tenant_id, id) | CREATE UNIQUE INDEX products_tenant_id_id_stock_key ON public.products USING btree (tenant_id, id) | CREATE UNIQUE INDEX products_tenant_id_id_uidx ON public.products USING btree (tenant_id, id) | CREATE UNIQUE INDEX products_tenant_scale_plu_key ON public.products USING btree (tenant_id, scale_plu) WHERE (scale_plu IS NOT NULL)
--   policies: carousel_product_anon [ALL anon] USING (NOT carousel_only) CHECK - | carousel_product_manager [ALL authenticated] USING ((NOT carousel_only) OR is_tenant_owner_or_manager(tenant_id)) CHECK ((NOT carousel_only) OR is_tenant_owner_or_manager(tenant_id)) | entrega1_catalog_delete [DELETE authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK - | entrega1_catalog_insert [INSERT authenticated] USING - CHECK has_store_permission(tenant_id, 'manage_catalog'::text) | entrega1_products_permission [UPDATE authenticated] USING (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) CHECK (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) | entrega1_products_write [UPDATE authenticated] USING (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) CHECK (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) | products_admin_manage [ALL public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK - | products_staff_select [SELECT public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text])) CHECK - | products_waiter_select [SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text]) CHECK -
--   triggers: CREATE TRIGGER pdv_product_cost_insert AFTER INSERT ON public.products FOR EACH ROW WHEN ((new.cost_price IS NOT NULL)) EXECUTE FUNCTION _pdv_record_product_cost() | CREATE TRIGGER pdv_product_cost_update AFTER UPDATE ON public.products FOR EACH ROW WHEN ((old.cost_price IS DISTINCT FROM new.cost_price)) EXECUTE FUNCTION _pdv_record_product_cost() | CREATE TRIGGER pdv_product_main_barcode_key AFTER INSERT OR DELETE OR UPDATE OF barcode, tenant_id ON public.products FOR EACH ROW EXECUTE FUNCTION _pdv_sync_barcode_key('barcode') | CREATE TRIGGER stock_product_defaults BEFORE INSERT OR UPDATE OF unit, min_stock_alert ON public.products FOR EACH ROW EXECUTE FUNCTION _stock_product_defaults() | CREATE TRIGGER stock_product_opening_balance AFTER INSERT ON public.products FOR EACH ROW EXECUTE FUNCTION _demo_pack_product_opening_balance()
--   PRODUÇÃO: cons DIFERENTE em produção: products_barcode_check: CHECK (((barcode <> ''::text) AND (barcode = btrim(barcode)))) | products_category_id_fkey: FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL | products_cost_price_check: CHECK ((cost_price >= (0)::numeric)) | products_min_stock_check: CHECK ((min_stock >= (0)::numeric)) | products_pdv_plu_check: CHECK (((scale_plu IS NULL) OR sold_by_weight)) | products_pdv_unit_check: CHECK ((((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying])::text[])) OR ((NOT sold_by_weight) AND (scale_plu IS NULL) AND (barcode IS NULL)))) | products_pdv_weight_check: CHECK (((NOT sold_by_weight) OR ((unit)::text = ANY ((ARRAY['kg'::character varying, 'g'::character varying])::text[])))) | products_pkey: PRIMARY KEY (id) | products_price_check: CHECK ((price >= (0)::numeric)) | products_promotional_price_check: CHECK ((promotional_price >= (0)::numeric)) | products_safety_stock_check: CHECK ((safety_stock >= (0)::numeric)) | products_scale_plu_check: CHECK ((scale_plu ~ '^[0-9]{4,6}$'::text)) | products_stock_quantity_check: CHECK ((stock_quantity >= (0)::numeric)) | products_stock_unit_check: CHECK (((stock_unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[]))) | products_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | products_tenant_id_id_key: UNIQUE (tenant_id, id) | products_tenant_id_id_stock_key: UNIQUE (tenant_id, id)
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres,anon=r/postgres}
--
-- public.categories  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; name character varying(128) NOT NULL; description text; image_url text; display_order integer NOT NULL DEFAULT 0; is_active boolean NOT NULL DEFAULT true; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); is_demo boolean NOT NULL DEFAULT false; station text; color text
--   constraints: categories_pkey: PRIMARY KEY (id) | categories_station_check: CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text])))) | categories_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX categories_pkey ON public.categories USING btree (id) | CREATE INDEX idx_categories_demo ON public.categories USING btree (tenant_id, is_demo) | CREATE INDEX idx_categories_tenant ON public.categories USING btree (tenant_id, is_active)
--   policies: categories_admin_manage [ALL public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK - | categories_staff_select [SELECT public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text])) CHECK - | categories_waiter_select [SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text]) CHECK - | entrega1_categories_delete [DELETE authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK - | entrega1_categories_insert [INSERT authenticated] USING - CHECK has_store_permission(tenant_id, 'manage_catalog'::text) | entrega1_categories_permission [UPDATE authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK has_store_permission(tenant_id, 'manage_catalog'::text)
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres,anon=r/postgres}
--
-- public.inventory_movements  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; type character varying(32) NOT NULL; reference_id character varying(64); reason text NOT NULL; previous_stock numeric(14,3) NOT NULL; new_stock numeric(14,3) NOT NULL; created_by_name character varying(255) NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now(); location_id uuid; unit character varying(2) NOT NULL DEFAULT 'un'::character varying; actor_user_id uuid; supplier_reference text; lot_id uuid; order_id uuid
--   constraints: inventory_movements_location_fk: FOREIGN KEY (tenant_id, location_id) REFERENCES stock_locations(tenant_id, id) ON DELETE RESTRICT | inventory_movements_lot_fk: FOREIGN KEY (tenant_id, lot_id) REFERENCES stock_lots(tenant_id, id) ON DELETE RESTRICT | inventory_movements_pkey: PRIMARY KEY (id) | inventory_movements_product_id_fkey: FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE | inventory_movements_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | inventory_movements_type_check: CHECK (((type)::text = ANY ((ARRAY['ENTRADA'::character varying, 'SAIDA'::character varying, 'VENDA'::character varying, 'ESTORNO'::character varying, 'AJUSTE'::character varying, 'PERDA'::character varying, 'OPENING_BALANCE'::character varying, 'RECEIPT'::character varying, 'RESERVATION'::character varying, 'SALE'::character varying, 'CONSUMPTION'::character varying, 'CANCEL_RELEASE'::character varying, 'CUSTOMER_RETURN'::character varying, 'LOSS'::character varying, 'DAMAGE'::character varying, 'EXPIRY'::character varying, 'COUNT_ADJUSTMENT'::character varying, 'TRANSFER_IN'::character varying, 'TRANSFER_OUT'::character varying, 'WEIGHT_CORRECTION'::character varying])::text[]))) | inventory_movements_unit_check: CHECK (((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[])))
--   índices: CREATE INDEX idx_inventory_movements_product ON public.inventory_movements USING btree (tenant_id, product_id, created_at DESC) | CREATE INDEX inventory_movements_location_time_idx ON public.inventory_movements USING btree (tenant_id, location_id, created_at DESC) | CREATE INDEX inventory_movements_lot_idx ON public.inventory_movements USING btree (tenant_id, lot_id) WHERE (lot_id IS NOT NULL) | CREATE INDEX inventory_movements_order_idx ON public.inventory_movements USING btree (tenant_id, order_id) WHERE (order_id IS NOT NULL) | CREATE UNIQUE INDEX inventory_movements_pkey ON public.inventory_movements USING btree (id)
--   policies: inventory_movements_cashier_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK - | inventory_movements_staff_select [SELECT public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text])) CHECK - | online_payment_gate [SELECT authenticated] USING ((order_id IS NULL) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = inventory_movements.order_id)))) CHECK -
--   triggers: CREATE TRIGGER stock_movement_append_only BEFORE DELETE OR UPDATE ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_reject_movement_mutation() | CREATE TRIGGER stock_movement_prepare BEFORE INSERT ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_prepare_movement() | CREATE TRIGGER stock_reserve_legacy_sale AFTER INSERT ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_reserve_legacy_sale()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_locations  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; name character varying(120) NOT NULL; is_default boolean NOT NULL DEFAULT false; active boolean NOT NULL DEFAULT true; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: stock_locations_pkey: PRIMARY KEY (id) | stock_locations_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | stock_locations_tenant_id_id_key: UNIQUE (tenant_id, id) | stock_locations_tenant_name_key: UNIQUE (tenant_id, name)
--   índices: CREATE UNIQUE INDEX stock_locations_one_default_per_tenant ON public.stock_locations USING btree (tenant_id) WHERE is_default | CREATE UNIQUE INDEX stock_locations_pkey ON public.stock_locations USING btree (id) | CREATE UNIQUE INDEX stock_locations_tenant_id_id_key ON public.stock_locations USING btree (tenant_id, id) | CREATE UNIQUE INDEX stock_locations_tenant_name_key ON public.stock_locations USING btree (tenant_id, name)
--   policies: stock_locations_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_location_balances (VIEW)  rls=false  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: tenant_id uuid; location_id uuid; product_id uuid; product_name character varying(255); unit character varying(2); legacy_total numeric(14,3); ledger_quantity numeric(14,3); reserved_quantity numeric(14,3); blocked_quantity numeric(14,3); physical_quantity numeric(14,3); available_quantity numeric(14,3); min_stock numeric(14,3); safety_stock numeric(14,3); track_lots boolean; stock_is_resale boolean; is_active boolean; cost_price numeric(10,2)
--   constraints: -
--   índices: -
--   policies: -
--   triggers: -
--   definição:  SELECT l.tenant_id, l.id AS location_id, p.id AS product_id, p.name AS product_name, p.stock_unit AS unit, p.stock_quantity AS legacy_total, (COALESCE(( SELECT sum(m.quantity) AS sum FROM inventory_movements m WHERE ((m.tenant_id = p.tenant_id) AND (m.product_id = p.id) AND (m.location_id = l.id) AND (m.created_at >= l.created_at))), (0)::numeric))::numeric(14,3) AS ledger_quantity, (COALESCE(( SELECT sum(r.quantity) AS sum FROM stock_reservations r WHERE ((r.tenant_id = p.tenant_id) AND (r.product_id = p.id) AND (r.location_id = l.id) AND ((r.status)::text = 'ACTIVE'::text))), (0)::numeric))::numeric(14,3) AS reserved_quantity, (COALESCE(( SELECT sum(b.quantity) AS sum FROM stock_blocks b WHERE ((b.tenant_id = p.tenant_id) AND (b.product_id = p.id) AND (b.location_id = l.id) AND ((b.status)::text = 'ACTIVE'::text))), (0)::numeric))::numeric(14,3) AS blocked_quantity, ((COALESCE(( SELECT sum(m.quantity) AS sum FROM inventory_movements m WHERE ((m.tenant_id = p.tenant_id) AND (m.product_id = p.id) AND (m.location_id = l.id) AND (m.created_at >= l.created_at))), (0)::numeric) + COALESCE(( SELECT sum(r.quantity) AS sum FROM stock_reservations r WHERE ((r.tenant_id = p.tenant_id) AND (r.product_id = p.id) AND (r.location_id = l.id) AND ((r.status)::text = 'ACTIVE'::text))), (0)::numeric)))::numeric(14,3) AS physical_quantity, ((COALESCE(( SELECT sum(m.quantity) AS sum FROM inventory_movements m WHERE ((m.tenant_id = p.tenant_id) AND (m.product_id = p.id) AND (m.location_id = l.id) AND (m.created_at >= l.created_at))), (0)::numeric) - COALESCE(( SELECT sum(b.quantity) AS sum FROM stock_blocks b WHERE ((b.tenant_id = p.tenant_id) AND (b.product_id = p.id) AND (b.location_id = l.id) AND ((b.status)::text = 'ACTIVE'::text))), (0)::numeric)))::numeric(14,3) AS available_quantity, p.min_stock, p.safety_stock, p.track_lots, p.stock_is_resale, p.is_active, p.cost_price FROM (stock_locations l JOIN products p ON ((p.tenant_id = l.tenant_id))) WHERE l.active;
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_lots  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; lot_code character varying(100) NOT NULL; expires_on date; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: stock_lots_pkey: PRIMARY KEY (id) | stock_lots_product_code_key: UNIQUE (tenant_id, product_id, lot_code) | stock_lots_product_fk: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE RESTRICT | stock_lots_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | stock_lots_tenant_id_id_key: UNIQUE (tenant_id, id)
--   índices: CREATE UNIQUE INDEX stock_lots_pkey ON public.stock_lots USING btree (id) | CREATE UNIQUE INDEX stock_lots_product_code_key ON public.stock_lots USING btree (tenant_id, product_id, lot_code) | CREATE UNIQUE INDEX stock_lots_tenant_id_id_key ON public.stock_lots USING btree (tenant_id, id)
--   policies: stock_lots_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_blocks  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; location_id uuid NOT NULL; quantity numeric(14,3) NOT NULL; reason text NOT NULL; status character varying(8) NOT NULL DEFAULT 'ACTIVE'::character varying; created_by uuid NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now(); released_at timestamp with time zone
--   constraints: stock_blocks_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) | stock_blocks_location_fk: FOREIGN KEY (tenant_id, location_id) REFERENCES stock_locations(tenant_id, id) ON DELETE RESTRICT | stock_blocks_pkey: PRIMARY KEY (id) | stock_blocks_product_fk: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE RESTRICT | stock_blocks_quantity_check: CHECK ((quantity > (0)::numeric)) | stock_blocks_reason_check: CHECK ((length(btrim(reason)) > 0)) | stock_blocks_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'RELEASED'::character varying])::text[]))) | stock_blocks_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE INDEX stock_blocks_active_idx ON public.stock_blocks USING btree (tenant_id, product_id, location_id) WHERE ((status)::text = 'ACTIVE'::text) | CREATE UNIQUE INDEX stock_blocks_pkey ON public.stock_blocks USING btree (id)
--   policies: stock_blocks_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_reservations  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; order_id uuid NOT NULL; order_item_id uuid NOT NULL; product_id uuid NOT NULL; location_id uuid NOT NULL; quantity numeric(14,3) NOT NULL; unit character varying(2) NOT NULL; status character varying(12) NOT NULL DEFAULT 'ACTIVE'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); closed_at timestamp with time zone
--   constraints: stock_reservations_item_fk: FOREIGN KEY (order_item_id) REFERENCES order_items(id) ON DELETE CASCADE | stock_reservations_location_fk: FOREIGN KEY (tenant_id, location_id) REFERENCES stock_locations(tenant_id, id) ON DELETE RESTRICT | stock_reservations_order_fk: FOREIGN KEY (tenant_id, order_id) REFERENCES orders(tenant_id, id) ON DELETE CASCADE | stock_reservations_order_item_id_key: UNIQUE (order_item_id) | stock_reservations_pkey: PRIMARY KEY (id) | stock_reservations_product_fk: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE RESTRICT | stock_reservations_quantity_check: CHECK ((quantity > (0)::numeric)) | stock_reservations_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'RELEASED'::character varying, 'CONVERTED'::character varying])::text[]))) | stock_reservations_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | stock_reservations_unit_check: CHECK (((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[])))
--   índices: CREATE INDEX stock_reservations_active_product_idx ON public.stock_reservations USING btree (tenant_id, product_id, location_id) WHERE ((status)::text = 'ACTIVE'::text) | CREATE UNIQUE INDEX stock_reservations_order_item_id_key ON public.stock_reservations USING btree (order_item_id) | CREATE UNIQUE INDEX stock_reservations_pkey ON public.stock_reservations USING btree (id)
--   policies: online_payment_gate [SELECT authenticated] USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = stock_reservations.order_id))) CHECK - | stock_reservations_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_incoming  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; quantity numeric(14,3) NOT NULL; unit character varying(2) NOT NULL; unit_cost numeric(10,2) NOT NULL; supplier_reference text NOT NULL; expected_at date; status character varying(12) NOT NULL DEFAULT 'CONFIRMED'::character varying; created_by uuid NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now(); received_at timestamp with time zone
--   constraints: stock_incoming_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) | stock_incoming_pkey: PRIMARY KEY (id) | stock_incoming_product_fk: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE RESTRICT | stock_incoming_quantity_check: CHECK ((quantity > (0)::numeric)) | stock_incoming_status_check: CHECK (((status)::text = ANY ((ARRAY['CONFIRMED'::character varying, 'RECEIVED'::character varying, 'CANCELLED'::character varying])::text[]))) | stock_incoming_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | stock_incoming_unit_check: CHECK (((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[]))) | stock_incoming_unit_cost_check: CHECK ((unit_cost >= (0)::numeric))
--   índices: CREATE INDEX stock_incoming_confirmed_idx ON public.stock_incoming USING btree (tenant_id, product_id) WHERE ((status)::text = 'CONFIRMED'::text) | CREATE UNIQUE INDEX stock_incoming_pkey ON public.stock_incoming USING btree (id)
--   policies: stock_incoming_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_counts  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; location_id uuid NOT NULL; status character varying(12) NOT NULL DEFAULT 'PENDING'::character varying; submitted_by uuid NOT NULL; approved_by uuid; submitted_at timestamp with time zone NOT NULL DEFAULT now(); approved_at timestamp with time zone
--   constraints: stock_counts_approved_by_fkey: FOREIGN KEY (approved_by) REFERENCES users(id) | stock_counts_location_fk: FOREIGN KEY (tenant_id, location_id) REFERENCES stock_locations(tenant_id, id) ON DELETE RESTRICT | stock_counts_pkey: PRIMARY KEY (id) | stock_counts_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'APPROVED'::character varying, 'REJECTED'::character varying])::text[]))) | stock_counts_submitted_by_fkey: FOREIGN KEY (submitted_by) REFERENCES users(id) | stock_counts_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX stock_counts_pkey ON public.stock_counts USING btree (id)
--   policies: stock_counts_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.stock_count_items  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; count_id uuid NOT NULL; product_id uuid NOT NULL; expected_quantity numeric(14,3) NOT NULL; counted_quantity numeric(14,3) NOT NULL; unit character varying(2) NOT NULL
--   constraints: stock_count_items_count_id_fkey: FOREIGN KEY (count_id) REFERENCES stock_counts(id) ON DELETE CASCADE | stock_count_items_count_product_key: UNIQUE (count_id, product_id) | stock_count_items_counted_quantity_check: CHECK ((counted_quantity >= (0)::numeric)) | stock_count_items_pkey: PRIMARY KEY (id) | stock_count_items_product_fk: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE RESTRICT | stock_count_items_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | stock_count_items_unit_check: CHECK (((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[])))
--   índices: CREATE UNIQUE INDEX stock_count_items_count_product_key ON public.stock_count_items USING btree (count_id, product_id) | CREATE UNIQUE INDEX stock_count_items_pkey ON public.stock_count_items USING btree (id)
--   policies: stock_count_items_tenant_select [SELECT public] USING has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.owner_notifications  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; kind text NOT NULL; ref_id uuid NOT NULL; title text NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now(); read_at timestamp with time zone
--   constraints: owner_notifications_kind_check: CHECK ((kind = ANY (ARRAY['ORDER_NEW'::text, 'DRIVER_JOIN_REQUEST'::text, 'ORDER_MESSAGE'::text, 'TAB_REOPENED'::text, 'ORDER_DELIVERY_DISPUTE'::text, 'TABLE_MOVED'::text]))) | owner_notifications_pkey: PRIMARY KEY (id) | owner_notifications_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX owner_notifications_pkey ON public.owner_notifications USING btree (id) | CREATE INDEX owner_notifications_tenant_id_created_at_idx ON public.owner_notifications USING btree (tenant_id, created_at DESC)
--   policies: online_payment_gate [SELECT authenticated] USING ((kind = 'DRIVER_JOIN_REQUEST'::text) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = owner_notifications.ref_id)))) CHECK - | owner_notifications_select [SELECT authenticated] USING _pr_b_staff(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]) CHECK - | owner_notifications_update [UPDATE authenticated] USING _pr_b_staff(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]) CHECK _pr_b_staff(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.product_cost_history  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; cost numeric(14,4); effective_from timestamp with time zone NOT NULL DEFAULT clock_timestamp(); source text NOT NULL; created_by uuid
--   constraints: product_cost_history_cost_check: CHECK ((cost >= (0)::numeric)) | product_cost_history_pkey: PRIMARY KEY (id) | product_cost_history_tenant_id_product_id_fkey: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE CASCADE
--   índices: CREATE INDEX product_cost_history_lookup_idx ON public.product_cost_history USING btree (tenant_id, product_id, effective_from DESC) | CREATE UNIQUE INDEX product_cost_history_one_backfill ON public.product_cost_history USING btree (tenant_id, product_id) WHERE (source = 'backfill'::text) | CREATE UNIQUE INDEX product_cost_history_pkey ON public.product_cost_history USING btree (id)
--   policies: product_cost_history_finance_read [SELECT authenticated] USING has_store_permission(tenant_id, 'view_finances'::text) CHECK -
--   triggers: -
--
-- public.product_barcodes  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; code text NOT NULL; kind text NOT NULL DEFAULT 'OTHER'::text; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: product_barcodes_code_check: CHECK (((code <> ''::text) AND (code = btrim(code)))) | product_barcodes_pkey: PRIMARY KEY (id) | product_barcodes_tenant_id_code_key: UNIQUE (tenant_id, code) | product_barcodes_tenant_id_product_id_fkey: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX product_barcodes_pkey ON public.product_barcodes USING btree (id) | CREATE INDEX product_barcodes_product_idx ON public.product_barcodes USING btree (tenant_id, product_id) | CREATE UNIQUE INDEX product_barcodes_tenant_id_code_key ON public.product_barcodes USING btree (tenant_id, code)
--   policies: product_barcodes_staff_read [SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text]) CHECK - | product_barcodes_staff_write [ALL authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK has_store_permission(tenant_id, 'manage_catalog'::text)
--   triggers: CREATE TRIGGER pdv_product_extra_barcode_key AFTER INSERT OR DELETE OR UPDATE OF code, tenant_id ON public.product_barcodes FOR EACH ROW EXECUTE FUNCTION _pdv_sync_barcode_key('code')
--
-- public.order_items  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; unit_price numeric(10,2) NOT NULL; total_price numeric(10,2) NOT NULL; notes text; unit character varying(16) NOT NULL DEFAULT 'un'::character varying; original_unit_price numeric(10,2); discount_amount numeric(10,2) NOT NULL DEFAULT 0; item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying; offer_id uuid; card_id uuid; station text; fired_at timestamp with time zone; unit_cost numeric(12,4)
--   constraints: order_items_card_id_fkey: FOREIGN KEY (card_id) REFERENCES campaign_cards(id) ON DELETE SET NULL | order_items_custom_product: CHECK ((((item_kind)::text = 'CUSTOM'::text) = (product_id IS NULL))) | order_items_discount_amount_check: CHECK ((discount_amount >= (0)::numeric)) | order_items_item_kind_check: CHECK (((item_kind)::text = ANY ((ARRAY['PRODUCT'::character varying, 'OFFER'::character varying, 'CARD_PRODUCT'::character varying, 'CUSTOM'::character varying])::text[]))) | order_items_offer_id_fkey: FOREIGN KEY (offer_id) REFERENCES offers(id) ON DELETE SET NULL | order_items_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE | order_items_pkey: PRIMARY KEY (id) | order_items_product_id_fkey: FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT | order_items_quantity_check: CHECK ((quantity > (0)::numeric)) | order_items_station_check: CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text])))) | order_items_total_price_check: CHECK ((total_price >= (0)::numeric)) | order_items_unit_price_check: CHECK ((unit_price >= (0)::numeric))
--   índices: CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id) | CREATE INDEX menu_best_sellers_items_idx ON public.order_items USING btree (order_id, product_id) INCLUDE (quantity) | CREATE UNIQUE INDEX order_items_pkey ON public.order_items USING btree (id)
--   policies: online_payment_gate [SELECT authenticated] USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = order_items.order_id))) CHECK - | order_items_customer_select [SELECT public] USING (EXISTS ( SELECT 1
   FROM (orders o
     JOIN customers c ON ((c.id = o.customer_id)))
  WHERE ((o.id = order_items.order_id) AND (c.user_id = auth.uid()) AND (c.tenant_id = o.tenant_id)))) CHECK - | order_items_staff_select [SELECT public] USING (is_ceo(auth.uid()) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND (has_tenant_role(auth.uid(), o.tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text]) OR ((o.driver_id = auth.uid()) AND has_tenant_role(auth.uid(), o.tenant_id, ARRAY['DRIVER'::text]))))))) CHECK - | order_items_waiter_select [SELECT authenticated] USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND ((o.fulfillment_type)::text = 'DINE_IN'::text) AND has_tenant_scoped_role(o.tenant_id, ARRAY['WAITER'::text])))) CHECK -
--   triggers: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | CREATE TRIGGER pdv_sale_cost BEFORE INSERT ON public.order_items FOR EACH ROW WHEN ((new.product_id IS NOT NULL)) EXECUTE FUNCTION _pdv_sale_cost() | CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO: cols DIFERENTE em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; unit_price numeric(10,2) NOT NULL; total_price numeric(10,2) NOT NULL; notes text; unit character varying(16) NOT NULL DEFAULT 'un'::character varying; original_unit_price numeric(10,2); discount_amount numeric(10,2) NOT NULL DEFAULT 0; item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying; offer_id uuid; card_id uuid; station text; fired_at timestamp with time zone
--   PRODUÇÃO: trg DIFERENTE em produção: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=r/postgres,service_role=arwdDxtm/postgres}
--
-- public.tenant_users  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); user_id uuid NOT NULL; tenant_id uuid; role_id character varying(32) NOT NULL; status character varying(32) NOT NULL DEFAULT 'ACTIVE'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tenant_users_pkey: PRIMARY KEY (id) | tenant_users_role_id_fkey: FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE RESTRICT | tenant_users_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'INVITED'::character varying, 'PENDING'::character varying, 'INACTIVE'::character varying])::text[]))) | tenant_users_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tenant_users_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE | tenant_users_user_id_tenant_id_key: UNIQUE (user_id, tenant_id)
--   índices: CREATE INDEX idx_tenant_users_tenant ON public.tenant_users USING btree (tenant_id) | CREATE INDEX idx_tenant_users_user ON public.tenant_users USING btree (user_id) | CREATE UNIQUE INDEX tenant_users_pkey ON public.tenant_users USING btree (id) | CREATE UNIQUE INDEX tenant_users_user_id_tenant_id_key ON public.tenant_users USING btree (user_id, tenant_id) | CREATE UNIQUE INDEX uq_tenant_users_global_user ON public.tenant_users USING btree (user_id) WHERE (tenant_id IS NULL)
--   policies: entrega1_members_read [SELECT authenticated] USING ((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text)) CHECK - | tenant_users_select_scope [SELECT public] USING ((user_id = auth.uid()) OR is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK -
--   triggers: CREATE TRIGGER garcom_v3_membership_revoked AFTER UPDATE OF role_id, status ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION _garcom_v3_membership_revoked() | CREATE TRIGGER trg_driver_locations_clear_link AFTER DELETE OR UPDATE OF status, role_id, tenant_id, user_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_driver_locations_clear_on_link() | CREATE TRIGGER trg_tenant_users_no_driver_staff BEFORE INSERT OR UPDATE OF user_id, tenant_id, role_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_tenant_users_no_driver_staff()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- policies owner_notifications: online_payment_gate é RESTRICTIVE; owner_notifications_select/update são PERMISSIVE.
--
-- === DEFINIÇÕES COMPLETAS (staging) ===

-- public.stock_dashboard(uuid)
CREATE OR REPLACE FUNCTION public.stock_dashboard(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_rows jsonb;
    v_alerts jsonb;
    v_locations jsonb;
    v_summary jsonb;
    v_category text;
BEGIN
    IF NOT public._stock_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'STOCK_FORBIDDEN' USING ERRCODE = '42501';
    END IF;
    SELECT category INTO v_category FROM public.tenants WHERE id = p_tenant_id;
    SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.product_name), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT b.product_id, b.product_name, b.location_id, l.name AS location_name,
               p.sku, p.image_url, p.price,
               b.unit, b.physical_quantity, b.reserved_quantity,
               b.blocked_quantity, b.available_quantity, b.min_stock, b.safety_stock,
               b.track_lots, b.stock_is_resale, b.is_active, b.cost_price,
               COALESCE((SELECT sum(i.quantity) FROM public.stock_incoming i
                         WHERE i.tenant_id = b.tenant_id AND i.product_id = b.product_id
                           AND i.status = 'CONFIRMED'), 0)::numeric(14,3) AS incoming_quantity,
               CASE WHEN b.available_quantity <= 0 THEN 'OUT_OF_STOCK'
                    WHEN b.available_quantity <= b.min_stock THEN 'BELOW_MINIMUM'
                    ELSE 'OK' END AS stock_status
        FROM public.stock_location_balances b
        JOIN public.stock_locations l ON l.id = b.location_id AND l.tenant_id = b.tenant_id
        JOIN public.products p ON p.id = b.product_id AND p.tenant_id = b.tenant_id
        WHERE b.tenant_id = p_tenant_id
          AND b.is_active
          AND (v_category <> 'SALAO_BARBEARIA' OR b.stock_is_resale)
    ) x;
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'productId', b.product_id,
        'productName', b.product_name,
        'locationId', b.location_id,
        'cause', CASE WHEN b.available_quantity <= 0 THEN 'OUT_OF_STOCK' ELSE 'BELOW_MINIMUM' END,
        'suggestedAction', CASE WHEN b.available_quantity <= 0 THEN 'Registrar recebimento ou revisar pedido de compra.'
                                ELSE 'Repor até o estoque mínimo configurado.' END,
        'available', b.available_quantity,
        'minimum', b.min_stock
    ) ORDER BY b.available_quantity), '[]'::jsonb)
    INTO v_alerts
    FROM public.stock_location_balances b
    WHERE b.tenant_id = p_tenant_id AND b.is_active
      AND (v_category <> 'SALAO_BARBEARIA' OR b.stock_is_resale)
      AND b.available_quantity <= b.min_stock;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'isDefault', is_default)
                              ORDER BY is_default DESC, name), '[]'::jsonb)
    INTO v_locations FROM public.stock_locations
    WHERE tenant_id = p_tenant_id AND active;
    SELECT jsonb_build_object(
        'activeSkus', count(DISTINCT product_id) FILTER (WHERE is_active),
        'criticalStock', count(*) FILTER (WHERE is_active AND available_quantity <= min_stock),
        'inventoryValue', COALESCE(sum(GREATEST(physical_quantity, 0) * COALESCE(cost_price, 0)), 0),
        'alertCount', count(*) FILTER (WHERE is_active AND available_quantity <= min_stock)
    ) INTO v_summary
    FROM public.stock_location_balances
    WHERE tenant_id = p_tenant_id
      AND (v_category <> 'SALAO_BARBEARIA' OR stock_is_resale);
    RETURN jsonb_build_object('products', v_rows, 'alerts', v_alerts,
                              'locations', v_locations, 'summary', v_summary);
END
$function$

;

-- public._stock_manager(uuid)
CREATE OR REPLACE FUNCTION public._stock_manager(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public.has_store_permission(p_tenant_id,'manage_inventory') AND public.has_tenant_scoped_role(p_tenant_id,ARRAY['OWNER','MANAGER']); $function$

;

-- public._stock_staff(uuid)
CREATE OR REPLACE FUNCTION public._stock_staff(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public.has_store_permission(p_tenant_id,'manage_inventory'); $function$

;

-- public.has_tenant_scoped_role(uuid,text[])
CREATE OR REPLACE FUNCTION public.has_tenant_scoped_role(p_tenant_id uuid, p_roles text[])
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT auth.uid() IS NOT NULL AND EXISTS (
        SELECT 1
        FROM public.tenant_users tu
        JOIN public.tenants t ON t.id = tu.tenant_id
        WHERE tu.user_id = auth.uid()
          AND tu.tenant_id = p_tenant_id
          AND tu.role_id = ANY (p_roles)
          AND tu.status = 'ACTIVE'
          AND t.status = 'ACTIVE'
    );
$function$

;

-- public.has_store_permission(uuid,text)
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$

;

-- public._store_user_permission(uuid,uuid,text)
CREATE OR REPLACE FUNCTION public._store_user_permission(p_user uuid, p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id=tu.tenant_id
 WHERE tu.user_id=p_user AND tu.tenant_id=p_tenant AND tu.status='ACTIVE' AND t.status='ACTIVE'
 AND p_perm=ANY(public._store_role_defaults('OWNER'))
 AND (tu.role_id='OWNER' OR (p_perm NOT IN('view_finances','manage_subscription')
 AND (tu.role_id<>'KITCHEN' OR (p_perm='manage_kitchen' AND public._store_tool_enabled(p_tenant,'kitchen')))
 AND (tu.role_id<>'WAITER' OR p_perm IN('waiter','manage_tables'))
 AND (tu.role_id<>'DRIVER' OR p_perm IN('view_assigned_orders','deliver_orders'))
 AND (tu.role_id<>'WAITER' OR public._store_tool_enabled(p_tenant,'waiter'))
 AND (p_perm<>'manage_kitchen' OR public._store_tool_enabled(p_tenant,'kitchen'))
 AND (p_perm<>'waiter' OR public._store_tool_enabled(p_tenant,'waiter'))
 AND COALESCE((SELECT rp.enabled FROM public.store_role_permissions rp WHERE rp.tenant_id=p_tenant AND rp.role=tu.role_id AND rp.permission=p_perm),p_perm=ANY(public._store_role_defaults(tu.role_id))))));
$function$

;

-- public._store_role_defaults(text)
CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT CASE p_role
 WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers','pdv_reconcile','pdv_return']
 WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers','pdv_reconcile','pdv_return']
 WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables','pdv_sell','pdv_discount','pdv_cash_movement','pdv_close_register']
 WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
 WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
 WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
 WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
 WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
$function$

;

-- public._stock_prepare_movement()
CREATE OR REPLACE FUNCTION public._stock_prepare_movement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_product public.products%ROWTYPE;
BEGIN
    SELECT * INTO v_product FROM public.products
    WHERE id = NEW.product_id AND tenant_id = NEW.tenant_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'STOCK_PRODUCT_NOT_FOUND';
    END IF;
    NEW.location_id := COALESCE(NEW.location_id, public._stock_default_location(NEW.tenant_id));
    NEW.unit := COALESCE(NULLIF(NEW.unit, 'un'), v_product.stock_unit);
    NEW.actor_user_id := COALESCE(NEW.actor_user_id, auth.uid());
    IF NEW.order_id IS NULL AND NEW.type IN ('VENDA', 'ESTORNO', 'SALE', 'CANCEL_RELEASE') THEN
        SELECT o.id INTO NEW.order_id FROM public.orders o
        WHERE o.tenant_id = NEW.tenant_id AND o.id::text = NEW.reference_id;
    END IF;
    IF NEW.type IN ('LOSS', 'DAMAGE', 'EXPIRY', 'PERDA') AND length(btrim(COALESCE(NEW.reason, ''))) = 0 THEN
        RAISE EXCEPTION 'STOCK_REASON_REQUIRED';
    END IF;
    IF v_product.track_lots AND NEW.type IN ('RECEIPT', 'LOSS', 'DAMAGE', 'EXPIRY', 'PERDA')
       AND NEW.lot_id IS NULL THEN
        RAISE EXCEPTION 'STOCK_LOT_REQUIRED';
    END IF;
    IF NEW.location_id IS NULL THEN
        RAISE EXCEPTION 'STOCK_DEFAULT_LOCATION_NOT_FOUND';
    END IF;
    RETURN NEW;
END
$function$

;

-- public._stock_reject_movement_mutation()
CREATE OR REPLACE FUNCTION public._stock_reject_movement_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    RAISE EXCEPTION 'STOCK_LEDGER_APPEND_ONLY: corrections require a reversal movement';
END
$function$

;

-- public._stock_open_product_balance()
CREATE OR REPLACE FUNCTION public._stock_open_product_balance()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    INSERT INTO public.inventory_movements
        (tenant_id, product_id, product_name, quantity, type, reason, previous_stock, new_stock,
         created_by_name, location_id, unit, actor_user_id)
    VALUES (NEW.tenant_id, NEW.id, NEW.name, NEW.stock_quantity, 'OPENING_BALANCE',
            'Saldo inicial do produto', NEW.stock_quantity, NEW.stock_quantity,
            'Cadastro de produto', public._stock_default_location(NEW.tenant_id), NEW.stock_unit, auth.uid());
    RETURN NEW;
END
$function$

;

-- public._stock_product_defaults()
CREATE OR REPLACE FUNCTION public._stock_product_defaults()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    IF TG_OP = 'INSERT' AND lower(NEW.unit) IN ('un', 'kg', 'g', 'l', 'ml')
       AND NEW.stock_unit = 'un' THEN
        NEW.stock_unit := lower(NEW.unit);
    END IF;
    IF TG_OP = 'INSERT' THEN
        NEW.min_stock := GREATEST(COALESCE(NEW.min_stock_alert, 5), 0);
    ELSIF NEW.min_stock_alert IS DISTINCT FROM OLD.min_stock_alert
          AND NEW.min_stock IS NOT DISTINCT FROM OLD.min_stock THEN
        NEW.min_stock := GREATEST(COALESCE(NEW.min_stock_alert, 5), 0);
    END IF;
    RETURN NEW;
END
$function$

;

-- public._stock_reserve_legacy_sale()
CREATE OR REPLACE FUNCTION public._stock_reserve_legacy_sale()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_order_id uuid;
    v_order_status text;
    v_default_location uuid;
BEGIN
    IF NEW.type NOT IN ('VENDA', 'SALE') THEN
        RETURN NEW;
    END IF;
    BEGIN
        v_order_id := COALESCE(NEW.order_id, NULLIF(NEW.reference_id, '')::uuid);
    EXCEPTION WHEN invalid_text_representation THEN
        RETURN NEW;
    END;
    SELECT status INTO v_order_status FROM public.orders
    WHERE id = v_order_id AND tenant_id = NEW.tenant_id;
    IF v_order_status IS NULL OR v_order_status IN ('DELIVERED', 'CANCELLED') THEN
        RETURN NEW;
    END IF;
    v_default_location := COALESCE(NEW.location_id, public._stock_default_location(NEW.tenant_id));
    INSERT INTO public.stock_reservations
        (tenant_id, order_id, order_item_id, product_id, location_id, quantity, unit)
    SELECT NEW.tenant_id, v_order_id, oi.id, oi.product_id, v_default_location, oi.quantity, p.stock_unit
    FROM public.order_items oi
    JOIN public.products p ON p.id = oi.product_id AND p.tenant_id = NEW.tenant_id
    WHERE oi.order_id = v_order_id AND oi.product_id = NEW.product_id
    ON CONFLICT (order_item_id) DO NOTHING;
    RETURN NEW;
END
$function$

;

-- public._stock_default_location(uuid)
CREATE OR REPLACE FUNCTION public._stock_default_location(p_tenant_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT id FROM public.stock_locations
    WHERE tenant_id = p_tenant_id AND is_default AND active
    LIMIT 1
$function$

;

-- public._stock_order_reservation_lifecycle()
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
                    v_product.name, v_product.stock_quantity, trim_scale(v_item.quantity);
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

;

-- public._pdv_record_product_cost()
CREATE OR REPLACE FUNCTION public._pdv_record_product_cost()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    INSERT INTO public.product_cost_history (tenant_id, product_id, cost, source, created_by)
    VALUES (NEW.tenant_id, NEW.id, NEW.cost_price, lower(TG_OP), auth.uid());
    RETURN NULL;
END;
$function$

;

-- public._demo_pack_product_opening_balance()
CREATE OR REPLACE FUNCTION public._demo_pack_product_opening_balance()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    IF NEW.is_demo AND NEW.stock_quantity = 0 AND EXISTS (
        SELECT 1 FROM public.demo_pack_onboardings d
        WHERE d.tenant_id = NEW.tenant_id AND d.seeded_at IS NULL
    ) THEN
        RETURN NEW;
    END IF;
    -- Mesmo lançamento da função stock original, que permanece intocada.
    INSERT INTO public.inventory_movements
        (tenant_id, product_id, product_name, quantity, type, reason, previous_stock, new_stock,
         created_by_name, location_id, unit, actor_user_id)
    VALUES (NEW.tenant_id, NEW.id, NEW.name, NEW.stock_quantity, 'OPENING_BALANCE',
            'Saldo inicial do produto', NEW.stock_quantity, NEW.stock_quantity,
            'Cadastro de produto', public._stock_default_location(NEW.tenant_id), NEW.stock_unit, auth.uid());
    RETURN NEW;
END;
$function$

;

-- public._pdv_sync_barcode_key()
CREATE OR REPLACE FUNCTION public._pdv_sync_barcode_key()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    old_code text;
    new_code text;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        old_code := to_jsonb(OLD)->>TG_ARGV[0];
    END IF;
    IF TG_OP <> 'DELETE' THEN
        new_code := to_jsonb(NEW)->>TG_ARGV[0];
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.tenant_id = NEW.tenant_id AND old_code IS NOT DISTINCT FROM new_code THEN
        RETURN NULL;
    END IF;
    IF old_code IS NOT NULL THEN
        DELETE FROM public.pdv_product_barcode_keys WHERE tenant_id = OLD.tenant_id AND code = old_code;
    END IF;
    IF new_code IS NOT NULL THEN
        INSERT INTO public.pdv_product_barcode_keys (tenant_id, code) VALUES (NEW.tenant_id, new_code);
    END IF;
    RETURN NULL;
END;
$function$

;

-- public.stock_record_movement(uuid,uuid,uuid,text,numeric,text,text,text,uuid,numeric)
CREATE OR REPLACE FUNCTION public.stock_record_movement(p_tenant_id uuid, p_product_id uuid, p_location_id uuid, p_type text, p_quantity numeric, p_reason text, p_supplier_reference text DEFAULT NULL::text, p_lot_code text DEFAULT NULL::text, p_order_id uuid DEFAULT NULL::uuid, p_unit_cost numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_product public.products%ROWTYPE;
    v_location uuid;
    v_lot uuid;
    v_delta numeric(14,3);
    v_previous numeric(14,3);
    v_next numeric(14,3);
    v_movement_type text;
    v_actor text;
    v_movement_id uuid;
BEGIN
    IF NOT public._stock_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'STOCK_FORBIDDEN' USING ERRCODE = '42501';
    END IF;
    IF p_quantity IS NULL OR p_quantity <= 0 OR p_quantity > 99999999999.999 THEN
        RAISE EXCEPTION 'STOCK_INVALID_QUANTITY';
    END IF;
    IF p_type IN ('LOSS','DAMAGE','EXPIRY','CONSUMPTION','WEIGHT_CORRECTION') AND length(btrim(COALESCE(p_reason,''))) = 0 THEN
        RAISE EXCEPTION 'STOCK_REASON_REQUIRED';
    END IF;
    SELECT * INTO v_product FROM public.products
    WHERE id = p_product_id AND tenant_id = p_tenant_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'STOCK_PRODUCT_NOT_FOUND'; END IF;
    IF (SELECT category = 'SALAO_BARBEARIA' FROM public.tenants WHERE id = p_tenant_id)
       AND NOT v_product.stock_is_resale THEN
        RAISE EXCEPTION 'STOCK_RESALE_ONLY';
    END IF;
    v_location := COALESCE(p_location_id, public._stock_default_location(p_tenant_id));
    IF NOT EXISTS (SELECT 1 FROM public.stock_locations
                   WHERE id = v_location AND tenant_id = p_tenant_id AND active) THEN
        RAISE EXCEPTION 'STOCK_LOCATION_NOT_FOUND';
    END IF;
    IF v_product.track_lots AND p_type IN ('RECEIPT','LOSS','DAMAGE','EXPIRY') AND p_lot_code IS NULL THEN
        RAISE EXCEPTION 'STOCK_LOT_REQUIRED';
    END IF;
    IF p_lot_code IS NOT NULL THEN
        INSERT INTO public.stock_lots (tenant_id, product_id, lot_code)
        VALUES (p_tenant_id, p_product_id, p_lot_code)
        ON CONFLICT (tenant_id, product_id, lot_code) DO NOTHING;
        SELECT id INTO v_lot FROM public.stock_lots
        WHERE tenant_id = p_tenant_id AND product_id = p_product_id AND lot_code = p_lot_code;
    END IF;
    v_delta := CASE WHEN p_type IN ('LOSS','DAMAGE','EXPIRY','CONSUMPTION')
                    THEN -p_quantity ELSE p_quantity END;
    v_previous := v_product.stock_quantity;
    IF v_previous + v_delta < 0 THEN RAISE EXCEPTION 'STOCK_INSUFFICIENT'; END IF;
    UPDATE public.products
    SET stock_quantity = v_previous + v_delta,
        cost_price = CASE
            WHEN p_type = 'RECEIPT' AND p_unit_cost IS NOT NULL THEN
                CASE WHEN v_previous + v_delta = 0 THEN p_unit_cost
                     ELSE round(((v_previous * COALESCE(v_product.cost_price, p_unit_cost))
                                 + (p_quantity * p_unit_cost)) / (v_previous + v_delta), 2)
                END
            ELSE cost_price
        END,
        updated_at = now()
    WHERE id = p_product_id AND tenant_id = p_tenant_id;
    v_movement_type := CASE p_type
        WHEN 'RECEIPT' THEN 'RECEIPT'
        WHEN 'LOSS' THEN 'LOSS'
        WHEN 'DAMAGE' THEN 'DAMAGE'
        WHEN 'EXPIRY' THEN 'EXPIRY'
        WHEN 'CONSUMPTION' THEN 'CONSUMPTION'
        WHEN 'CUSTOMER_RETURN' THEN 'CUSTOMER_RETURN'
        WHEN 'WEIGHT_CORRECTION' THEN 'WEIGHT_CORRECTION'
        ELSE NULL
    END;
    IF v_movement_type IS NULL THEN RAISE EXCEPTION 'STOCK_INVALID_MOVEMENT'; END IF;
    SELECT COALESCE(NULLIF(name, ''), email, 'Equipe') INTO v_actor
    FROM public.users WHERE id = auth.uid();
    INSERT INTO public.inventory_movements
        (tenant_id, product_id, product_name, quantity, type, reference_id, reason,
         previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id,
         supplier_reference, lot_id, order_id)
    VALUES (p_tenant_id, p_product_id, v_product.name, v_delta, v_movement_type,
            COALESCE(p_order_id::text, p_supplier_reference), COALESCE(NULLIF(btrim(p_reason), ''), p_type),
            v_previous, v_previous + v_delta, COALESCE(v_actor, 'Equipe'), v_location,
            v_product.stock_unit, auth.uid(), p_supplier_reference, v_lot, p_order_id)
    RETURNING id INTO v_movement_id;
    RETURN jsonb_build_object('id', v_movement_id, 'previous', v_previous, 'current', v_previous + v_delta);
END
$function$

;

-- public.stock_update_product_settings(uuid,uuid,text,numeric,numeric,boolean,boolean)
CREATE OR REPLACE FUNCTION public.stock_update_product_settings(p_tenant_id uuid, p_product_id uuid, p_stock_unit text, p_min_stock numeric, p_safety_stock numeric, p_track_lots boolean, p_is_resale boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_product public.products%ROWTYPE;
BEGIN
    IF NOT public._stock_manager(p_tenant_id) THEN
        RAISE EXCEPTION 'STOCK_FORBIDDEN' USING ERRCODE = '42501';
    END IF;
    IF p_stock_unit NOT IN ('un','kg','g','l','ml') OR p_min_stock < 0 OR p_safety_stock < 0 THEN
        RAISE EXCEPTION 'STOCK_SETTINGS_INVALID';
    END IF;
    IF (SELECT category = 'SALAO_BARBEARIA' FROM public.tenants WHERE id = p_tenant_id)
       AND p_track_lots THEN
        RAISE EXCEPTION 'STOCK_LOTS_NOT_SUPPORTED';
    END IF;
    SELECT * INTO v_product FROM public.products
    WHERE id = p_product_id AND tenant_id = p_tenant_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'STOCK_PRODUCT_NOT_FOUND'; END IF;
    IF p_stock_unit <> v_product.stock_unit AND v_product.stock_quantity <> 0 THEN
        RAISE EXCEPTION 'STOCK_UNIT_CHANGE_REQUIRES_ZERO_BALANCE';
    END IF;
    UPDATE public.products SET stock_unit = p_stock_unit, min_stock = p_min_stock,
        safety_stock = p_safety_stock, track_lots = p_track_lots, stock_is_resale = p_is_resale,
        updated_at = now()
    WHERE id = p_product_id AND tenant_id = p_tenant_id;
END
$function$

;

-- public.adjust_inventory(uuid,integer,character varying,text,character varying)
CREATE OR REPLACE FUNCTION public.adjust_inventory(p_product_id uuid, p_quantity integer, p_type character varying, p_reason text, p_reference_id character varying DEFAULT NULL::character varying)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_user_name VARCHAR(255);
    v_prod RECORD;
    v_tenant_id UUID;
    v_prev_stock numeric(14,3);
    v_new_stock numeric(14,3);
    v_allowed_types VARCHAR[] := ARRAY['ENTRADA', 'SAIDA', 'AJUSTE', 'PERDA', 'ESTORNO'];
    v_movement_id UUID;
BEGIN
    -- 1. Validar autenticação
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Acesso não autenticado.';
    END IF;

    -- 2. Validar tipo de movimentação
    IF NOT (p_type = ANY(v_allowed_types)) THEN
        RAISE EXCEPTION 'Tipo de movimentação "%" inválido.', p_type;
    END IF;

    IF p_quantity = 0 THEN
        RAISE EXCEPTION 'A quantidade informada não pode ser zero.';
    END IF;

    IF p_reason IS NULL OR trim(p_reason) = '' THEN
        RAISE EXCEPTION 'O motivo do ajuste de estoque é obrigatório.';
    END IF;

    -- 3. Obter e bloquear a linha do produto
    SELECT id, tenant_id, name, stock_quantity INTO v_prod
    FROM public.products
    WHERE id = p_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Produto não encontrado.';
    END IF;

    v_tenant_id := v_prod.tenant_id;

    -- 4. Validar se o usuário autenticado possui permissão de gestão de estoque no tenant
    IF NOT public.has_store_permission(v_tenant_id,'manage_inventory') THEN
        RAISE EXCEPTION 'Permissão negada: o usuário não possui autorização para gerenciar estoque neste estabelecimento.';
    END IF;

    -- Obter nome do usuário autenticado
    SELECT name INTO v_user_name FROM public.users WHERE id = v_user_id;
    v_user_name := COALESCE(v_user_name, 'Operador');

    -- 5. Calcular estoque de forma segura e consistente
    v_prev_stock := v_prod.stock_quantity;
    v_new_stock := v_prev_stock + p_quantity;

    IF v_new_stock < 0 THEN
        RAISE EXCEPTION 'Operação não permitida: estoque final resultante não pode ser negativo (Estoque atual: %, Ajuste: %).',
            v_prev_stock, p_quantity;
    END IF;

    -- 6. Atualizar estoque no produto
    UPDATE public.products
    SET stock_quantity = v_new_stock,
        updated_at = NOW()
    WHERE id = p_product_id;

    -- 7. Inserir movimento no Kardex oficial
    INSERT INTO public.inventory_movements (
        tenant_id,
        product_id,
        product_name,
        quantity,
        type,
        reference_id,
        reason,
        previous_stock,
        new_stock,
        created_by_name,
        created_at
    ) VALUES (
        v_tenant_id,
        p_product_id,
        v_prod.name,
        p_quantity,
        p_type,
        p_reference_id,
        p_reason,
        v_prev_stock,
        v_new_stock,
        v_user_name,
        NOW()
    ) RETURNING id INTO v_movement_id;

    -- 8. Gerar registro forense de auditoria
    PERFORM public.log_audit_event(
        'INVENTORY_ADJUSTMENT',
        'products',
        'Ajuste manual de estoque (' || p_type || ') de ' || p_quantity::text || ' unidades para o produto "' || v_prod.name || '". Motivo: ' || p_reason,
        p_product_id::text,
        v_prev_stock::text,
        v_new_stock::text,
        v_tenant_id
    );

    RETURN jsonb_build_object(
        'movementId', v_movement_id,
        'productId', p_product_id,
        'previousStock', v_prev_stock,
        'newStock', v_new_stock
    );
END;
$function$

;

-- public._pr_b_staff(uuid,text[])
CREATE OR REPLACE FUNCTION public._pr_b_staff(p_tenant uuid, p_roles text[])
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT auth.uid() IS NOT NULL AND EXISTS (
 SELECT 1 FROM public.tenant_users u JOIN public.tenants t ON t.id=u.tenant_id
 WHERE u.tenant_id=p_tenant AND u.user_id=auth.uid() AND u.status='ACTIVE'
 AND u.role_id=ANY(p_roles) AND t.status='ACTIVE');
$function$

;

-- public._pr_b_notify()
CREATE OR REPLACE FUNCTION public._pr_b_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF TG_TABLE_NAME='orders' THEN
 IF NEW.awaiting_online_payment OR NEW.status='CANCELLED' THEN RETURN NULL; END IF;
 IF EXISTS(SELECT 1 FROM public.owner_notifications WHERE kind='ORDER_NEW' AND ref_id=NEW.id) THEN RETURN NULL; END IF;
 INSERT INTO public.owner_notifications(tenant_id,kind,ref_id,title) VALUES(NEW.tenant_id,'ORDER_NEW',NEW.id,'Novo pedido');
 ELSIF TG_TABLE_NAME='drivers' THEN
 IF NEW.approval_status='PENDING' AND (TG_OP='INSERT' OR OLD.approval_status IS DISTINCT FROM NEW.approval_status) THEN
 INSERT INTO public.owner_notifications(tenant_id,kind,ref_id,title) VALUES(NEW.tenant_id,'DRIVER_JOIN_REQUEST',NEW.id,'Solicitação de entregador'); END IF;
 ELSIF NEW.sender_role='DRIVER' THEN
 INSERT INTO public.owner_notifications(tenant_id,kind,ref_id,title) VALUES(NEW.tenant_id,'ORDER_MESSAGE',NEW.order_id,'Mensagem do entregador');
 END IF;
 RETURN NULL;
END; $function$

;

-- public.report_sales(uuid,timestamptz,timestamptz,jsonb)
CREATE OR REPLACE FUNCTION public.report_sales(p_tenant uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_filters jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 f alias for p_filters;
 prev_start timestamptz;
 grain text;
 result jsonb;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF jsonb_typeof(f) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS (SELECT FROM jsonb_each(f) WHERE NOT CASE
 WHEN key='page' THEN jsonb_typeof(value)='number' AND value::text ~ '^[1-9][0-9]{0,8}$'
 WHEN key IN ('register_id','cash_session_id','operator_id','category_id','product_id')
 THEN jsonb_typeof(value)='string' AND f->>key ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
 WHEN key='channel' THEN value IN (SELECT jsonb_array_elements('["TOTEM","MESA","BALCAO_PDV","DELIVERY","RETIRADA","OUTROS"]'))
 WHEN key='payment_method' THEN value IN (SELECT jsonb_array_elements('["PIX","CASH","CREDIT_CARD","DEBIT_CARD","MEAL_VOUCHER","OTHER"]'))
 ELSE false END) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 prev_start:=p_from-(p_to-p_from);
 grain:=CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;

 WITH refunds AS (
   SELECT order_id,total_amount,created_at>=p_from AS current_period
   FROM public.pdv_returns WHERE tenant_id=p_tenant AND created_at>=prev_start AND created_at<p_to
 ), candidates AS (
   SELECT id FROM public.orders WHERE tenant_id=p_tenant AND created_at>=prev_start AND created_at<p_to
     AND status<>'CANCELLED' AND NOT awaiting_online_payment
   UNION SELECT order_id FROM refunds
 ), base AS (
   SELECT o.id,o.order_number,o.created_at,o.total_amount,o.customer_id,o.payment_method,
     o.register_id,o.cash_session_id,coalesce(o.operator_id,o.waiter_id) AS staff,
     public.e23_channel(o.totem_device_id,o.waiter_id,o.tab_id,o.origin,o.fulfillment_type) AS channel,
     o.created_at>=prev_start AND o.created_at<p_to AND o.status<>'CANCELLED' AND NOT o.awaiting_online_payment AS valid
   FROM candidates k JOIN public.orders o ON o.id=k.id AND o.tenant_id=p_tenant
 ), payments AS (
   SELECT b.id,coalesce(p.method,b.payment_method) AS method,coalesce(p.amount,b.total_amount) AS amount
   FROM base b LEFT JOIN public.pdv_sale_payments p ON p.order_id=b.id AND p.tenant_id=p_tenant
 ), lines AS (
   SELECT b.id,i.product_id,i.product_name,i.quantity,i.total_price,nullif(btrim(p.image_url),'') AS photo,
     p.category_id,coalesce(c.name,'Geral / Sem Categoria') AS category
   FROM base b JOIN public.order_items i ON i.order_id=b.id
   LEFT JOIN public.products p ON p.id=i.product_id AND p.tenant_id=p_tenant
   LEFT JOIN public.categories c ON c.id=p.category_id AND c.tenant_id=p_tenant
 ), staff_names AS (
   SELECT staff,coalesce(s.display_name,nullif(btrim(u.name),''),'Operador') AS name,
     coalesce(s.avatar_url,u.avatar_url) AS avatar
   FROM (SELECT DISTINCT staff FROM base WHERE staff IS NOT NULL) a
   LEFT JOIN public.staff_profiles s ON s.user_id=a.staff AND s.tenant_id=p_tenant
   LEFT JOIN public.users u ON u.id=a.staff
 ), matched AS (
   SELECT b.*,b.created_at>=p_from AS current_period FROM base b
   WHERE (NOT f?'register_id' OR register_id=(f->>'register_id')::uuid)
     AND (NOT f?'cash_session_id' OR cash_session_id=(f->>'cash_session_id')::uuid)
     AND (NOT f?'operator_id' OR staff=(f->>'operator_id')::uuid)
     AND (NOT f?'channel' OR channel=f->>'channel')
     AND (NOT f?'payment_method' OR id IN (SELECT id FROM payments WHERE method=f->>'payment_method'))
     AND (NOT (f ?| array['product_id','category_id']) OR id IN (
       SELECT id FROM lines WHERE (NOT f?'product_id' OR product_id=(f->>'product_id')::uuid)
       AND (NOT f?'category_id' OR category_id=(f->>'category_id')::uuid)))
 ), sales AS (
   SELECT * FROM matched WHERE valid AND current_period
 ), stats AS (
   SELECT period,round(coalesce(sum(total_amount),0),2) AS revenue,count(id) AS orders,
     count(distinct customer_id) AS customers,
     coalesce((SELECT sum(r.total_amount) FROM refunds r JOIN matched m ON m.id=r.order_id WHERE r.current_period=period),0) AS returns,
     coalesce((SELECT sum(l.quantity) FROM lines l JOIN matched m USING(id) WHERE m.valid AND m.current_period=period),0) AS qty
   FROM (VALUES(true),(false)) periods(period) LEFT JOIN matched ON valid AND current_period=period GROUP BY period
 ), metrics AS (
   SELECT period,jsonb_build_object('revenue',revenue,'orders',orders,'customers',customers,'returns',returns,
     'net_revenue',revenue-returns,'average_ticket',coalesce(round(revenue/nullif(orders,0),2),0),
     'items_per_sale',coalesce(round(qty/nullif(orders,0),2),0)) AS k FROM stats
 ), buckets AS (
   SELECT date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') AS stamp,sum(total_amount) AS revenue
   FROM sales GROUP BY 1
 ), series AS (
   SELECT stamp,coalesce(revenue,0) AS revenue FROM generate_series(
     date_trunc(grain,p_from AT TIME ZONE 'America/Sao_Paulo'),
     date_trunc(grain,(p_to-interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
     ('1 '||grain)::interval) stamp LEFT JOIN buckets USING(stamp)
 ), channels AS (
   SELECT channel,sum(total_amount) AS revenue,count(*) AS orders FROM sales GROUP BY channel
 ), methods AS (
   SELECT method,sum(amount) AS revenue FROM sales JOIN payments USING(id) GROUP BY method
 ), products AS (
   SELECT product_id,max(product_name) AS name,max(photo) AS photo,max(category) AS category,
     sum(quantity) AS quantity,sum(total_price) AS revenue FROM lines JOIN sales USING(id)
   GROUP BY product_id,CASE WHEN product_id IS NULL THEN product_name END ORDER BY revenue DESC,name LIMIT 10
 ), categories AS (
   SELECT category_id,category AS name,sum(total_price) AS revenue FROM lines JOIN sales USING(id) GROUP BY category_id,category
 ), operators AS (
   SELECT staff,name,avatar,count(*) AS orders,sum(total_amount) AS revenue,round(avg(total_amount),2) AS average_ticket
   FROM sales JOIN staff_names USING(staff) GROUP BY staff,name,avatar
 ), detail AS (
   SELECT id,order_number,created_at,channel,n.name AS operator,total_amount,
     ARRAY(SELECT DISTINCT method FROM payments p WHERE p.id=s.id ORDER BY method) AS methods,
     (SELECT jsonb_agg(jsonb_build_object('name',product_name,'quantity',quantity)) FROM lines l WHERE l.id=s.id) AS items
   FROM sales s LEFT JOIN staff_names n USING(staff) ORDER BY created_at DESC,id
   LIMIT 50 OFFSET 50::bigint*(coalesce((f->>'page')::int,1)-1)
 )
 SELECT jsonb_build_object(
   'kpis',a.k,'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(b.k->>key)::numeric)/nullif(abs((b.k->>key)::numeric),0),1)) FROM jsonb_each_text(a.k)),
   'grain',grain,'series',(SELECT jsonb_agg(x ORDER BY stamp) FROM series x),
   'by_channel',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM channels x),'[]'),
   'by_payment',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM methods x),'[]'),
   'top_products',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM products x),'[]'),
   'by_category',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM categories x),'[]'),
   'operators',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM operators x),'[]'),
   'detail',coalesce((SELECT jsonb_agg(to_jsonb(x) - 'id' ORDER BY created_at DESC,id) FROM detail x),'[]'),
   'options',jsonb_build_object(
     'operator_id',(SELECT jsonb_object_agg(staff,name) FROM staff_names),
     'register_id',(SELECT jsonb_object_agg(id,number||' · '||name) FROM public.pdv_registers WHERE tenant_id=p_tenant),
     'cash_session_id',(SELECT jsonb_object_agg(s.id,r.number||' · '||to_char(s.opened_at AT TIME ZONE 'America/Sao_Paulo','DD/MM/YYYY HH24:MI'))
       FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id=s.register_id AND r.tenant_id=p_tenant
       WHERE s.tenant_id=p_tenant AND s.id IN (SELECT cash_session_id FROM base)),
     'category_id',(SELECT jsonb_object_agg(id,name) FROM public.categories WHERE tenant_id=p_tenant),
     'product_id',(SELECT jsonb_object_agg(id,name) FROM public.products WHERE tenant_id=p_tenant)
   )
 ) INTO result FROM metrics a,metrics b WHERE a.period AND NOT b.period;
 RETURN result;
END $function$

;

-- public.report_commission(uuid,timestamptz,timestamptz,jsonb)
CREATE OR REPLACE FUNCTION public.report_commission(p_tenant uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_filters jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE f jsonb:=p_filters; grain text;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF jsonb_typeof(f) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS (SELECT FROM jsonb_each(f) WHERE NOT CASE
   WHEN key IN ('operator_id','register_id') THEN jsonb_typeof(value)='string' AND f->>key ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
   WHEN key='role' THEN EXISTS(SELECT FROM public.roles WHERE id=f->>key)
   WHEN key='channel' THEN jsonb_typeof(value)='string' AND f->>key IN ('TOTEM','MESA','BALCAO_PDV','DELIVERY','RETIRADA','OUTROS')
   WHEN key='page' THEN jsonb_typeof(value)='number' AND f->>key ~ '^[1-9][0-9]{0,8}$'
   ELSE false END) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 grain := CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;
 RETURN (
 WITH events AS (
   SELECT *,created_at>=p_from cur FROM private.e27_lines(p_tenant,p_from-(p_to-p_from),p_to)
 ), matched AS (
   SELECT * FROM events WHERE (NOT f?'operator_id' OR user_id=(f->>'operator_id')::uuid)
   AND (NOT f?'register_id' OR register_id=(f->>'register_id')::uuid)
   AND (NOT f?'role' OR role=f->>'role') AND (NOT f?'channel' OR channel=f->>'channel')
 ), totals AS (
   SELECT cur,coalesce(sum(commission),0) commission,coalesce(sum(base) FILTER(WHERE user_id IS NOT NULL),0) base,
   coalesce(sum(commission) FILTER(WHERE kind='SALE'),0) gross_commission,
   coalesce(-sum(commission) FILTER(WHERE kind='RETURN'),0) returns_commission,
   count(user_id) FILTER(WHERE kind='SALE') orders,count(*) FILTER(WHERE kind='RETURN') returns,
   count(DISTINCT user_id) staff_count,coalesce(sum(base) FILTER(WHERE user_id IS NULL),0) unassigned_sales,
   count(kind) FILTER(WHERE user_id IS NULL) unassigned_orders
   FROM (VALUES(true),(false)) periods(cur) LEFT JOIN matched USING(cur) GROUP BY cur
 ), metrics AS (
   SELECT cur,to_jsonb(t)-'cur'||jsonb_build_object('effective_percent',coalesce(round(100*commission/nullif(base,0),1),0)) k FROM totals t
 ), staff AS (
   SELECT user_id,role,string_agg(DISTINCT rule_label,' / ' ORDER BY rule_label) rule_label,
   count(*) FILTER(WHERE kind='SALE') orders,sum(base) base,sum(commission) commission,
   coalesce(sum(commission) FILTER(WHERE kind='SALE'),0) gross_commission,
   coalesce(-sum(commission) FILTER(WHERE kind='RETURN'),0) returns_commission,
   coalesce(round(100*sum(commission)/nullif(sum(base),0),1),0) effective_percent
   FROM matched WHERE cur AND user_id IS NOT NULL GROUP BY user_id,role
 ), page AS (
   SELECT s.*,public._pdv_operator_name(p_tenant,s.user_id) name,p.avatar_url avatar
   FROM staff s LEFT JOIN public.staff_profiles p ON p.user_id=s.user_id AND p.tenant_id=p_tenant
   ORDER BY commission DESC,s.user_id LIMIT 50 OFFSET 50::bigint*(coalesce((f->>'page')::int,1)-1)
 ), roles AS (
   SELECT role,sum(commission) commission,sum(base) base,sum(orders) orders FROM staff GROUP BY role
 ), buckets AS (
   SELECT date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') stamp,sum(commission) commission
   FROM matched WHERE cur GROUP BY 1
 ), series AS (
   SELECT stamp,coalesce(commission,0) commission FROM generate_series(
     date_trunc(grain,p_from AT TIME ZONE 'America/Sao_Paulo'),
     date_trunc(grain,(p_to-interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
     ('1 '||grain)::interval) stamp LEFT JOIN buckets USING(stamp)
 ), opts AS (SELECT DISTINCT user_id,role,register_id FROM events WHERE cur)
 SELECT jsonb_build_object('kpis',a.k,
   'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(b.k->>key)::numeric)/nullif(abs((b.k->>key)::numeric),0),1)) FROM jsonb_each_text(a.k)),
   'grain',grain,'series',(SELECT jsonb_agg(x ORDER BY stamp) FROM series x),
   'by_staff',coalesce((SELECT jsonb_agg(x ORDER BY commission DESC,user_id) FROM page x),'[]'),
   'by_role',coalesce((SELECT jsonb_agg(x ORDER BY commission DESC) FROM roles x),'[]'),
   'has_rules',EXISTS(SELECT FROM public.commission_rules WHERE tenant_id=p_tenant),
   'options',jsonb_build_object(
     'operator_id',(SELECT jsonb_object_agg(user_id,public._pdv_operator_name(p_tenant,user_id)) FROM opts WHERE user_id IS NOT NULL),
     'role',(SELECT jsonb_object_agg(id,name) FROM public.roles WHERE id IN (SELECT role FROM opts)),
     'register_id',(SELECT jsonb_object_agg(id,number||' · '||name) FROM public.pdv_registers WHERE tenant_id=p_tenant AND id IN (SELECT register_id FROM opts))))
 FROM metrics a,metrics b WHERE a.cur AND NOT b.cur);
END $function$

;

-- public._pdv_operator_name(uuid,uuid)
CREATE OR REPLACE FUNCTION public._pdv_operator_name(p_tenant uuid, p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT COALESCE((SELECT sp.display_name FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user),
                  (SELECT NULLIF(btrim(u.name), '') FROM public.users u WHERE u.id = p_user), 'Operador');
$function$

;

-- PRODUÇÃO: public._store_role_defaults(text) DIFERENTE (antes do pacote E6; ganha as permissões pdv_* com a E6):
-- CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
--  RETURNS text[]
--  LANGUAGE sql
--  IMMUTABLE SECURITY DEFINER
--  SET search_path TO ''
-- AS $function$
--  SELECT CASE p_role
--  WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter']
--  WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders']
--  WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables']
--  WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
--  WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
--  WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
--  WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
--  WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
-- $function$
-- 
