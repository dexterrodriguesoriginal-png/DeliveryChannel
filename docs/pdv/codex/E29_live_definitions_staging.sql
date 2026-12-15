-- E29 (Rentabilidade): definições vivas lidas do STAGING (xpplivujnumamospioto) e PRODUÇÃO (qjmhlbipmwobnuctzpft) em 15/12/2026, após E6..E23 + E26 + E27 + E28 no staging.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=AUSENTE = chega com o pacote E6..E28. prod=MESMO = md5 igual. prod=DIFERENTE = existe com outro texto.
-- A E29 NÃO deve alterar nenhuma função/view/tabela/policy/constraint/trigger existente (só CRIAR report_profitability, report_profitability_detail e helpers privados). Se achar que precisa alterar, PARE e explique no PR.
-- Se mesmo assim houver patch: guarda por md5 normalizado + texto original exato (com \r) em private.pdv_e29_restore + rollback byte-idêntico + PGlite LF e CRLF.
-- NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen').
-- Permissões vivas: view_finances = SOMENTE OWNER (_store_user_permission bloqueia para outros papéis); view_reports = OWNER e MANAGER.
-- PRODUÇÃO ainda não tem E6..E28 (ordem do pacote: E6 -> E9 -> E10 -> E16 -> E17 -> E15 -> E18 -> E21 -> E22 -> E23 -> E26 -> E27 -> E28 -> E29). Produção: última migração 20261208000900. Staging: última 20261223000100 (E28).
-- Fuso do banco: UTC nos dois ambientes; agrupar/datar com AT TIME ZONE 'America/Sao_Paulo' explicitamente.
--
-- ATENÇÃO — custo da época (plano 9.5), em ordem de prioridade por linha de pedido:
--   1) order_items.unit_cost (gravado na venda pelo trigger pdv_sale_cost → _pdv_sale_cost(), BEFORE INSERT, só quando product_id não é nulo). Coluna SÓ existe no staging (chega com a E6);
--      em produção a coluna e o trigger estão AUSENTES até o pacote. Staging hoje: 0 de 122 linhas com unit_cost (pedidos antigos, anteriores à E6).
--   2) public.product_cost_history: custo vigente na data do pedido = linha com maior effective_from <= orders.created_at (effective_from é timestamptz; cost numeric(14,4)).
--      Alimentada pelo trigger de products → _pdv_record_product_cost() (source 'insert'/'update'); source 'backfill' = custo atual gravado como ponto inicial.
--      backfill effective_from: staging 2026-12-08 13:21:11.964199+00 .. 2026-12-08 13:21:11.964199+00; produção 2026-12-08 13:59:41.054011+00 .. 2026-12-08 13:59:41.054011+00. Pedidos ANTERIORES ao primeiro registro do produto não têm custo da época pelo histórico.
--   3) sem custo → a linha entra como "sem custo": NÃO inventa margem; o relatório mostra cobertura de custo (%). Custo 0 também é sinalizado.
--   products.cost_price é o custo ATUAL (numeric(10,2)) — não use para pedidos passados, exceto se a decisão do prompt mandar usar o backfill como "estimado".
-- ATENÇÃO — venda válida = a da E23 (report_sales/get_tenant_reports_summary): o.status<>'CANCELLED' AND NOT o.awaiting_online_payment, por o.created_at em [p_from,p_to).
-- ATENÇÃO — valores: orders.subtotal/discount/delivery_fee/total_amount (total = subtotal − discount + delivery_fee); order_items.total_price (já com discount_amount do item), quantity numeric, item_kind, product_id pode ser NULL (itens avulsos/combos).
--   Desconto do pedido (orders.discount) não está nas linhas — rateie pela participação de total_price no subtotal. Taxa de entrega não é receita de produto.
-- ATENÇÃO — devoluções: public.pdv_returns (created_at, order_id, total_amount, kind) + public.pdv_return_items (order_item_id, quantity, amount, restocked). AUSENTES em produção até o pacote (E21).
-- ATENÇÃO — PII: public.customers tem dados pessoais (nome, telefone, e-mail, documento — ver colunas). No relatório por cliente use SÓ o nome abreviado (primeiro nome + inicial) e nunca telefone/e-mail/documento/endereço;
--   orders.customer_name/customer_phone/customer_email/delivery_address também são PII — NÃO use. Pedido sem customer_id = "Sem cadastro".
-- ATENÇÃO — order_items tem trigger trg_order_items_protect (BEFORE UPDATE): não atualize linhas; não preencha unit_cost retroativamente.
--
-- === DADOS REAIS ===
-- staging: {"orders":122,"order_items":122,"last_migration":"20261223000100","products_active":35,"orders_with_customer":115,"products_without_cost":13,"cost_history_by_source":{"insert":29,"update":8,"backfill":35},"order_items_with_unit_cost":0}
-- produção: {"orders":51,"order_items":73,"last_migration":"20261208000900","products_active":330,"orders_with_customer":31,"products_without_cost":40,"cost_history_by_source":{"backfill":330},"order_items_with_unit_cost":"coluna AUSENTE"}
--
-- === FUNÇÕES (só leitura/reuso; NÃO alterar) ===
-- public._pdv_sale_cost()  md5=14ac4667573aa673ed06c87c3c873544  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres}
-- public._pdv_record_product_cost()  md5=a1f17bc89e40fc72316a98a785e14d5d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public.report_sales(uuid,timestamptz,timestamptz,jsonb)  md5=74d6cf019b9b9267f227128503757683  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.report_commission(uuid,timestamptz,timestamptz,jsonb)  md5=9a38eaf3ccb603396ac0e49b41e5cbcc  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.report_stock(uuid,timestamptz,timestamptz,jsonb)  md5=5f45600c2cc3bd30226c78ea35aeda01  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.e23_channel(uuid,uuid,uuid,text,text)  md5=e7f83b25d08f4e4c0e7339a2d84c0652  crlf=false  prod=AUSENTE  secdef=false  acl={postgres=X/postgres}
-- public.get_tenant_reports_summary(uuid,timestamptz,timestamptz)  md5=cbd792c0319be7b26d5e717d751bc752  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- public._store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=DIFERENTE (md5 prod=a86ebfbcb10dad04fa2f8994fe8c058d)  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public.stock_receive_incoming(uuid,uuid)  md5=14d6702a7fe5e819b52ace01b3975c86  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_save_catalog_product(uuid,uuid,jsonb,text[])  md5=6d46257ee9e7211db7e05bc2d270c643  crlf=false  prod=MESMO  crlf_prod=false  secdef=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._pdv_operator_name(uuid,uuid)  md5=e003aac862fa1da5c876d2d517e1886b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
--
-- === TABELAS (colunas, constraints, índices, policies, triggers, acl) ===
--
-- public.orders  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; customer_id uuid; driver_id uuid; order_number integer NOT NULL DEFAULT nextval('orders_order_number_seq'::regclass); customer_name character varying(255) NOT NULL; customer_phone character varying(32) NOT NULL; customer_email character varying(255); delivery_address text NOT NULL; address_details jsonb; subtotal numeric(10,2) NOT NULL; delivery_fee numeric(10,2) NOT NULL DEFAULT 0.00; discount numeric(10,2) NOT NULL DEFAULT 0.00; total_amount numeric(10,2) NOT NULL; payment_method character varying(32) NOT NULL; payment_status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; fulfillment_type character varying(32) NOT NULL DEFAULT 'DELIVERY'::character varying; status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; notes text; origin character varying(32) NOT NULL DEFAULT 'direct'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); prep_time_minutes integer; idempotency_key uuid; coupon_id uuid; coupon_code character varying(50); campaign_id uuid; card_id uuid; offer_id uuid; attribution_source character varying(16); store_delivery_share numeric(10,2); driver_payout numeric(10,2); driver_accepted_at timestamp with time zone; picked_up_at timestamp with time zone; delivered_at timestamp with time zone; tab_id uuid; round_no integer; ordered_by_session_id uuid; archived_at timestamp with time zone; archived_by uuid; awaiting_online_payment boolean NOT NULL DEFAULT false; waiter_id uuid; delivered_by uuid; totem_device_id uuid; operator_id uuid; register_id uuid; cash_session_id uuid; pdv_device_id uuid
--   constraints: orders_archive_state: CHECK ((((archived_at IS NULL) AND (archived_by IS NULL)) OR ((archived_at IS NOT NULL) AND (archived_by IS NOT NULL) AND ((status)::text = ANY ((ARRAY['CANCELLED'::character varying, 'DELIVERED'::character varying])::text[]))))) | orders_attribution_source_check: CHECK (((attribution_source IS NULL) OR ((attribution_source)::text = ANY ((ARRAY['CARD'::character varying, 'OFFER'::character varying, 'CAROUSEL'::character varying, 'COUPON'::character varying, 'DIRECT'::character varying])::text[])))) | orders_campaign_fk: FOREIGN KEY (tenant_id, campaign_id) REFERENCES campaigns(tenant_id, id) ON DELETE SET NULL (campaign_id) | orders_card_fk: FOREIGN KEY (tenant_id, card_id) REFERENCES campaign_cards(tenant_id, id) ON DELETE SET NULL (card_id) | orders_coupon_fk: FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id) ON DELETE SET NULL (coupon_id) | orders_customer_id_fkey: FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE SET NULL | orders_delivered_by_fkey: FOREIGN KEY (delivered_by) REFERENCES users(id) ON DELETE SET NULL | orders_delivery_fee_check: CHECK ((delivery_fee >= (0)::numeric)) | orders_dine_in_details_check: CHECK (((((fulfillment_type)::text = 'DINE_IN'::text) AND (tab_id IS NOT NULL) AND (round_no > 0)) OR (((fulfillment_type)::text <> 'DINE_IN'::text) AND (tab_id IS NULL) AND (round_no IS NULL) AND (ordered_by_session_id IS NULL)))) | orders_dine_in_session_tenant_fk: FOREIGN KEY (tenant_id, ordered_by_session_id) REFERENCES tab_sessions(tenant_id, id) ON DELETE SET NULL (ordered_by_session_id) | orders_dine_in_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | orders_discount_check: CHECK ((discount >= (0)::numeric)) | orders_driver_id_fkey: FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE SET NULL | orders_fee_split_nonneg: CHECK (((COALESCE(store_delivery_share, (0)::numeric) >= (0)::numeric) AND (COALESCE(driver_payout, (0)::numeric) >= (0)::numeric))) | orders_fulfillment_type_check: CHECK (((fulfillment_type)::text = ANY ((ARRAY['DELIVERY'::character varying, 'PICKUP'::character varying, 'DINE_IN'::character varying])::text[]))) | orders_offer_fk: FOREIGN KEY (tenant_id, offer_id) REFERENCES offers(tenant_id, id) ON DELETE SET NULL (offer_id) | orders_payment_method_check: CHECK (((payment_method)::text = ANY ((ARRAY['PIX'::character varying, 'CREDIT_CARD'::character varying, 'DEBIT_CARD'::character varying, 'CASH'::character varying])::text[]))) | orders_payment_status_check: CHECK (((payment_status)::text = ANY ((ARRAY['PENDING'::character varying, 'PAID'::character varying, 'PAYMENT_ON_DELIVERY'::character varying, 'REFUNDED'::character varying])::text[]))) | orders_pdv_cash_session_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | orders_pdv_device_fkey: FOREIGN KEY (pdv_device_id) REFERENCES pdv_devices(id) | orders_pdv_register_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) | orders_pkey: PRIMARY KEY (id) | orders_prep_time_minutes_check: CHECK (((prep_time_minutes IS NULL) OR ((prep_time_minutes >= 1) AND (prep_time_minutes <= 240)))) | orders_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying, 'READY'::character varying, 'WAITING_FOR_DRIVER'::character varying, 'OUT_FOR_DELIVERY'::character varying, 'DELIVERED'::character varying, 'CANCELLED'::character varying])::text[]))) | orders_subtotal_check: CHECK ((subtotal >= (0)::numeric)) | orders_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | orders_tenant_id_id_key: UNIQUE (tenant_id, id) | orders_total_amount_check: CHECK ((total_amount >= (0)::numeric)) | orders_total_consistency: CHECK ((total_amount = ((subtotal - discount) + delivery_fee))) | orders_totem_device_id_fkey: FOREIGN KEY (totem_device_id) REFERENCES totem_devices(id) ON DELETE SET NULL | orders_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--   índices: CREATE INDEX e23_orders_date ON public.orders USING btree (tenant_id, created_at) | CREATE INDEX e23_orders_operator ON public.orders USING btree (tenant_id, operator_id, created_at) WHERE (operator_id IS NOT NULL) | CREATE INDEX e23_orders_session ON public.orders USING btree (tenant_id, cash_session_id) WHERE (cash_session_id IS NOT NULL) | CREATE INDEX idx_orders_campaign ON public.orders USING btree (campaign_id) WHERE (campaign_id IS NOT NULL) | CREATE INDEX idx_orders_card ON public.orders USING btree (card_id) WHERE (card_id IS NOT NULL) | CREATE INDEX idx_orders_coupon ON public.orders USING btree (coupon_id) WHERE (coupon_id IS NOT NULL) | CREATE INDEX idx_orders_created ON public.orders USING btree (created_at DESC) | CREATE INDEX idx_orders_driver ON public.orders USING btree (driver_id, status, created_at DESC) | CREATE INDEX idx_orders_offer ON public.orders USING btree (offer_id) WHERE (offer_id IS NOT NULL) | CREATE INDEX idx_orders_tenant_offer_created ON public.orders USING btree (tenant_id, created_at) WHERE (offer_id IS NOT NULL) | CREATE INDEX idx_orders_tenant_status ON public.orders USING btree (tenant_id, status) | CREATE INDEX menu_best_sellers_orders_idx ON public.orders USING btree (tenant_id, created_at, id) WHERE (((status)::text <> ALL ((ARRAY['CANCELLED'::character varying, 'CANCELLED_BY_CUSTOMER'::character varying, 'REFUNDED'::character varying])::text[])) AND ((payment_status)::text <> 'REFUNDED'::text) AND (((payment_status)::text = 'PAID'::text) OR ((status)::text = 'DELIVERED'::text))) | CREATE INDEX menu_session_reorder_idx ON public.orders USING btree (tenant_id, ordered_by_session_id, tab_id, created_at) | CREATE INDEX orders_active_queue_v3 ON public.orders USING btree (tenant_id, created_at, id) WHERE ((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying])::text[])) | CREATE INDEX orders_awaiting_online_payment ON public.orders USING btree (tenant_id) WHERE awaiting_online_payment | CREATE UNIQUE INDEX orders_dine_in_idempotency_uidx ON public.orders USING btree (tenant_id, idempotency_key) WHERE (((fulfillment_type)::text = 'DINE_IN'::text) AND (idempotency_key IS NOT NULL)) | CREATE INDEX orders_dine_in_tab_round_idx ON public.orders USING btree (tenant_id, tab_id, round_no) WHERE ((fulfillment_type)::text = 'DINE_IN'::text) | CREATE INDEX orders_pdv_cash_session_idx ON public.orders USING btree (cash_session_id) WHERE (cash_session_id IS NOT NULL) | CREATE UNIQUE INDEX orders_pkey ON public.orders USING btree (id) | CREATE INDEX orders_tenant_archived_at_idx ON public.orders USING btree (tenant_id, archived_at) | CREATE UNIQUE INDEX orders_tenant_id_id_key ON public.orders USING btree (tenant_id, id) | CREATE INDEX orders_totem_device ON public.orders USING btree (totem_device_id) WHERE (totem_device_id IS NOT NULL) | CREATE INDEX orders_waiter_idx ON public.orders USING btree (tenant_id, waiter_id, created_at) WHERE (waiter_id IS NOT NULL) | CREATE UNIQUE INDEX uq_orders_tenant_idempotency ON public.orders USING btree (tenant_id, idempotency_key) WHERE (idempotency_key IS NOT NULL)
--   policies: entrega1_orders_minimize [RESTRICTIVE SELECT authenticated] USING ((_store_caller_role(tenant_id) IS NULL) OR ((_store_caller_role(tenant_id) <> 'KITCHEN'::text) AND (has_store_permission(tenant_id, 'view_orders'::text) OR has_store_permission(tenant_id, 'manage_orders'::text) OR (has_store_permission(tenant_id, 'waiter'::text) AND ((fulfillment_type)::text = 'DINE_IN'::text) AND _store_waiter_tab_visible(tab_id)) OR ((driver_id = auth.uid()) AND has_store_permission(tenant_id, 'view_assigned_orders'::text))))) CHECK - | entrega1_orders_write [RESTRICTIVE UPDATE authenticated] USING ((_store_caller_role(tenant_id) <> 'KITCHEN'::text) AND has_store_permission(tenant_id, 'manage_orders'::text)) CHECK ((_store_caller_role(tenant_id) <> 'KITCHEN'::text) AND has_store_permission(tenant_id, 'manage_orders'::text)) | orders_customer_select [PERMISSIVE SELECT public] USING (EXISTS ( SELECT 1
   FROM customers c
  WHERE ((c.id = orders.customer_id) AND (c.user_id = auth.uid()) AND (c.tenant_id = orders.tenant_id)))) CHECK - | orders_driver_select_assigned [PERMISSIVE SELECT public] USING ((NOT awaiting_online_payment) AND _pr_b_driver(id)) CHECK - | orders_staff_select [PERMISSIVE SELECT public] USING ((NOT awaiting_online_payment) AND _pr_b_staff(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text])) CHECK - | orders_waiter_select [PERMISSIVE SELECT authenticated] USING (((fulfillment_type)::text = 'DINE_IN'::text) AND has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text])) CHECK -
--   triggers: CREATE TRIGGER aa_online_payment_transition_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('status') | CREATE TRIGGER ab_online_payment_flag_guard BEFORE UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('payment') | CREATE TRIGGER carousel_cancel_components AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _carousel_cancel_components() | CREATE TRIGGER delivery_order_tracking AFTER UPDATE OF status, delivered_at ON public.orders FOR EACH ROW EXECUTE FUNCTION _delivery_dispute_tracking_signal() | CREATE TRIGGER garcom_v3_order_total_guard BEFORE INSERT OR UPDATE OF tenant_id, tab_id, fulfillment_type, subtotal, status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_order_total_guard() | CREATE TRIGGER garcom_v3_order_tracking AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal() | CREATE TRIGGER guard_online_payment_status BEFORE UPDATE OF payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_online_payment_status() | CREATE TRIGGER legal_customer_checkout BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | CREATE TRIGGER online_payment_received_kitchen AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER online_payment_received_notify AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER orders_cancel_driver_offers AFTER UPDATE OF status, driver_id, awaiting_online_payment ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_cancel_driver_offers() | CREATE TRIGGER orders_dine_in_guard BEFORE INSERT ON public.orders FOR EACH ROW WHEN ((((new.fulfillment_type)::text = 'DINE_IN'::text) AND (new.tab_id IS NOT NULL))) EXECUTE FUNCTION _orders_dine_in_guard() | CREATE TRIGGER orders_module_enabled_guard BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_order_module_enabled() | CREATE TRIGGER orders_release_driver AFTER UPDATE OF status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_release_driver() | CREATE TRIGGER orders_set_waiter BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_set_waiter() | CREATE TRIGGER pdv_prevent_double_return BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.origin)::text = 'pos'::text) AND ((((new.status)::text = 'CANCELLED'::text) AND ((old.status)::text IS DISTINCT FROM (new.status)::text)) OR (((new.payment_status)::text = 'REFUNDED'::text) AND ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))))) EXECUTE FUNCTION private.pdv_prevent_double_return() | CREATE TRIGGER pr_b_orders_notify AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER salon_delivery_code_order_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_order_guard() | CREATE TRIGGER salon_order_create_delivery_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_create_delivery_code() | CREATE TRIGGER salon_order_pickup_call AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_pickup_call() | CREATE TRIGGER salon_order_seat AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_record_seat() | CREATE TRIGGER stock_order_reservation_lifecycle AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _stock_order_reservation_lifecycle() | CREATE TRIGGER trg_orders_a_fee_split BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_fee_split() | CREATE TRIGGER trg_orders_audit_changes AFTER UPDATE OF status, payment_status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_audit_changes() | CREATE TRIGGER trg_orders_before_delete_guard BEFORE DELETE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_before_delete_guard() | CREATE TRIGGER trg_orders_block_anonymous BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes() | CREATE TRIGGER trg_orders_create_handoff_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_create_handoff_code() | CREATE TRIGGER trg_orders_kitchen_signal AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER trg_orders_pickup_arrival_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_pickup_arrival_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_promo_lifecycle AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.status)::text IS DISTINCT FROM (new.status)::text) OR ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))) EXECUTE FUNCTION _orders_promo_lifecycle() | CREATE TRIGGER trg_orders_protect_columns BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_protect_columns() | CREATE TRIGGER trg_orders_total_consistency BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_total_consistency_check() | CREATE TRIGGER trg_totem_arrival_payment_approved AFTER UPDATE OF payment_status ON public.orders FOR EACH ROW WHEN (((new.totem_device_id IS NOT NULL) AND ((new.payment_status)::text = 'PAID'::text))) EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER tv_refresh_orders AFTER UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _tv_notify_refresh() | CREATE TRIGGER upsell_order_changed AFTER INSERT OR UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _upsell_order_changed() | CREATE TRIGGER zz_totem_payment_transition_guard BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _totem_payment_transition_guard()
--   PRODUÇÃO: cols DIFERENTE em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; customer_id uuid; driver_id uuid; order_number integer NOT NULL DEFAULT nextval('orders_order_number_seq'::regclass); customer_name character varying(255) NOT NULL; customer_phone character varying(32) NOT NULL; customer_email character varying(255); delivery_address text NOT NULL; address_details jsonb; subtotal numeric(10,2) NOT NULL; delivery_fee numeric(10,2) NOT NULL DEFAULT 0.00; discount numeric(10,2) NOT NULL DEFAULT 0.00; total_amount numeric(10,2) NOT NULL; payment_method character varying(32) NOT NULL; payment_status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; fulfillment_type character varying(32) NOT NULL DEFAULT 'DELIVERY'::character varying; status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; notes text; origin character varying(32) NOT NULL DEFAULT 'direct'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); prep_time_minutes integer; idempotency_key uuid; coupon_id uuid; coupon_code character varying(50); campaign_id uuid; card_id uuid; offer_id uuid; attribution_source character varying(16); driver_accepted_at timestamp with time zone; picked_up_at timestamp with time zone; delivered_at timestamp with time zone; store_delivery_share numeric(10,2); driver_payout numeric(10,2); tab_id uuid; round_no integer; ordered_by_session_id uuid; archived_at timestamp with time zone; archived_by uuid; awaiting_online_payment boolean NOT NULL DEFAULT false; waiter_id uuid; delivered_by uuid; totem_device_id uuid; operator_id uuid; register_id uuid; cash_session_id uuid; pdv_device_id uuid
--   PRODUÇÃO: cons DIFERENTE em produção: chk_orders_prep_time: CHECK (((prep_time_minutes >= 1) AND (prep_time_minutes <= 240))) | orders_archive_state: CHECK ((((archived_at IS NULL) AND (archived_by IS NULL)) OR ((archived_at IS NOT NULL) AND (archived_by IS NOT NULL) AND ((status)::text = ANY ((ARRAY['CANCELLED'::character varying, 'DELIVERED'::character varying])::text[]))))) | orders_attribution_source_check: CHECK (((attribution_source IS NULL) OR ((attribution_source)::text = ANY ((ARRAY['CARD'::character varying, 'OFFER'::character varying, 'CAROUSEL'::character varying, 'COUPON'::character varying, 'DIRECT'::character varying])::text[])))) | orders_campaign_fk: FOREIGN KEY (tenant_id, campaign_id) REFERENCES campaigns(tenant_id, id) ON DELETE SET NULL (campaign_id) | orders_card_fk: FOREIGN KEY (tenant_id, card_id) REFERENCES campaign_cards(tenant_id, id) ON DELETE SET NULL (card_id) | orders_coupon_fk: FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id) ON DELETE SET NULL (coupon_id) | orders_customer_id_fkey: FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE SET NULL | orders_delivered_by_fkey: FOREIGN KEY (delivered_by) REFERENCES users(id) ON DELETE SET NULL | orders_delivery_fee_check: CHECK ((delivery_fee >= (0)::numeric)) | orders_dine_in_details_check: CHECK (((((fulfillment_type)::text = 'DINE_IN'::text) AND (tab_id IS NOT NULL) AND (round_no > 0)) OR (((fulfillment_type)::text <> 'DINE_IN'::text) AND (tab_id IS NULL) AND (round_no IS NULL) AND (ordered_by_session_id IS NULL)))) | orders_dine_in_session_tenant_fk: FOREIGN KEY (tenant_id, ordered_by_session_id) REFERENCES tab_sessions(tenant_id, id) ON DELETE SET NULL (ordered_by_session_id) | orders_dine_in_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | orders_discount_check: CHECK ((discount >= (0)::numeric)) | orders_driver_id_fkey: FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE SET NULL | orders_fee_split_nonneg: CHECK (((COALESCE(store_delivery_share, (0)::numeric) >= (0)::numeric) AND (COALESCE(driver_payout, (0)::numeric) >= (0)::numeric))) | orders_fulfillment_type_check: CHECK (((fulfillment_type)::text = ANY ((ARRAY['DELIVERY'::character varying, 'PICKUP'::character varying, 'DINE_IN'::character varying])::text[]))) | orders_offer_fk: FOREIGN KEY (tenant_id, offer_id) REFERENCES offers(tenant_id, id) ON DELETE SET NULL (offer_id) | orders_payment_method_check: CHECK (((payment_method)::text = ANY ((ARRAY['PIX'::character varying, 'CREDIT_CARD'::character varying, 'DEBIT_CARD'::character varying, 'CASH'::character varying])::text[]))) | orders_payment_status_check: CHECK (((payment_status)::text = ANY ((ARRAY['PENDING'::character varying, 'PAID'::character varying, 'PAYMENT_ON_DELIVERY'::character varying, 'REFUNDED'::character varying])::text[]))) | orders_pdv_cash_session_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | orders_pdv_device_fkey: FOREIGN KEY (pdv_device_id) REFERENCES pdv_devices(id) | orders_pdv_register_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) | orders_pkey: PRIMARY KEY (id) | orders_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying, 'READY'::character varying, 'WAITING_FOR_DRIVER'::character varying, 'OUT_FOR_DELIVERY'::character varying, 'DELIVERED'::character varying, 'CANCELLED'::character varying])::text[]))) | orders_subtotal_check: CHECK ((subtotal >= (0)::numeric)) | orders_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | orders_tenant_id_id_key: UNIQUE (tenant_id, id) | orders_total_amount_check: CHECK ((total_amount >= (0)::numeric)) | orders_total_consistency: CHECK ((total_amount = ((subtotal - discount) + delivery_fee))) | orders_totem_device_id_fkey: FOREIGN KEY (totem_device_id) REFERENCES totem_devices(id) ON DELETE SET NULL | orders_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--   PRODUÇÃO: idx DIFERENTE em produção: CREATE INDEX idx_orders_campaign ON public.orders USING btree (campaign_id) WHERE (campaign_id IS NOT NULL) | CREATE INDEX idx_orders_card ON public.orders USING btree (card_id) WHERE (card_id IS NOT NULL) | CREATE INDEX idx_orders_coupon ON public.orders USING btree (coupon_id) WHERE (coupon_id IS NOT NULL) | CREATE INDEX idx_orders_created ON public.orders USING btree (created_at DESC) | CREATE INDEX idx_orders_driver ON public.orders USING btree (driver_id, status, created_at DESC) | CREATE INDEX idx_orders_offer ON public.orders USING btree (offer_id) WHERE (offer_id IS NOT NULL) | CREATE INDEX idx_orders_tenant_offer_created ON public.orders USING btree (tenant_id, created_at) WHERE (offer_id IS NOT NULL) | CREATE INDEX idx_orders_tenant_status ON public.orders USING btree (tenant_id, status) | CREATE INDEX menu_best_sellers_orders_idx ON public.orders USING btree (tenant_id, created_at, id) WHERE (((status)::text <> ALL ((ARRAY['CANCELLED'::character varying, 'CANCELLED_BY_CUSTOMER'::character varying, 'REFUNDED'::character varying])::text[])) AND ((payment_status)::text <> 'REFUNDED'::text) AND (((payment_status)::text = 'PAID'::text) OR ((status)::text = 'DELIVERED'::text))) | CREATE INDEX menu_session_reorder_idx ON public.orders USING btree (tenant_id, ordered_by_session_id, tab_id, created_at) | CREATE INDEX orders_active_queue_v3 ON public.orders USING btree (tenant_id, created_at, id) WHERE ((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying])::text[])) | CREATE INDEX orders_awaiting_online_payment ON public.orders USING btree (tenant_id) WHERE awaiting_online_payment | CREATE UNIQUE INDEX orders_dine_in_idempotency_uidx ON public.orders USING btree (tenant_id, idempotency_key) WHERE (((fulfillment_type)::text = 'DINE_IN'::text) AND (idempotency_key IS NOT NULL)) | CREATE INDEX orders_dine_in_tab_round_idx ON public.orders USING btree (tenant_id, tab_id, round_no) WHERE ((fulfillment_type)::text = 'DINE_IN'::text) | CREATE INDEX orders_pdv_cash_session_idx ON public.orders USING btree (cash_session_id) WHERE (cash_session_id IS NOT NULL) | CREATE UNIQUE INDEX orders_pkey ON public.orders USING btree (id) | CREATE INDEX orders_tenant_archived_at_idx ON public.orders USING btree (tenant_id, archived_at) | CREATE UNIQUE INDEX orders_tenant_id_id_key ON public.orders USING btree (tenant_id, id) | CREATE INDEX orders_totem_device ON public.orders USING btree (totem_device_id) WHERE (totem_device_id IS NOT NULL) | CREATE INDEX orders_waiter_idx ON public.orders USING btree (tenant_id, waiter_id, created_at) WHERE (waiter_id IS NOT NULL) | CREATE UNIQUE INDEX uq_orders_tenant_idempotency ON public.orders USING btree (tenant_id, idempotency_key) WHERE (idempotency_key IS NOT NULL)
--   PRODUÇÃO: trg DIFERENTE em produção: CREATE TRIGGER aa_online_payment_transition_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('status') | CREATE TRIGGER ab_online_payment_flag_guard BEFORE UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('payment') | CREATE TRIGGER carousel_cancel_components AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _carousel_cancel_components() | CREATE TRIGGER delivery_order_tracking AFTER UPDATE OF status, delivered_at ON public.orders FOR EACH ROW EXECUTE FUNCTION _delivery_dispute_tracking_signal() | CREATE TRIGGER garcom_v3_order_total_guard BEFORE INSERT OR UPDATE OF tenant_id, tab_id, fulfillment_type, subtotal, status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_order_total_guard() | CREATE TRIGGER garcom_v3_order_tracking AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal() | CREATE TRIGGER guard_online_payment_status BEFORE UPDATE OF payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_online_payment_status() | CREATE TRIGGER legal_customer_checkout BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | CREATE TRIGGER online_payment_received_kitchen AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER online_payment_received_notify AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER orders_cancel_driver_offers AFTER UPDATE OF status, driver_id, awaiting_online_payment ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_cancel_driver_offers() | CREATE TRIGGER orders_dine_in_guard BEFORE INSERT ON public.orders FOR EACH ROW WHEN ((((new.fulfillment_type)::text = 'DINE_IN'::text) AND (new.tab_id IS NOT NULL))) EXECUTE FUNCTION _orders_dine_in_guard() | CREATE TRIGGER orders_module_enabled_guard BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_order_module_enabled() | CREATE TRIGGER orders_release_driver AFTER UPDATE OF status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_release_driver() | CREATE TRIGGER orders_set_waiter BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_set_waiter() | CREATE TRIGGER pr_b_orders_notify AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER salon_delivery_code_order_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_order_guard() | CREATE TRIGGER salon_order_create_delivery_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_create_delivery_code() | CREATE TRIGGER salon_order_pickup_call AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_pickup_call() | CREATE TRIGGER salon_order_seat AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_record_seat() | CREATE TRIGGER stock_order_reservation_lifecycle AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _stock_order_reservation_lifecycle() | CREATE TRIGGER trg_orders_a_fee_split BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_fee_split() | CREATE TRIGGER trg_orders_audit_changes AFTER UPDATE OF status, payment_status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_audit_changes() | CREATE TRIGGER trg_orders_before_delete_guard BEFORE DELETE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_before_delete_guard() | CREATE TRIGGER trg_orders_block_anonymous BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes() | CREATE TRIGGER trg_orders_create_handoff_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_create_handoff_code() | CREATE TRIGGER trg_orders_kitchen_signal AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER trg_orders_pickup_arrival_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_pickup_arrival_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_promo_lifecycle AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.status)::text IS DISTINCT FROM (new.status)::text) OR ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))) EXECUTE FUNCTION _orders_promo_lifecycle() | CREATE TRIGGER trg_orders_protect_columns BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_protect_columns() | CREATE TRIGGER trg_orders_total_consistency BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_total_consistency_check() | CREATE TRIGGER trg_totem_arrival_payment_approved AFTER UPDATE OF payment_status ON public.orders FOR EACH ROW WHEN (((new.totem_device_id IS NOT NULL) AND ((new.payment_status)::text = 'PAID'::text))) EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER tv_refresh_orders AFTER UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _tv_notify_refresh() | CREATE TRIGGER upsell_order_changed AFTER INSERT OR UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _upsell_order_changed() | CREATE TRIGGER zz_totem_payment_transition_guard BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _totem_payment_transition_guard()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arwDxtm/postgres}
--
-- public.order_items  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; unit_price numeric(10,2) NOT NULL; total_price numeric(10,2) NOT NULL; notes text; unit character varying(16) NOT NULL DEFAULT 'un'::character varying; original_unit_price numeric(10,2); discount_amount numeric(10,2) NOT NULL DEFAULT 0; item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying; offer_id uuid; card_id uuid; station text; fired_at timestamp with time zone; unit_cost numeric(12,4)
--   constraints: order_items_card_id_fkey: FOREIGN KEY (card_id) REFERENCES campaign_cards(id) ON DELETE SET NULL | order_items_custom_product: CHECK ((((item_kind)::text = 'CUSTOM'::text) = (product_id IS NULL))) | order_items_discount_amount_check: CHECK ((discount_amount >= (0)::numeric)) | order_items_item_kind_check: CHECK (((item_kind)::text = ANY ((ARRAY['PRODUCT'::character varying, 'OFFER'::character varying, 'CARD_PRODUCT'::character varying, 'CUSTOM'::character varying])::text[]))) | order_items_offer_id_fkey: FOREIGN KEY (offer_id) REFERENCES offers(id) ON DELETE SET NULL | order_items_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE | order_items_pkey: PRIMARY KEY (id) | order_items_product_id_fkey: FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT | order_items_quantity_check: CHECK ((quantity > (0)::numeric)) | order_items_station_check: CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text])))) | order_items_total_price_check: CHECK ((total_price >= (0)::numeric)) | order_items_unit_price_check: CHECK ((unit_price >= (0)::numeric))
--   índices: CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id) | CREATE INDEX menu_best_sellers_items_idx ON public.order_items USING btree (order_id, product_id) INCLUDE (quantity) | CREATE UNIQUE INDEX order_items_pkey ON public.order_items USING btree (id)
--   policies: online_payment_gate [RESTRICTIVE SELECT authenticated] USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = order_items.order_id))) CHECK - | order_items_customer_select [PERMISSIVE SELECT public] USING (EXISTS ( SELECT 1
   FROM (orders o
     JOIN customers c ON ((c.id = o.customer_id)))
  WHERE ((o.id = order_items.order_id) AND (c.user_id = auth.uid()) AND (c.tenant_id = o.tenant_id)))) CHECK - | order_items_staff_select [PERMISSIVE SELECT public] USING (is_ceo(auth.uid()) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND (has_tenant_role(auth.uid(), o.tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text]) OR ((o.driver_id = auth.uid()) AND has_tenant_role(auth.uid(), o.tenant_id, ARRAY['DRIVER'::text]))))))) CHECK - | order_items_waiter_select [PERMISSIVE SELECT authenticated] USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND ((o.fulfillment_type)::text = 'DINE_IN'::text) AND has_tenant_scoped_role(o.tenant_id, ARRAY['WAITER'::text])))) CHECK -
--   triggers: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | CREATE TRIGGER pdv_sale_cost BEFORE INSERT ON public.order_items FOR EACH ROW WHEN ((new.product_id IS NOT NULL)) EXECUTE FUNCTION _pdv_sale_cost() | CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO: cols DIFERENTE em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; unit_price numeric(10,2) NOT NULL; total_price numeric(10,2) NOT NULL; notes text; unit character varying(16) NOT NULL DEFAULT 'un'::character varying; original_unit_price numeric(10,2); discount_amount numeric(10,2) NOT NULL DEFAULT 0; item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying; offer_id uuid; card_id uuid; station text; fired_at timestamp with time zone
--   PRODUÇÃO: trg DIFERENTE em produção: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=r/postgres,service_role=arwdDxtm/postgres}
--
-- public.products  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; category_id uuid; name character varying(255) NOT NULL; description text; image_url text NOT NULL; price numeric(10,2) NOT NULL; promotional_price numeric(10,2); cost_price numeric(10,2); sku character varying(64); unit character varying(16) NOT NULL DEFAULT 'un'::character varying; stock_quantity numeric(14,3) NOT NULL DEFAULT 0; min_stock_alert integer DEFAULT 5; is_active boolean NOT NULL DEFAULT true; is_featured boolean NOT NULL DEFAULT false; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); is_demo boolean NOT NULL DEFAULT false; stock_unit character varying(2) NOT NULL DEFAULT 'un'::character varying; min_stock numeric(14,3) NOT NULL DEFAULT 5; safety_stock numeric(14,3) NOT NULL DEFAULT 0; track_lots boolean NOT NULL DEFAULT false; stock_is_resale boolean NOT NULL DEFAULT false; carousel_only boolean NOT NULL DEFAULT false; sold_by_weight boolean NOT NULL DEFAULT false; scale_plu text; barcode text
--   constraints: products_barcode_check: CHECK (((barcode <> ''::text) AND (barcode = btrim(barcode)))) | products_category_id_fkey: FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL | products_cost_price_check: CHECK ((cost_price >= (0)::numeric)) | products_min_stock_check: CHECK ((min_stock >= (0)::numeric)) | products_pdv_plu_check: CHECK (((scale_plu IS NULL) OR sold_by_weight)) | products_pdv_unit_check: CHECK ((((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying])::text[])) OR ((NOT sold_by_weight) AND (scale_plu IS NULL) AND (barcode IS NULL)))) | products_pdv_weight_check: CHECK (((NOT sold_by_weight) OR ((unit)::text = ANY ((ARRAY['kg'::character varying, 'g'::character varying])::text[])))) | products_pkey: PRIMARY KEY (id) | products_price_check: CHECK ((price >= (0)::numeric)) | products_promotional_price_check: CHECK ((promotional_price >= (0)::numeric)) | products_safety_stock_check: CHECK ((safety_stock >= (0)::numeric)) | products_scale_plu_check: CHECK ((scale_plu ~ '^[0-9]{4,6}$'::text)) | products_stock_quantity_check: CHECK (((stock_quantity)::numeric >= (0)::numeric)) | products_stock_unit_check: CHECK (((stock_unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[]))) | products_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | products_tenant_id_id_key: UNIQUE (tenant_id, id) | products_tenant_id_id_stock_key: UNIQUE (tenant_id, id)
--   índices: CREATE INDEX idx_products_category ON public.products USING btree (category_id) | CREATE INDEX idx_products_demo ON public.products USING btree (tenant_id, is_demo) | CREATE INDEX idx_products_tenant ON public.products USING btree (tenant_id, is_active) | CREATE UNIQUE INDEX products_pkey ON public.products USING btree (id) | CREATE UNIQUE INDEX products_tenant_id_id_key ON public.products USING btree (tenant_id, id) | CREATE UNIQUE INDEX products_tenant_id_id_stock_key ON public.products USING btree (tenant_id, id) | CREATE UNIQUE INDEX products_tenant_id_id_uidx ON public.products USING btree (tenant_id, id) | CREATE UNIQUE INDEX products_tenant_scale_plu_key ON public.products USING btree (tenant_id, scale_plu) WHERE (scale_plu IS NOT NULL)
--   policies: carousel_product_anon [RESTRICTIVE ALL anon] USING (NOT carousel_only) CHECK - | carousel_product_manager [RESTRICTIVE ALL authenticated] USING ((NOT carousel_only) OR is_tenant_owner_or_manager(tenant_id)) CHECK ((NOT carousel_only) OR is_tenant_owner_or_manager(tenant_id)) | entrega1_catalog_delete [RESTRICTIVE DELETE authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK - | entrega1_catalog_insert [RESTRICTIVE INSERT authenticated] USING - CHECK has_store_permission(tenant_id, 'manage_catalog'::text) | entrega1_products_permission [RESTRICTIVE UPDATE authenticated] USING (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) CHECK (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) | entrega1_products_write [PERMISSIVE UPDATE authenticated] USING (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) CHECK (has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)) | products_admin_manage [PERMISSIVE ALL public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK - | products_staff_select [PERMISSIVE SELECT public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text])) CHECK - | products_waiter_select [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text]) CHECK -
--   triggers: CREATE TRIGGER pdv_product_cost_insert AFTER INSERT ON public.products FOR EACH ROW WHEN ((new.cost_price IS NOT NULL)) EXECUTE FUNCTION _pdv_record_product_cost() | CREATE TRIGGER pdv_product_cost_update AFTER UPDATE ON public.products FOR EACH ROW WHEN ((old.cost_price IS DISTINCT FROM new.cost_price)) EXECUTE FUNCTION _pdv_record_product_cost() | CREATE TRIGGER pdv_product_main_barcode_key AFTER INSERT OR DELETE OR UPDATE OF barcode, tenant_id ON public.products FOR EACH ROW EXECUTE FUNCTION _pdv_sync_barcode_key('barcode') | CREATE TRIGGER stock_product_defaults BEFORE INSERT OR UPDATE OF unit, min_stock_alert ON public.products FOR EACH ROW EXECUTE FUNCTION _stock_product_defaults() | CREATE TRIGGER stock_product_opening_balance AFTER INSERT ON public.products FOR EACH ROW EXECUTE FUNCTION _demo_pack_product_opening_balance()
--   PRODUÇÃO: cons DIFERENTE em produção: products_barcode_check: CHECK (((barcode <> ''::text) AND (barcode = btrim(barcode)))) | products_category_id_fkey: FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL | products_cost_price_check: CHECK ((cost_price >= (0)::numeric)) | products_min_stock_check: CHECK ((min_stock >= (0)::numeric)) | products_pdv_plu_check: CHECK (((scale_plu IS NULL) OR sold_by_weight)) | products_pdv_unit_check: CHECK ((((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying])::text[])) OR ((NOT sold_by_weight) AND (scale_plu IS NULL) AND (barcode IS NULL)))) | products_pdv_weight_check: CHECK (((NOT sold_by_weight) OR ((unit)::text = ANY ((ARRAY['kg'::character varying, 'g'::character varying])::text[])))) | products_pkey: PRIMARY KEY (id) | products_price_check: CHECK ((price >= (0)::numeric)) | products_promotional_price_check: CHECK ((promotional_price >= (0)::numeric)) | products_safety_stock_check: CHECK ((safety_stock >= (0)::numeric)) | products_scale_plu_check: CHECK ((scale_plu ~ '^[0-9]{4,6}$'::text)) | products_stock_quantity_check: CHECK ((stock_quantity >= (0)::numeric)) | products_stock_unit_check: CHECK (((stock_unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[]))) | products_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | products_tenant_id_id_key: UNIQUE (tenant_id, id) | products_tenant_id_id_stock_key: UNIQUE (tenant_id, id)
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres,anon=r/postgres}
--
-- public.product_cost_history  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; product_id uuid NOT NULL; cost numeric(14,4); effective_from timestamp with time zone NOT NULL DEFAULT clock_timestamp(); source text NOT NULL; created_by uuid
--   constraints: product_cost_history_cost_check: CHECK ((cost >= (0)::numeric)) | product_cost_history_pkey: PRIMARY KEY (id) | product_cost_history_tenant_id_product_id_fkey: FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE CASCADE
--   índices: CREATE INDEX product_cost_history_lookup_idx ON public.product_cost_history USING btree (tenant_id, product_id, effective_from DESC) | CREATE UNIQUE INDEX product_cost_history_one_backfill ON public.product_cost_history USING btree (tenant_id, product_id) WHERE (source = 'backfill'::text) | CREATE UNIQUE INDEX product_cost_history_pkey ON public.product_cost_history USING btree (id)
--   policies: product_cost_history_finance_read [PERMISSIVE SELECT authenticated] USING has_store_permission(tenant_id, 'view_finances'::text) CHECK -
--   triggers: -
--
-- public.categories  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; name character varying(128) NOT NULL; description text; image_url text; display_order integer NOT NULL DEFAULT 0; is_active boolean NOT NULL DEFAULT true; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); is_demo boolean NOT NULL DEFAULT false; station text; color text
--   constraints: categories_pkey: PRIMARY KEY (id) | categories_station_check: CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text])))) | categories_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX categories_pkey ON public.categories USING btree (id) | CREATE INDEX idx_categories_demo ON public.categories USING btree (tenant_id, is_demo) | CREATE INDEX idx_categories_tenant ON public.categories USING btree (tenant_id, is_active)
--   policies: categories_admin_manage [PERMISSIVE ALL public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK - | categories_staff_select [PERMISSIVE SELECT public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text])) CHECK - | categories_waiter_select [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text]) CHECK - | entrega1_categories_delete [RESTRICTIVE DELETE authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK - | entrega1_categories_insert [RESTRICTIVE INSERT authenticated] USING - CHECK has_store_permission(tenant_id, 'manage_catalog'::text) | entrega1_categories_permission [RESTRICTIVE UPDATE authenticated] USING has_store_permission(tenant_id, 'manage_catalog'::text) CHECK has_store_permission(tenant_id, 'manage_catalog'::text)
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres,anon=r/postgres}
--
-- public.pdv_returns  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}  produção: AUSENTE (chega com o pacote)
--   colunas: id uuid NOT NULL; tenant_id uuid NOT NULL; order_id uuid NOT NULL; session_id uuid NOT NULL; operator_id uuid NOT NULL; self_authorized boolean NOT NULL; kind text NOT NULL; reason text NOT NULL; total_amount numeric(14,2) NOT NULL; refunds jsonb NOT NULL; approval_id uuid; approved_by uuid NOT NULL; client_key uuid NOT NULL; request jsonb NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_returns_approval_id_fkey: FOREIGN KEY (approval_id) REFERENCES pdv_approvals(id) | pdv_returns_approval_id_key: UNIQUE (approval_id) | pdv_returns_check: CHECK ((((length(reason) >= 3) AND (length(reason) <= 160)) AND (reason ~ '^(Arrependimento|Defeito|Produto errado|Troca|Vencido|Outro: .+)$'::text) AND ((reason = 'Troca'::text) = (kind = 'EXCHANGE'::text)))) | pdv_returns_check1: CHECK (((self_authorized = (approved_by = operator_id)) AND (self_authorized = (approval_id IS NULL)))) | pdv_returns_kind_check: CHECK ((kind = ANY (ARRAY['RETURN'::text, 'EXCHANGE'::text]))) | pdv_returns_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_returns_pkey: PRIMARY KEY (id) | pdv_returns_session_id_fkey: FOREIGN KEY (session_id) REFERENCES pdv_cash_sessions(id) | pdv_returns_tenant_id_client_key_key: UNIQUE (tenant_id, client_key) | pdv_returns_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_returns_total_amount_check: CHECK ((total_amount >= (0)::numeric))
--   índices: CREATE UNIQUE INDEX pdv_returns_approval_id_key ON public.pdv_returns USING btree (approval_id) | CREATE INDEX pdv_returns_order_idx ON public.pdv_returns USING btree (order_id) | CREATE UNIQUE INDEX pdv_returns_pkey ON public.pdv_returns USING btree (id) | CREATE INDEX pdv_returns_session_idx ON public.pdv_returns USING btree (session_id, created_at) | CREATE UNIQUE INDEX pdv_returns_tenant_id_client_key_key ON public.pdv_returns USING btree (tenant_id, client_key)
--   policies: pdv_returns_read [PERMISSIVE SELECT authenticated] USING (((operator_id = auth.uid()) AND private.pdv_own_return_session(tenant_id, session_id)) OR ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean) CHECK -
--   triggers: CREATE TRIGGER immutable BEFORE DELETE OR UPDATE OR TRUNCATE ON public.pdv_returns FOR EACH STATEMENT EXECUTE FUNCTION _pdv_cash_movements_immutable()
--
-- public.pdv_return_items  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}  produção: AUSENTE (chega com o pacote)
--   colunas: return_id uuid NOT NULL; order_item_id uuid NOT NULL; product_id uuid NOT NULL; quantity numeric(14,3) NOT NULL; amount numeric(14,2) NOT NULL; restocked boolean NOT NULL; damaged_reason text
--   constraints: pdv_return_items_amount_check: CHECK ((amount >= (0)::numeric)) | pdv_return_items_check: CHECK ((restocked = (damaged_reason IS NULL))) | pdv_return_items_order_item_id_fkey: FOREIGN KEY (order_item_id) REFERENCES order_items(id) | pdv_return_items_pkey: PRIMARY KEY (return_id, order_item_id) | pdv_return_items_quantity_check: CHECK ((quantity > (0)::numeric)) | pdv_return_items_return_id_fkey: FOREIGN KEY (return_id) REFERENCES pdv_returns(id)
--   índices: CREATE INDEX pdv_return_items_line_idx ON public.pdv_return_items USING btree (order_item_id) | CREATE UNIQUE INDEX pdv_return_items_pkey ON public.pdv_return_items USING btree (return_id, order_item_id)
--   policies: pdv_return_items_read [PERMISSIVE SELECT authenticated] USING (EXISTS ( SELECT
   FROM pdv_returns r
  WHERE (r.id = pdv_return_items.return_id))) CHECK -
--   triggers: CREATE TRIGGER immutable BEFORE DELETE OR UPDATE OR TRUNCATE ON public.pdv_return_items FOR EACH STATEMENT EXECUTE FUNCTION _pdv_cash_movements_immutable()
--
-- public.customers  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; name character varying(255) NOT NULL; phone character varying(32) NOT NULL; email character varying(255); origin character varying(32) NOT NULL DEFAULT 'direct'::character varying; total_orders integer NOT NULL DEFAULT 0; ltv_amount numeric(10,2) NOT NULL DEFAULT 0.00; first_order_date date; last_order_date date; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); user_id uuid; cpf character varying(11)
--   constraints: customers_cpf_digits: CHECK (((cpf IS NULL) OR ((cpf)::text ~ '^[0-9]{11}$'::text))) | customers_ltv_amount_check: CHECK ((ltv_amount >= (0)::numeric)) | customers_origin_check: CHECK (((origin)::text = ANY ((ARRAY['qr_code'::character varying, 'whatsapp'::character varying, 'instagram'::character varying, 'direct'::character varying, 'marketplace'::character varying, 'google'::character varying, 'indicacao'::character varying, 'direto'::character varying, 'outros'::character varying])::text[]))) | customers_pkey: PRIMARY KEY (id) | customers_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | customers_tenant_id_id_key: UNIQUE (tenant_id, id) | customers_user_id_fkey: FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL
--   índices: CREATE UNIQUE INDEX customers_pkey ON public.customers USING btree (id) | CREATE UNIQUE INDEX customers_tenant_id_id_key ON public.customers USING btree (tenant_id, id) | CREATE INDEX idx_customers_tenant_phone ON public.customers USING btree (tenant_id, phone) | CREATE INDEX idx_customers_tenant_user ON public.customers USING btree (tenant_id, user_id) | CREATE UNIQUE INDEX uq_customers_tenant_user ON public.customers USING btree (tenant_id, user_id) WHERE (user_id IS NOT NULL)
--   policies: customers_self_select [PERMISSIVE SELECT public] USING (user_id = auth.uid()) CHECK - | customers_self_update [PERMISSIVE UPDATE public] USING (user_id = auth.uid()) CHECK (user_id = auth.uid()) | customers_staff_manage [PERMISSIVE ALL public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK - | customers_staff_select [PERMISSIVE SELECT public] USING (is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text])) CHECK - | entrega1_customers_minimize [RESTRICTIVE SELECT authenticated] USING (_store_caller_role(tenant_id) IS DISTINCT FROM 'KITCHEN'::text) CHECK -
--   triggers: CREATE TRIGGER customer_crm_protect_app_customer_fields BEFORE DELETE OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION _customer_crm_protect_app_customer_fields() | CREATE TRIGGER customer_crm_seed_profile AFTER INSERT ON public.customers FOR EACH ROW EXECUTE FUNCTION _customer_crm_seed_profile() | CREATE TRIGGER legal_customer_registration BEFORE INSERT OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | CREATE TRIGGER payment_customer_row_erasure BEFORE DELETE OR UPDATE OF user_id ON public.customers FOR EACH ROW EXECUTE FUNCTION _payment_customer_erasure() | CREATE TRIGGER trg_check_customer_self_update BEFORE UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION check_customer_self_update() | CREATE TRIGGER trg_customers_block_anonymous BEFORE INSERT OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres}
--
-- public.tenant_users  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); user_id uuid NOT NULL; tenant_id uuid; role_id character varying(32) NOT NULL; status character varying(32) NOT NULL DEFAULT 'ACTIVE'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tenant_users_pkey: PRIMARY KEY (id) | tenant_users_role_id_fkey: FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE RESTRICT | tenant_users_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'INVITED'::character varying, 'PENDING'::character varying, 'INACTIVE'::character varying])::text[]))) | tenant_users_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tenant_users_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE | tenant_users_user_id_tenant_id_key: UNIQUE (user_id, tenant_id)
--   índices: CREATE INDEX idx_tenant_users_tenant ON public.tenant_users USING btree (tenant_id) | CREATE INDEX idx_tenant_users_user ON public.tenant_users USING btree (user_id) | CREATE UNIQUE INDEX tenant_users_pkey ON public.tenant_users USING btree (id) | CREATE UNIQUE INDEX tenant_users_user_id_tenant_id_key ON public.tenant_users USING btree (user_id, tenant_id) | CREATE UNIQUE INDEX uq_tenant_users_global_user ON public.tenant_users USING btree (user_id) WHERE (tenant_id IS NULL)
--   policies: entrega1_members_read [RESTRICTIVE SELECT authenticated] USING ((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text)) CHECK - | tenant_users_select_scope [PERMISSIVE SELECT public] USING ((user_id = auth.uid()) OR is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text])) CHECK -
--   triggers: CREATE TRIGGER garcom_v3_membership_revoked AFTER UPDATE OF role_id, status ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION _garcom_v3_membership_revoked() | CREATE TRIGGER trg_driver_locations_clear_link AFTER DELETE OR UPDATE OF status, role_id, tenant_id, user_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_driver_locations_clear_on_link() | CREATE TRIGGER trg_tenant_users_no_driver_staff BEFORE INSERT OR UPDATE OF user_id, tenant_id, role_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_tenant_users_no_driver_staff()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- === DEFINIÇÕES COMPLETAS (staging) ===

-- public._pdv_sale_cost()
CREATE OR REPLACE FUNCTION public._pdv_sale_cost()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    SELECT p.cost_price INTO NEW.unit_cost
      FROM public.orders o JOIN public.products p ON p.tenant_id=o.tenant_id
     WHERE o.id=NEW.order_id AND o.cash_session_id IS NOT NULL AND o.origin='pos'
       AND p.id=NEW.product_id;
    RETURN NEW;
EXCEPTION WHEN numeric_value_out_of_range THEN
    RAISE EXCEPTION 'INVALID_COST: custo do produto fora do limite para a venda.';
END $function$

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

-- public.report_stock(uuid,timestamptz,timestamptz,jsonb)
CREATE OR REPLACE FUNCTION public.report_stock(p_tenant uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_filters jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF auth.uid() IS NULL OR (public.has_store_permission(p_tenant,'view_reports')) IS NOT TRUE THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;

 IF jsonb_typeof(p_filters) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS(SELECT FROM jsonb_each(p_filters) WHERE NOT CASE
 WHEN key='page' THEN jsonb_typeof(value)='number' AND value::text ~ '^[1-9][0-9]{0,8}$'
 WHEN jsonb_typeof(value)<>'string' THEN false
 WHEN key IN ('category_id','product_id','location_id') THEN p_filters->>key ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
 WHEN key='status' THEN p_filters->>key IN ('OUT_OF_STOCK','BELOW_MINIMUM','OK')
 WHEN key='movement_group' THEN p_filters->>key IN ('ENTRY','SALE','LOSS','RETURN','ADJUSTMENT','TRANSFER')
 ELSE false END) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 RETURN (WITH all_rows AS (SELECT * FROM private.e28_balances(p_tenant)),
 balances AS (
 SELECT * FROM all_rows WHERE (NOT p_filters?'product_id' OR id=(p_filters->>'product_id')::uuid)
 AND (NOT p_filters?'category_id' OR category_id=(p_filters->>'category_id')::uuid)
 AND (NOT p_filters?'location_id' OR location_id=(p_filters->>'location_id')::uuid)
 AND (NOT p_filters?'status' OR (active AND (status=p_filters->>'status' OR
 (p_filters->>'status'='BELOW_MINIMUM' AND available<=min_stock))))
 ), movements AS (
 SELECT m.product_id,m.location_id,m.created_at,m.created_at>=p_from AS current_period,
 private.e28_group(m.type) grp,CASE WHEN private.e28_group(m.type)='ADJUSTMENT' THEN m.quantity ELSE abs(m.quantity) END qty,
 coalesce(b.cost_price,0) cost
 FROM public.inventory_movements m JOIN balances b ON b.active AND b.id=m.product_id AND b.location_id=m.location_id
 WHERE m.tenant_id=p_tenant AND m.created_at>=p_from-(p_to-p_from) AND m.created_at<p_to
 AND m.type NOT IN ('OPENING_BALANCE','RESERVATION')
 AND (NOT p_filters?'movement_group' OR private.e28_group(m.type)=p_filters->>'movement_group')
 ), recent AS (SELECT * FROM movements WHERE current_period),
 sold AS (
 SELECT product_id,location_id,sum(qty) sold_qty FROM recent WHERE grp='SALE' GROUP BY product_id,location_id
 ), products AS (
 SELECT b.*,coalesce(s.sold_qty,0) sold_qty,greatest(b.available,0)*extract(epoch FROM p_to-p_from)/86400/nullif(s.sold_qty,0) coverage_days,
 (SELECT max(created_at) FROM public.inventory_movements m WHERE m.tenant_id=p_tenant AND m.product_id=b.id AND m.location_id=b.location_id) last_movement_at
 FROM balances b LEFT JOIN sold s ON s.product_id=b.id AND s.location_id=b.location_id WHERE active
 ), totals AS (
 SELECT period,
 coalesce(sum(qty) FILTER(WHERE grp='ENTRY'),0) entries_qty,
 coalesce(sum(qty) FILTER(WHERE grp='SALE'),0) sales_qty,
 coalesce(sum(qty) FILTER(WHERE grp='LOSS'),0) losses_qty,
 coalesce(sum(qty) FILTER(WHERE grp='RETURN'),0) returns_qty,
 coalesce(sum(qty) FILTER(WHERE grp='ADJUSTMENT'),0) adjustments_qty,
 coalesce(sum(qty*cost) FILTER(WHERE grp='LOSS'),0) losses_value
 FROM (VALUES(true),(false)) v(period) LEFT JOIN movements ON current_period=period GROUP BY period
 ), config AS (SELECT CASE WHEN p_to-p_from<=interval '48 hours' THEN 'hour' ELSE 'day' END grain),
 buckets AS (
 SELECT date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') stamp,
 coalesce(sum(qty) FILTER(WHERE grp='ENTRY'),0) entries,
 coalesce(sum(qty) FILTER(WHERE grp='SALE'),0) sales,
 coalesce(sum(qty) FILTER(WHERE grp='LOSS'),0) losses FROM recent,config GROUP BY 1
 ), series AS (
 SELECT slot AS stamp,coalesce(entries,0) entries,coalesce(sales,0) sales,coalesce(losses,0) losses
 FROM config CROSS JOIN LATERAL generate_series(
 date_trunc(grain,p_from AT TIME ZONE 'America/Sao_Paulo'),
 date_trunc(grain,(p_to-interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
 CASE WHEN grain='hour' THEN interval '1 hour' ELSE interval '1 day' END) slot
 LEFT JOIN buckets ON stamp=slot WHERE EXISTS(SELECT FROM buckets)
 ), groups AS (SELECT grp,sum(abs(qty)) qty FROM recent GROUP BY grp HAVING sum(abs(qty))>0),
 critical AS (SELECT * FROM products WHERE available<=min_stock ORDER BY available/nullif(min_stock,0) NULLS FIRST,id,location_id LIMIT 10),
 page AS (SELECT * FROM products ORDER BY name,id,location_id LIMIT 50 OFFSET (coalesce((p_filters->>'page')::bigint,1)-1)*50)
 SELECT jsonb_build_object('kpis',(to_jsonb(a)-'period')||jsonb_build_object(
 -- O dashboard inclui inativos somente no valor patrimonial.
 'inventory_value',(SELECT coalesce(sum(value),0) FROM balances),
 'active_skus',count(DISTINCT id),'below_minimum',count(*) FILTER(WHERE available<=min_stock),
 'out_of_stock',count(*) FILTER(WHERE available<=0),'coverage_days',avg(coverage_days)),
 'count',count(id),'delta',jsonb_build_object(
 'entries_qty',100*(a.entries_qty-z.entries_qty)/nullif(abs(z.entries_qty),0),
 'sales_qty',100*(a.sales_qty-z.sales_qty)/nullif(abs(z.sales_qty),0),
 'losses_qty',100*(a.losses_qty-z.losses_qty)/nullif(abs(z.losses_qty),0),
 'returns_qty',100*(a.returns_qty-z.returns_qty)/nullif(abs(z.returns_qty),0),
 'adjustments_qty',100*(a.adjustments_qty-z.adjustments_qty)/nullif(abs(z.adjustments_qty),0)),
 'grain',(SELECT grain FROM config),'series',coalesce((SELECT jsonb_agg(series ORDER BY stamp) FROM series),'[]'),
 'by_group',coalesce((SELECT jsonb_object_agg(grp,qty) FROM groups),'{}'),
 'critical',coalesce((SELECT jsonb_agg(critical) FROM critical),'[]'),
 'products',coalesce((SELECT jsonb_agg(page) FROM page),'[]'),
 'options',(SELECT jsonb_build_object('category_id',jsonb_object_agg(category_id,category) FILTER(WHERE category IS NOT NULL),
 'product_id',jsonb_object_agg(id,name),'location_id',jsonb_object_agg(location_id,location)) FROM all_rows WHERE active))
 FROM totals a CROSS JOIN totals z LEFT JOIN products ON true WHERE a.period AND NOT z.period GROUP BY a,z,a.entries_qty,a.sales_qty,a.losses_qty,a.returns_qty,a.adjustments_qty,z.entries_qty,z.sales_qty,z.losses_qty,z.returns_qty,z.adjustments_qty);

END $function$

;

-- public.e23_channel(uuid,uuid,uuid,text,text)
CREATE OR REPLACE FUNCTION public.e23_channel(totem uuid, waiter uuid, tab_id uuid, origin text, fulfillment text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 SELECT CASE WHEN totem IS NOT NULL THEN 'TOTEM'
 WHEN waiter IS NOT NULL OR fulfillment='DINE_IN' OR tab_id IS NOT NULL THEN 'MESA'
 WHEN origin='pos' THEN 'BALCAO_PDV'
 WHEN fulfillment='DELIVERY' THEN 'DELIVERY'
 WHEN fulfillment='PICKUP' THEN 'RETIRADA' ELSE 'OUTROS' END
$function$

;

-- public.get_tenant_reports_summary(uuid,timestamptz,timestamptz)
CREATE OR REPLACE FUNCTION public.get_tenant_reports_summary(p_tenant_id uuid, p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_result JSONB;
    v_total_orders INT := 0;
    v_total_revenue NUMERIC(10,2) := 0.00;
    v_average_ticket NUMERIC(10,2) := 0.00;
    v_active_customers INT := 0;
    v_daily_sales JSONB;
    v_top_products JSONB;
    v_sales_by_category JSONB;
BEGIN IF NOT public.has_store_permission(p_tenant_id,'view_reports') THEN RAISE EXCEPTION 'FORBIDDEN: sem permissão para esta operação.' USING ERRCODE='42501'; END IF;
    -- 1. Validação de autenticação
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Acesso negado: usuário não autenticado.';
    END IF;

    -- 2. Validação estrita de Tenant Isolation e Permissões (OWNER, MANAGER, ou CEO/SUPER_ADMIN)
    IF NOT public.has_tenant_role(v_user_id, p_tenant_id, ARRAY['OWNER', 'MANAGER']) THEN
        RAISE EXCEPTION 'Permissão negada: você não possui acesso aos relatórios deste estabelecimento.';
    END IF;

    -- 3. Agregação de Pedidos Válidos (status != 'CANCELLED')
    SELECT 
        COUNT(id),
        COALESCE(SUM(total_amount), 0.00),
        COUNT(DISTINCT customer_id)
    INTO 
        v_total_orders,
        v_total_revenue,
        v_active_customers
    FROM (SELECT * FROM public.orders WHERE NOT awaiting_online_payment)
    WHERE tenant_id = p_tenant_id
      AND status != 'CANCELLED'
      AND created_at >= p_start_date
      AND created_at < p_end_date;

    -- Cálculo seguro de Ticket Médio (evita divisão por zero)
    IF v_total_orders > 0 THEN
        v_average_ticket := ROUND(v_total_revenue / v_total_orders, 2);
    ELSE
        v_average_ticket := 0.00;
    END IF;

    -- 4. Evolução Diária das Vendas (somente pedidos válidos)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'date', order_day::TEXT,
                'orderCount', order_cnt,
                'revenue', total_sum
            )
            ORDER BY order_day ASC
        ),
        '[]'::jsonb
    )
    INTO v_daily_sales
    FROM (
        SELECT 
            DATE(created_at) as order_day,
            COUNT(id) as order_cnt,
            COALESCE(SUM(total_amount), 0.00) as total_sum
        FROM (SELECT * FROM public.orders WHERE NOT awaiting_online_payment)
        WHERE tenant_id = p_tenant_id
          AND status != 'CANCELLED'
          AND created_at >= p_start_date
          AND created_at < p_end_date
        GROUP BY DATE(created_at)
    ) day_sub;

    -- 5. Top 5 Produtos Mais Vendidos (agrupado por product_id e ordenado por faturamento DESC)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'productId', product_id,
                'productName', product_name,
                'quantitySold', trim_scale(qty_sum),
                'revenue', revenue_sum
            )
            ORDER BY revenue_sum DESC
        ),
        '[]'::jsonb
    )
    INTO v_top_products
    FROM (
        SELECT 
            oi.product_id,
            MAX(oi.product_name) as product_name,
            COALESCE(SUM(oi.quantity), 0) as qty_sum,
            COALESCE(SUM(oi.total_price), 0.00) as revenue_sum
        FROM public.order_items oi
        JOIN (SELECT * FROM public.orders WHERE NOT awaiting_online_payment) o ON o.id = oi.order_id
        WHERE o.tenant_id = p_tenant_id
          AND o.status != 'CANCELLED'
          AND o.created_at >= p_start_date
          AND o.created_at < p_end_date
        GROUP BY oi.product_id
        ORDER BY revenue_sum DESC
        LIMIT 5
    ) tp_sub;

    -- 6. Vendas por Categoria (relacionamento order_items -> products -> categories)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'categoryId', cat_id,
                'categoryName', cat_name,
                'quantitySold', trim_scale(qty_sum),
                'revenue', revenue_sum,
                'percentage', CASE 
                    WHEN v_total_revenue > 0 THEN ROUND((revenue_sum / v_total_revenue) * 100, 1)
                    ELSE 0.0
                END
            )
            ORDER BY revenue_sum DESC
        ),
        '[]'::jsonb
    )
    INTO v_sales_by_category
    FROM (
        SELECT 
            COALESCE(c.id::TEXT, 'uncategorized') as cat_id,
            COALESCE(c.name, 'Geral / Sem Categoria') as cat_name,
            COALESCE(SUM(oi.quantity), 0) as qty_sum,
            COALESCE(SUM(oi.total_price), 0.00) as revenue_sum
        FROM public.order_items oi
        JOIN (SELECT * FROM public.orders WHERE NOT awaiting_online_payment) o ON o.id = oi.order_id
        LEFT JOIN public.products p ON p.id = oi.product_id
        LEFT JOIN public.categories c ON c.id = p.category_id
        WHERE o.tenant_id = p_tenant_id
          AND o.status != 'CANCELLED'
          AND o.created_at >= p_start_date
          AND o.created_at < p_end_date
        GROUP BY c.id, c.name
        ORDER BY revenue_sum DESC
        LIMIT 6
    ) cat_sub;

    -- 7. Montagem do Objeto Final
    v_result := jsonb_build_object(
        'totalOrders', v_total_orders,
        'totalRevenue', v_total_revenue,
        'averageTicket', v_average_ticket,
        'activeCustomers', v_active_customers,
        'dailySales', v_daily_sales,
        'topProducts', v_top_products,
        'salesByCategory', v_sales_by_category,
        'startDate', p_start_date,
        'endDate', p_end_date
    );

    RETURN v_result;
END;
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

-- public.stock_receive_incoming(uuid,uuid)
CREATE OR REPLACE FUNCTION public.stock_receive_incoming(p_incoming_id uuid, p_location_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_incoming public.stock_incoming%ROWTYPE; v_result jsonb;
BEGIN
    SELECT * INTO v_incoming FROM public.stock_incoming WHERE id = p_incoming_id FOR UPDATE;
    IF NOT FOUND OR NOT public._stock_staff(v_incoming.tenant_id) THEN
        RAISE EXCEPTION 'STOCK_INCOMING_NOT_FOUND' USING ERRCODE = '42501';
    END IF;
    IF v_incoming.status <> 'CONFIRMED' THEN RAISE EXCEPTION 'STOCK_INCOMING_NOT_PENDING'; END IF;
    v_result := public.stock_record_movement(v_incoming.tenant_id, v_incoming.product_id, p_location_id,
        'RECEIPT', v_incoming.quantity, 'Recebimento de compra confirmada',
        v_incoming.supplier_reference, NULL, NULL, v_incoming.unit_cost);
    UPDATE public.stock_incoming SET status = 'RECEIVED', received_at = now() WHERE id = p_incoming_id;
    RETURN v_result;
END
$function$

;

-- public.pdv_save_catalog_product(uuid,uuid,jsonb,text[])
CREATE OR REPLACE FUNCTION public.pdv_save_catalog_product(p_tenant_id uuid, p_product_id uuid, p_fields jsonb, p_extra_codes text[])
 RETURNS products
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
    current_product public.products;
    fields public.products;
BEGIN
    IF NOT public.has_store_permission(p_tenant_id, 'manage_catalog') THEN
        RAISE EXCEPTION 'FORBIDDEN: sem permissão para editar o catálogo.' USING ERRCODE = '42501';
    END IF;

    IF p_product_id IS NOT NULL THEN
        SELECT * INTO current_product FROM public.products
        WHERE tenant_id = p_tenant_id AND id = p_product_id FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'NOT_FOUND: produto não encontrado.';
        END IF;
    END IF;

    fields := jsonb_populate_record(current_product, p_fields);
    IF (p_product_id IS NULL OR fields.unit IS DISTINCT FROM current_product.unit)
        AND (fields.unit IS NULL OR fields.unit NOT IN ('un', 'kg', 'g')) THEN
        RAISE EXCEPTION 'INVALID_UNIT: selecione unidade, quilograma ou grama.';
    END IF;
    IF fields.category_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.categories WHERE id = fields.category_id AND tenant_id = p_tenant_id
    ) THEN
        RAISE EXCEPTION 'INVALID_CATEGORY: selecione uma categoria desta loja.';
    END IF;

    IF p_product_id IS NULL THEN
        INSERT INTO public.products (
            tenant_id, category_id, name, description, price, promotional_price, cost_price, sku,
            image_url, is_active, is_featured, stock_quantity, min_stock_alert, unit,
            stock_is_resale, sold_by_weight, scale_plu, barcode
        ) VALUES (
            p_tenant_id, fields.category_id, fields.name, fields.description, fields.price,
            fields.promotional_price, fields.cost_price, fields.sku, fields.image_url,
            fields.is_active, fields.is_featured, fields.stock_quantity, fields.min_stock_alert,
            fields.unit, fields.stock_is_resale, fields.sold_by_weight, fields.scale_plu, fields.barcode
        ) RETURNING * INTO current_product;
    ELSE
        DELETE FROM public.product_barcodes
        WHERE tenant_id = p_tenant_id AND product_id = p_product_id
          AND NOT (code = ANY(p_extra_codes));

        UPDATE public.products
        SET category_id = fields.category_id, name = fields.name, description = fields.description,
            price = fields.price, promotional_price = fields.promotional_price, cost_price = fields.cost_price,
            sku = fields.sku, image_url = fields.image_url, is_active = fields.is_active,
            is_featured = fields.is_featured, min_stock_alert = fields.min_stock_alert, unit = fields.unit,
            stock_is_resale = fields.stock_is_resale, sold_by_weight = fields.sold_by_weight,
            scale_plu = fields.scale_plu, barcode = fields.barcode, is_demo = false, updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = p_product_id
        RETURNING * INTO current_product;
    END IF;

    INSERT INTO public.product_barcodes (tenant_id, product_id, code)
    SELECT p_tenant_id, current_product.id, extra.code
    FROM unnest(p_extra_codes) AS extra(code)
    WHERE NOT EXISTS (
        SELECT 1 FROM public.product_barcodes b
        WHERE b.tenant_id = p_tenant_id AND b.product_id = current_product.id AND b.code = extra.code
    );
    RETURN current_product;
END;
$function$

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

-- PRODUÇÃO: public._store_role_defaults(text) DIFERENTE:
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
