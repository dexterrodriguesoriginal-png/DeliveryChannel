-- E27 (Comissão): definições vivas lidas do STAGING (xpplivujnumamospioto) e PRODUÇÃO (qjmhlbipmwobnuctzpft) em 14/12/2026, após E6..E23 + E26 no staging.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=AUSENTE = chega com o pacote E6..E26. prod=MESMO = md5 igual. prod=DIFERENTE = existe com outro texto.
-- A E27 NÃO deve alterar nenhuma função/view/tabela/policy existente (só CRIAR commission_rules, report_commission e RPCs novas de regra). Se achar que precisa alterar, PARE e explique no PR.
-- Se mesmo assim houver patch: guarda por md5 normalizado + texto original exato (com \r) em private.pdv_e27_restore + rollback byte-idêntico + PGlite LF e CRLF.
-- NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen').
-- Permissões vivas (ver _store_role_defaults/_store_user_permission abaixo): view_reports = OWNER e MANAGER (CASHIER não); view_finances = SOMENTE OWNER
--   (_store_user_permission bloqueia view_finances/manage_subscription para qualquer papel ≠ OWNER, mesmo com store_role_permissions).
-- PRODUÇÃO ainda não tem E6..E26 (ordem do pacote: E6 -> E9 -> E10 -> E16 -> E17 -> E15 -> E18 -> E21 -> E22 -> E23 -> E26 -> E27). Produção: última migração 20261208000900. Staging: última 20261221000100 (E26).
-- Fuso do banco: UTC nos dois ambientes; agrupar/datar com AT TIME ZONE 'America/Sao_Paulo' explicitamente. Vigência (valid_from/valid_to) é DATA local de São Paulo.
--
-- ATENÇÃO — atribuição de funcionário: a E23 (report_sales, ranking de operadores) usa coalesce(o.operator_id, o.waiter_id) AS staff. Use EXATAMENTE a mesma regra
--   para a comissão bater com o ranking da aba Vendas. orders.operator_id = PDV (E6); orders.waiter_id = garçom/mesa/comanda. Totem/delivery sem ambos = "sem funcionário".
-- ATENÇÃO — venda válida (igual report_sales/get_tenant_reports_summary): o.status<>'CANCELLED' AND NOT o.awaiting_online_payment, por o.created_at em [p_from,p_to).
-- ATENÇÃO — valores: orders.subtotal (itens), orders.discount (desconto do pedido), orders.delivery_fee, orders.total_amount (= subtotal - discount + delivery_fee).
--   Base NET_SALES = total_amount - delivery_fee (líquido, desconto abatido, sem taxa de entrega); GROSS = subtotal; include_delivery_fee soma delivery_fee.
--   order_items.discount_amount é desconto por item já refletido em total_price/subtotal. order_items.unit_cost é da E29 — NÃO use.
-- ATENÇÃO — devoluções: public.pdv_returns (total_amount, created_at, order_id, kind RETURN|EXCHANGE) + public.pdv_return_items (amount por item).
--   Devolução abate a comissão do MESMO funcionário do pedido original, no período de pdv_returns.created_at, com o % vigente na data da VENDA original.
--   report_sales usa pdv_returns.total_amount como "returns" — use o mesmo valor. pdv_returns NÃO existe em produção até o pacote (chega com E21).
-- ATENÇÃO — papel para regra "por função": tenant_users.role_id (OWNER, MANAGER, CASHIER, WAITER, OPERATOR, KITCHEN, DELIVERY_MANAGER, DRIVER; ver public.roles).
--   staff_profiles.role é texto de exibição — não use para precedência. Nome/avatar: _pdv_operator_name(tenant,user) e staff_profiles.avatar_url por (tenant_id,user_id).
--
-- === DADOS REAIS ===
-- staging: {"orders":122,"by_origin":{"pos":7,"storefront":102,"storefront_promo":13},"by_status":{"READY":13,"PENDING":67,"CANCELLED":11,"CONFIRMED":8,"DELIVERED":19,"WAITING_FOR_DRIVER":4},"orders_both":0,"staff_roles":{"WAITER":1,"CASHIER":6,"MANAGER":3},"orders_waiter":0,"last_migration":"20261221000100","staff_profiles":10,"orders_operator":0,"tenant_user_roles":{"OWNER":2,"DRIVER":2,"WAITER":1,"CASHIER":7,"MANAGER":4,"OPERATOR":1},"commission_objects":0,"store_role_permissions":0}
-- produção: {"orders":51,"by_origin":{"pos":2,"direct":2,"qr_code":33,"storefront":14},"by_status":{"READY":1,"PENDING":10,"CANCELLED":18,"CONFIRMED":1,"DELIVERED":20,"PREPARING":1},"orders_both":0,"staff_roles":null,"orders_waiter":1,"last_migration":"20261208000900","staff_profiles":0,"orders_operator":0,"tenant_user_roles":{"OWNER":6,"DRIVER":4,"WAITER":2},"commission_objects":0,"store_role_permissions":1}
-- Ou seja: NENHUM pedido com operator_id/waiter_id no staging e só 1 (waiter) em produção; nenhum objeto de comissão existe. Testes criam os próprios dados; o frontend precisa de estado vazio amigável.
--
-- DIFERENÇAS DE COLUNA staging × produção (nome/tipo): orders = nenhuma (operator_id, waiter_id, register_id, cash_session_id já existem nos dois; só ordem/defaults diferem);
--   order_items: unit_cost só no staging (NÃO use). pdv_returns/pdv_return_items: só staging (chegam com a E21 no pacote).
--   ACLs com service_role diferem (staging Dxtm × produção arwdDxtm) — irrelevante: a E27 revoga service_role das funções novas e não muda ACL de tabela existente.
--
-- === FUNÇÕES (só leitura/reuso; NÃO alterar) ===
-- public.report_sales(uuid,timestamptz,timestamptz,jsonb)  md5=74d6cf019b9b9267f227128503757683  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.report_cash(uuid,timestamptz,timestamptz,jsonb)  md5=1b02727502d6579622e436eaf98752d1  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.get_tenant_reports_summary(uuid,timestamptz,timestamptz)  md5=cbd792c0319be7b26d5e717d751bc752  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- public._store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=DIFERENTE (md5 prod=a86ebfbcb10dad04fa2f8994fe8c058d)  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._store_caller_role(uuid)  md5=e64b4bf5b27da874e38062a041659687  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._pdv_operator_name(uuid,uuid)  md5=e003aac862fa1da5c876d2d517e1886b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._pdv_is_manager(uuid)  md5=548b2df832b12baa339b2061b775ca1a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public._store_tool_enabled(uuid,text)  md5=5523ace5a909ddd2731a67b463836573  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- public.e23_channel(uuid,uuid,uuid,text,text)  md5=e7f83b25d08f4e4c0e7339a2d84c0652  crlf=false  prod=AUSENTE  secdef=false  acl={postgres=X/postgres}
--
-- === TABELAS (colunas, constraints, índices, policies, triggers, acl) ===
--
-- public.orders  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; customer_id uuid; driver_id uuid; order_number integer NOT NULL DEFAULT nextval('orders_order_number_seq'::regclass); customer_name character varying(255) NOT NULL; customer_phone character varying(32) NOT NULL; customer_email character varying(255); delivery_address text NOT NULL; address_details jsonb; subtotal numeric(10,2) NOT NULL; delivery_fee numeric(10,2) NOT NULL DEFAULT 0.00; discount numeric(10,2) NOT NULL DEFAULT 0.00; total_amount numeric(10,2) NOT NULL; payment_method character varying(32) NOT NULL; payment_status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; fulfillment_type character varying(32) NOT NULL DEFAULT 'DELIVERY'::character varying; status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; notes text; origin character varying(32) NOT NULL DEFAULT 'direct'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); prep_time_minutes integer; idempotency_key uuid; coupon_id uuid; coupon_code character varying(50); campaign_id uuid; card_id uuid; offer_id uuid; attribution_source character varying(16); store_delivery_share numeric(10,2); driver_payout numeric(10,2); driver_accepted_at timestamp with time zone; picked_up_at timestamp with time zone; delivered_at timestamp with time zone; tab_id uuid; round_no integer; ordered_by_session_id uuid; archived_at timestamp with time zone; archived_by uuid; awaiting_online_payment boolean NOT NULL DEFAULT false; waiter_id uuid; delivered_by uuid; totem_device_id uuid; operator_id uuid; register_id uuid; cash_session_id uuid; pdv_device_id uuid
--   constraints: orders_archive_state: CHECK ((((archived_at IS NULL) AND (archived_by IS NULL)) OR ((archived_at IS NOT NULL) AND (archived_by IS NOT NULL) AND ((status)::text = ANY ((ARRAY['CANCELLED'::character varying, 'DELIVERED'::character varying])::text[]))))) | orders_attribution_source_check: CHECK (((attribution_source IS NULL) OR ((attribution_source)::text = ANY ((ARRAY['CARD'::character varying, 'OFFER'::character varying, 'CAROUSEL'::character varying, 'COUPON'::character varying, 'DIRECT'::character varying])::text[])))) | orders_campaign_fk: FOREIGN KEY (tenant_id, campaign_id) REFERENCES campaigns(tenant_id, id) ON DELETE SET NULL (campaign_id) | orders_card_fk: FOREIGN KEY (tenant_id, card_id) REFERENCES campaign_cards(tenant_id, id) ON DELETE SET NULL (card_id) | orders_coupon_fk: FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id) ON DELETE SET NULL (coupon_id) | orders_customer_id_fkey: FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE SET NULL | orders_delivered_by_fkey: FOREIGN KEY (delivered_by) REFERENCES users(id) ON DELETE SET NULL | orders_delivery_fee_check: CHECK ((delivery_fee >= (0)::numeric)) | orders_dine_in_details_check: CHECK (((((fulfillment_type)::text = 'DINE_IN'::text) AND (tab_id IS NOT NULL) AND (round_no > 0)) OR (((fulfillment_type)::text <> 'DINE_IN'::text) AND (tab_id IS NULL) AND (round_no IS NULL) AND (ordered_by_session_id IS NULL)))) | orders_dine_in_session_tenant_fk: FOREIGN KEY (tenant_id, ordered_by_session_id) REFERENCES tab_sessions(tenant_id, id) ON DELETE SET NULL (ordered_by_session_id) | orders_dine_in_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | orders_discount_check: CHECK ((discount >= (0)::numeric)) | orders_driver_id_fkey: FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE SET NULL | orders_fee_split_nonneg: CHECK (((COALESCE(store_delivery_share, (0)::numeric) >= (0)::numeric) AND (COALESCE(driver_payout, (0)::numeric) >= (0)::numeric))) | orders_fulfillment_type_check: CHECK (((fulfillment_type)::text = ANY ((ARRAY['DELIVERY'::character varying, 'PICKUP'::character varying, 'DINE_IN'::character varying])::text[]))) | orders_offer_fk: FOREIGN KEY (tenant_id, offer_id) REFERENCES offers(tenant_id, id) ON DELETE SET NULL (offer_id) | orders_payment_method_check: CHECK (((payment_method)::text = ANY ((ARRAY['PIX'::character varying, 'CREDIT_CARD'::character varying, 'DEBIT_CARD'::character varying, 'CASH'::character varying])::text[]))) | orders_payment_status_check: CHECK (((payment_status)::text = ANY ((ARRAY['PENDING'::character varying, 'PAID'::character varying, 'PAYMENT_ON_DELIVERY'::character varying, 'REFUNDED'::character varying])::text[]))) | orders_pdv_cash_session_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | orders_pdv_device_fkey: FOREIGN KEY (pdv_device_id) REFERENCES pdv_devices(id) | orders_pdv_register_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) | orders_pkey: PRIMARY KEY (id) | orders_prep_time_minutes_check: CHECK (((prep_time_minutes IS NULL) OR ((prep_time_minutes >= 1) AND (prep_time_minutes <= 240)))) | orders_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying, 'READY'::character varying, 'WAITING_FOR_DRIVER'::character varying, 'OUT_FOR_DELIVERY'::character varying, 'DELIVERED'::character varying, 'CANCELLED'::character varying])::text[]))) | orders_subtotal_check: CHECK ((subtotal >= (0)::numeric)) | orders_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | orders_tenant_id_id_key: UNIQUE (tenant_id, id) | orders_total_amount_check: CHECK ((total_amount >= (0)::numeric)) | orders_total_consistency: CHECK ((total_amount = ((subtotal - discount) + delivery_fee))) | orders_totem_device_id_fkey: FOREIGN KEY (totem_device_id) REFERENCES totem_devices(id) ON DELETE SET NULL | orders_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--   índices: -
--   policies: -
--   triggers: CREATE TRIGGER aa_online_payment_transition_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('status') | CREATE TRIGGER ab_online_payment_flag_guard BEFORE UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('payment') | CREATE TRIGGER carousel_cancel_components AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _carousel_cancel_components() | CREATE TRIGGER delivery_order_tracking AFTER UPDATE OF status, delivered_at ON public.orders FOR EACH ROW EXECUTE FUNCTION _delivery_dispute_tracking_signal() | CREATE TRIGGER garcom_v3_order_total_guard BEFORE INSERT OR UPDATE OF tenant_id, tab_id, fulfillment_type, subtotal, status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_order_total_guard() | CREATE TRIGGER garcom_v3_order_tracking AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal() | CREATE TRIGGER guard_online_payment_status BEFORE UPDATE OF payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_online_payment_status() | CREATE TRIGGER legal_customer_checkout BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | CREATE TRIGGER online_payment_received_kitchen AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER online_payment_received_notify AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER orders_cancel_driver_offers AFTER UPDATE OF status, driver_id, awaiting_online_payment ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_cancel_driver_offers() | CREATE TRIGGER orders_dine_in_guard BEFORE INSERT ON public.orders FOR EACH ROW WHEN ((((new.fulfillment_type)::text = 'DINE_IN'::text) AND (new.tab_id IS NOT NULL))) EXECUTE FUNCTION _orders_dine_in_guard() | CREATE TRIGGER orders_module_enabled_guard BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_order_module_enabled() | CREATE TRIGGER orders_release_driver AFTER UPDATE OF status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_release_driver() | CREATE TRIGGER orders_set_waiter BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_set_waiter() | CREATE TRIGGER pdv_prevent_double_return BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.origin)::text = 'pos'::text) AND ((((new.status)::text = 'CANCELLED'::text) AND ((old.status)::text IS DISTINCT FROM (new.status)::text)) OR (((new.payment_status)::text = 'REFUNDED'::text) AND ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))))) EXECUTE FUNCTION private.pdv_prevent_double_return() | CREATE TRIGGER pr_b_orders_notify AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER salon_delivery_code_order_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_order_guard() | CREATE TRIGGER salon_order_create_delivery_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_create_delivery_code() | CREATE TRIGGER salon_order_pickup_call AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_pickup_call() | CREATE TRIGGER salon_order_seat AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_record_seat() | CREATE TRIGGER stock_order_reservation_lifecycle AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _stock_order_reservation_lifecycle() | CREATE TRIGGER trg_orders_a_fee_split BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_fee_split() | CREATE TRIGGER trg_orders_audit_changes AFTER UPDATE OF status, payment_status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_audit_changes() | CREATE TRIGGER trg_orders_before_delete_guard BEFORE DELETE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_before_delete_guard() | CREATE TRIGGER trg_orders_block_anonymous BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes() | CREATE TRIGGER trg_orders_create_handoff_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_create_handoff_code() | CREATE TRIGGER trg_orders_kitchen_signal AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER trg_orders_pickup_arrival_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_pickup_arrival_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_promo_lifecycle AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.status)::text IS DISTINCT FROM (new.status)::text) OR ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))) EXECUTE FUNCTION _orders_promo_lifecycle() | CREATE TRIGGER trg_orders_protect_columns BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_protect_columns() | CREATE TRIGGER trg_orders_total_consistency BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_total_consistency_check() | CREATE TRIGGER trg_totem_arrival_payment_approved AFTER UPDATE OF payment_status ON public.orders FOR EACH ROW WHEN (((new.totem_device_id IS NOT NULL) AND ((new.payment_status)::text = 'PAID'::text))) EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER tv_refresh_orders AFTER UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _tv_notify_refresh() | CREATE TRIGGER upsell_order_changed AFTER INSERT OR UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _upsell_order_changed() | CREATE TRIGGER zz_totem_payment_transition_guard BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _totem_payment_transition_guard()
--   PRODUÇÃO: cols DIFERENTE em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; customer_id uuid; driver_id uuid; order_number integer NOT NULL DEFAULT nextval('orders_order_number_seq'::regclass); customer_name character varying(255) NOT NULL; customer_phone character varying(32) NOT NULL; customer_email character varying(255); delivery_address text NOT NULL; address_details jsonb; subtotal numeric(10,2) NOT NULL; delivery_fee numeric(10,2) NOT NULL DEFAULT 0.00; discount numeric(10,2) NOT NULL DEFAULT 0.00; total_amount numeric(10,2) NOT NULL; payment_method character varying(32) NOT NULL; payment_status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; fulfillment_type character varying(32) NOT NULL DEFAULT 'DELIVERY'::character varying; status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying; notes text; origin character varying(32) NOT NULL DEFAULT 'direct'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); prep_time_minutes integer; idempotency_key uuid; coupon_id uuid; coupon_code character varying(50); campaign_id uuid; card_id uuid; offer_id uuid; attribution_source character varying(16); driver_accepted_at timestamp with time zone; picked_up_at timestamp with time zone; delivered_at timestamp with time zone; store_delivery_share numeric(10,2); driver_payout numeric(10,2); tab_id uuid; round_no integer; ordered_by_session_id uuid; archived_at timestamp with time zone; archived_by uuid; awaiting_online_payment boolean NOT NULL DEFAULT false; waiter_id uuid; delivered_by uuid; totem_device_id uuid; operator_id uuid; register_id uuid; cash_session_id uuid; pdv_device_id uuid
--   PRODUÇÃO: cons DIFERENTE em produção: chk_orders_prep_time: CHECK (((prep_time_minutes >= 1) AND (prep_time_minutes <= 240))) | orders_archive_state: CHECK ((((archived_at IS NULL) AND (archived_by IS NULL)) OR ((archived_at IS NOT NULL) AND (archived_by IS NOT NULL) AND ((status)::text = ANY ((ARRAY['CANCELLED'::character varying, 'DELIVERED'::character varying])::text[]))))) | orders_attribution_source_check: CHECK (((attribution_source IS NULL) OR ((attribution_source)::text = ANY ((ARRAY['CARD'::character varying, 'OFFER'::character varying, 'CAROUSEL'::character varying, 'COUPON'::character varying, 'DIRECT'::character varying])::text[])))) | orders_campaign_fk: FOREIGN KEY (tenant_id, campaign_id) REFERENCES campaigns(tenant_id, id) ON DELETE SET NULL (campaign_id) | orders_card_fk: FOREIGN KEY (tenant_id, card_id) REFERENCES campaign_cards(tenant_id, id) ON DELETE SET NULL (card_id) | orders_coupon_fk: FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id) ON DELETE SET NULL (coupon_id) | orders_customer_id_fkey: FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE SET NULL | orders_delivered_by_fkey: FOREIGN KEY (delivered_by) REFERENCES users(id) ON DELETE SET NULL | orders_delivery_fee_check: CHECK ((delivery_fee >= (0)::numeric)) | orders_dine_in_details_check: CHECK (((((fulfillment_type)::text = 'DINE_IN'::text) AND (tab_id IS NOT NULL) AND (round_no > 0)) OR (((fulfillment_type)::text <> 'DINE_IN'::text) AND (tab_id IS NULL) AND (round_no IS NULL) AND (ordered_by_session_id IS NULL)))) | orders_dine_in_session_tenant_fk: FOREIGN KEY (tenant_id, ordered_by_session_id) REFERENCES tab_sessions(tenant_id, id) ON DELETE SET NULL (ordered_by_session_id) | orders_dine_in_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | orders_discount_check: CHECK ((discount >= (0)::numeric)) | orders_driver_id_fkey: FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE SET NULL | orders_fee_split_nonneg: CHECK (((COALESCE(store_delivery_share, (0)::numeric) >= (0)::numeric) AND (COALESCE(driver_payout, (0)::numeric) >= (0)::numeric))) | orders_fulfillment_type_check: CHECK (((fulfillment_type)::text = ANY ((ARRAY['DELIVERY'::character varying, 'PICKUP'::character varying, 'DINE_IN'::character varying])::text[]))) | orders_offer_fk: FOREIGN KEY (tenant_id, offer_id) REFERENCES offers(tenant_id, id) ON DELETE SET NULL (offer_id) | orders_payment_method_check: CHECK (((payment_method)::text = ANY ((ARRAY['PIX'::character varying, 'CREDIT_CARD'::character varying, 'DEBIT_CARD'::character varying, 'CASH'::character varying])::text[]))) | orders_payment_status_check: CHECK (((payment_status)::text = ANY ((ARRAY['PENDING'::character varying, 'PAID'::character varying, 'PAYMENT_ON_DELIVERY'::character varying, 'REFUNDED'::character varying])::text[]))) | orders_pdv_cash_session_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | orders_pdv_device_fkey: FOREIGN KEY (pdv_device_id) REFERENCES pdv_devices(id) | orders_pdv_register_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) | orders_pkey: PRIMARY KEY (id) | orders_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying, 'READY'::character varying, 'WAITING_FOR_DRIVER'::character varying, 'OUT_FOR_DELIVERY'::character varying, 'DELIVERED'::character varying, 'CANCELLED'::character varying])::text[]))) | orders_subtotal_check: CHECK ((subtotal >= (0)::numeric)) | orders_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | orders_tenant_id_id_key: UNIQUE (tenant_id, id) | orders_total_amount_check: CHECK ((total_amount >= (0)::numeric)) | orders_total_consistency: CHECK ((total_amount = ((subtotal - discount) + delivery_fee))) | orders_totem_device_id_fkey: FOREIGN KEY (totem_device_id) REFERENCES totem_devices(id) ON DELETE SET NULL | orders_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--   PRODUÇÃO: trg DIFERENTE em produção: CREATE TRIGGER aa_online_payment_transition_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('status') | CREATE TRIGGER ab_online_payment_flag_guard BEFORE UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('payment') | CREATE TRIGGER carousel_cancel_components AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _carousel_cancel_components() | CREATE TRIGGER delivery_order_tracking AFTER UPDATE OF status, delivered_at ON public.orders FOR EACH ROW EXECUTE FUNCTION _delivery_dispute_tracking_signal() | CREATE TRIGGER garcom_v3_order_total_guard BEFORE INSERT OR UPDATE OF tenant_id, tab_id, fulfillment_type, subtotal, status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_order_total_guard() | CREATE TRIGGER garcom_v3_order_tracking AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal() | CREATE TRIGGER guard_online_payment_status BEFORE UPDATE OF payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_online_payment_status() | CREATE TRIGGER legal_customer_checkout BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | CREATE TRIGGER online_payment_received_kitchen AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER online_payment_received_notify AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER orders_cancel_driver_offers AFTER UPDATE OF status, driver_id, awaiting_online_payment ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_cancel_driver_offers() | CREATE TRIGGER orders_dine_in_guard BEFORE INSERT ON public.orders FOR EACH ROW WHEN ((((new.fulfillment_type)::text = 'DINE_IN'::text) AND (new.tab_id IS NOT NULL))) EXECUTE FUNCTION _orders_dine_in_guard() | CREATE TRIGGER orders_module_enabled_guard BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_order_module_enabled() | CREATE TRIGGER orders_release_driver AFTER UPDATE OF status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_release_driver() | CREATE TRIGGER orders_set_waiter BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_set_waiter() | CREATE TRIGGER pr_b_orders_notify AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _pr_b_notify() | CREATE TRIGGER salon_delivery_code_order_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_order_guard() | CREATE TRIGGER salon_order_create_delivery_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_create_delivery_code() | CREATE TRIGGER salon_order_pickup_call AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_pickup_call() | CREATE TRIGGER salon_order_seat AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_record_seat() | CREATE TRIGGER stock_order_reservation_lifecycle AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _stock_order_reservation_lifecycle() | CREATE TRIGGER trg_orders_a_fee_split BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_fee_split() | CREATE TRIGGER trg_orders_audit_changes AFTER UPDATE OF status, payment_status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_audit_changes() | CREATE TRIGGER trg_orders_before_delete_guard BEFORE DELETE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_before_delete_guard() | CREATE TRIGGER trg_orders_block_anonymous BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes() | CREATE TRIGGER trg_orders_create_handoff_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_create_handoff_code() | CREATE TRIGGER trg_orders_kitchen_signal AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_kitchen_signal() | CREATE TRIGGER trg_orders_pickup_arrival_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_pickup_arrival_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER trg_orders_promo_lifecycle AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.status)::text IS DISTINCT FROM (new.status)::text) OR ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))) EXECUTE FUNCTION _orders_promo_lifecycle() | CREATE TRIGGER trg_orders_protect_columns BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_protect_columns() | CREATE TRIGGER trg_orders_total_consistency BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_total_consistency_check() | CREATE TRIGGER trg_totem_arrival_payment_approved AFTER UPDATE OF payment_status ON public.orders FOR EACH ROW WHEN (((new.totem_device_id IS NOT NULL) AND ((new.payment_status)::text = 'PAID'::text))) EXECUTE FUNCTION _orders_pickup_arrival_sync() | CREATE TRIGGER tv_refresh_orders AFTER UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _tv_notify_refresh() | CREATE TRIGGER upsell_order_changed AFTER INSERT OR UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _upsell_order_changed() | CREATE TRIGGER zz_totem_payment_transition_guard BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _totem_payment_transition_guard()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arwDxtm/postgres}
--
-- public.order_items  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; unit_price numeric(10,2) NOT NULL; total_price numeric(10,2) NOT NULL; notes text; unit character varying(16) NOT NULL DEFAULT 'un'::character varying; original_unit_price numeric(10,2); discount_amount numeric(10,2) NOT NULL DEFAULT 0; item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying; offer_id uuid; card_id uuid; station text; fired_at timestamp with time zone; unit_cost numeric(12,4)
--   constraints: order_items_card_id_fkey: FOREIGN KEY (card_id) REFERENCES campaign_cards(id) ON DELETE SET NULL | order_items_custom_product: CHECK ((((item_kind)::text = 'CUSTOM'::text) = (product_id IS NULL))) | order_items_discount_amount_check: CHECK ((discount_amount >= (0)::numeric)) | order_items_item_kind_check: CHECK (((item_kind)::text = ANY ((ARRAY['PRODUCT'::character varying, 'OFFER'::character varying, 'CARD_PRODUCT'::character varying, 'CUSTOM'::character varying])::text[]))) | order_items_offer_id_fkey: FOREIGN KEY (offer_id) REFERENCES offers(id) ON DELETE SET NULL | order_items_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE | order_items_pkey: PRIMARY KEY (id) | order_items_product_id_fkey: FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT | order_items_quantity_check: CHECK ((quantity > (0)::numeric)) | order_items_station_check: CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text])))) | order_items_total_price_check: CHECK ((total_price >= (0)::numeric)) | order_items_unit_price_check: CHECK ((unit_price >= (0)::numeric))
--   índices: -
--   policies: -
--   triggers: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | CREATE TRIGGER pdv_sale_cost BEFORE INSERT ON public.order_items FOR EACH ROW WHEN ((new.product_id IS NOT NULL)) EXECUTE FUNCTION _pdv_sale_cost() | CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO: cols DIFERENTE em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name character varying(255) NOT NULL; quantity numeric(14,3) NOT NULL; unit_price numeric(10,2) NOT NULL; total_price numeric(10,2) NOT NULL; notes text; unit character varying(16) NOT NULL DEFAULT 'un'::character varying; original_unit_price numeric(10,2); discount_amount numeric(10,2) NOT NULL DEFAULT 0; item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying; offer_id uuid; card_id uuid; station text; fired_at timestamp with time zone
--   PRODUÇÃO: trg DIFERENTE em produção: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=r/postgres,service_role=arwdDxtm/postgres}
--
-- public.pdv_returns  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}  produção: AUSENTE (chega com o pacote)
--   colunas: id uuid NOT NULL; tenant_id uuid NOT NULL; order_id uuid NOT NULL; session_id uuid NOT NULL; operator_id uuid NOT NULL; self_authorized boolean NOT NULL; kind text NOT NULL; reason text NOT NULL; total_amount numeric(14,2) NOT NULL; refunds jsonb NOT NULL; approval_id uuid; approved_by uuid NOT NULL; client_key uuid NOT NULL; request jsonb NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_returns_approval_id_fkey: FOREIGN KEY (approval_id) REFERENCES pdv_approvals(id) | pdv_returns_approval_id_key: UNIQUE (approval_id) | pdv_returns_check: CHECK ((((length(reason) >= 3) AND (length(reason) <= 160)) AND (reason ~ '^(Arrependimento|Defeito|Produto errado|Troca|Vencido|Outro: .+)$'::text) AND ((reason = 'Troca'::text) = (kind = 'EXCHANGE'::text)))) | pdv_returns_check1: CHECK (((self_authorized = (approved_by = operator_id)) AND (self_authorized = (approval_id IS NULL)))) | pdv_returns_kind_check: CHECK ((kind = ANY (ARRAY['RETURN'::text, 'EXCHANGE'::text]))) | pdv_returns_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_returns_pkey: PRIMARY KEY (id) | pdv_returns_session_id_fkey: FOREIGN KEY (session_id) REFERENCES pdv_cash_sessions(id) | pdv_returns_tenant_id_client_key_key: UNIQUE (tenant_id, client_key) | pdv_returns_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_returns_total_amount_check: CHECK ((total_amount >= (0)::numeric))
--   índices: -
--   policies: -
--   triggers: CREATE TRIGGER immutable BEFORE DELETE OR UPDATE OR TRUNCATE ON public.pdv_returns FOR EACH STATEMENT EXECUTE FUNCTION _pdv_cash_movements_immutable()
--
-- public.pdv_return_items  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}  produção: AUSENTE (chega com o pacote)
--   colunas: return_id uuid NOT NULL; order_item_id uuid NOT NULL; product_id uuid NOT NULL; quantity numeric(14,3) NOT NULL; amount numeric(14,2) NOT NULL; restocked boolean NOT NULL; damaged_reason text
--   constraints: pdv_return_items_amount_check: CHECK ((amount >= (0)::numeric)) | pdv_return_items_check: CHECK ((restocked = (damaged_reason IS NULL))) | pdv_return_items_order_item_id_fkey: FOREIGN KEY (order_item_id) REFERENCES order_items(id) | pdv_return_items_pkey: PRIMARY KEY (return_id, order_item_id) | pdv_return_items_quantity_check: CHECK ((quantity > (0)::numeric)) | pdv_return_items_return_id_fkey: FOREIGN KEY (return_id) REFERENCES pdv_returns(id)
--   índices: -
--   policies: -
--   triggers: CREATE TRIGGER immutable BEFORE DELETE OR UPDATE OR TRUNCATE ON public.pdv_return_items FOR EACH STATEMENT EXECUTE FUNCTION _pdv_cash_movements_immutable()
--
-- public.staff_profiles  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: tenant_id uuid NOT NULL; user_id uuid NOT NULL; username text NOT NULL; display_name text NOT NULL; role text NOT NULL; phone text; avatar_url text; shift_label text; source text NOT NULL DEFAULT 'STAFF'::text; active boolean NOT NULL DEFAULT true; last_login_at timestamp with time zone; created_by uuid; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: staff_profiles_avatar_url_check: CHECK (((avatar_url IS NULL) OR (length(avatar_url) <= 500))) | staff_profiles_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL | staff_profiles_display_name_check: CHECK (((length(btrim(display_name)) >= 2) AND (length(btrim(display_name)) <= 120))) | staff_profiles_phone_check: CHECK (((phone IS NULL) OR ((length(btrim(phone)) >= 8) AND (length(btrim(phone)) <= 32)))) | staff_profiles_pkey: PRIMARY KEY (tenant_id, user_id) | staff_profiles_role_check: CHECK ((role = ANY (ARRAY['MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'KITCHEN'::text, 'WAITER'::text]))) | staff_profiles_shift_label_check: CHECK (((shift_label IS NULL) OR ((length(btrim(shift_label)) >= 1) AND (length(btrim(shift_label)) <= 40)))) | staff_profiles_source_check: CHECK ((source = ANY (ARRAY['STAFF'::text, 'WAITER'::text]))) | staff_profiles_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | staff_profiles_tenant_id_username_key: UNIQUE (tenant_id, username) | staff_profiles_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE | staff_profiles_username_check: CHECK ((username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'::text))
--   índices: -
--   policies: -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.tenant_users  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); user_id uuid NOT NULL; tenant_id uuid; role_id character varying(32) NOT NULL; status character varying(32) NOT NULL DEFAULT 'ACTIVE'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tenant_users_pkey: PRIMARY KEY (id) | tenant_users_role_id_fkey: FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE RESTRICT | tenant_users_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'INVITED'::character varying, 'PENDING'::character varying, 'INACTIVE'::character varying])::text[]))) | tenant_users_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tenant_users_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE | tenant_users_user_id_tenant_id_key: UNIQUE (user_id, tenant_id)
--   índices: -
--   policies: -
--   triggers: CREATE TRIGGER garcom_v3_membership_revoked AFTER UPDATE OF role_id, status ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION _garcom_v3_membership_revoked() | CREATE TRIGGER trg_driver_locations_clear_link AFTER DELETE OR UPDATE OF status, role_id, tenant_id, user_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_driver_locations_clear_on_link() | CREATE TRIGGER trg_tenant_users_no_driver_staff BEFORE INSERT OR UPDATE OF user_id, tenant_id, role_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_tenant_users_no_driver_staff()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- public.tenants  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); slug character varying(64) NOT NULL; name character varying(255) NOT NULL; legal_name character varying(255); document character varying(32) NOT NULL; phone character varying(32) NOT NULL; email character varying(255) NOT NULL; category character varying(64) NOT NULL DEFAULT 'ADEGA'::character varying; status character varying(32) NOT NULL DEFAULT 'ACTIVE'::character varying; plan_tier character varying(32) NOT NULL DEFAULT 'STANDARD'::character varying; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); business_type text; channel_theme_default boolean NOT NULL DEFAULT true
--   constraints: tenants_business_type_check: CHECK (((business_type IS NULL) OR (business_type = ANY (ARRAY['RESTAURANTE'::text, 'BAR'::text, 'LANCHONETE_CAFE'::text, 'PIZZARIA'::text, 'MERCADO'::text, 'ADEGA'::text, 'ROUPAS'::text, 'PERFUMARIA'::text, 'SALAO_BARBEARIA'::text, 'CONSTRUCAO'::text, 'AMBULANTE'::text, 'OUTRO'::text])))) | tenants_pkey: PRIMARY KEY (id) | tenants_plan_tier_check: CHECK (((plan_tier)::text = ANY ((ARRAY['FREE'::character varying, 'STANDARD'::character varying, 'PRO'::character varying, 'ENTERPRISE'::character varying])::text[]))) | tenants_slug_key: UNIQUE (slug) | tenants_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'PENDING'::character varying, 'INACTIVE'::character varying])::text[])))
--   índices: -
--   policies: -
--   triggers: CREATE TRIGGER legal_tenant_registration BEFORE INSERT ON public.tenants FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | CREATE TRIGGER payment_store_erasure BEFORE DELETE OR UPDATE OF status ON public.tenants FOR EACH ROW EXECUTE FUNCTION _payment_store_erasure() | CREATE TRIGGER stock_tenant_default_location AFTER INSERT ON public.tenants FOR EACH ROW EXECUTE FUNCTION _stock_create_default_location() | CREATE TRIGGER trg_check_tenant_slug_immutable BEFORE UPDATE ON public.tenants FOR EACH ROW EXECUTE FUNCTION check_tenant_slug_immutable()
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres}
--
-- public.users  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}  produção: existe
--   colunas: id uuid NOT NULL; name character varying(255) NOT NULL; email character varying(255) NOT NULL; avatar_url text; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now(); phone character varying(32)
--   constraints: users_email_key: UNIQUE (email) | users_id_fkey: FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE | users_pkey: PRIMARY KEY (id)
--   índices: -
--   policies: -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=arwd/postgres,service_role=arwdDxtm/postgres}
--
-- public.roles  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=r/postgres}  produção: existe
--   colunas: id character varying(32) NOT NULL; name character varying(64) NOT NULL; description text; level integer NOT NULL
--   constraints: roles_level_check: CHECK (((level >= 0) AND (level <= 100))) | roles_pkey: PRIMARY KEY (id)
--   índices: -
--   policies: -
--   triggers: -
--   PRODUÇÃO: acl DIFERENTE em produção: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=r/postgres,service_role=arwdDxtm/postgres}
--
-- public.store_role_permissions  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}  produção: existe
--   colunas: tenant_id uuid NOT NULL; role text NOT NULL; permission text NOT NULL; enabled boolean NOT NULL
--   constraints: store_role_permissions_check: CHECK (((role <> 'OWNER'::text) OR enabled)) | store_role_permissions_permission_check: CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text, 'pdv_reconcile'::text, 'pdv_return'::text]))) | store_role_permissions_pkey: PRIMARY KEY (tenant_id, role, permission) | store_role_permissions_role_check: CHECK ((role = ANY (ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text, 'WAITER'::text, 'KITCHEN'::text]))) | store_role_permissions_role_fkey: FOREIGN KEY (role) REFERENCES roles(id) | store_role_permissions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: -
--   policies: -
--   triggers: -
--   PRODUÇÃO: cons DIFERENTE em produção: store_role_permissions_check: CHECK (((role <> 'OWNER'::text) OR enabled)) | store_role_permissions_permission_check: CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text]))) | store_role_permissions_pkey: PRIMARY KEY (tenant_id, role, permission) | store_role_permissions_role_check: CHECK ((role = ANY (ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text, 'WAITER'::text, 'KITCHEN'::text]))) | store_role_permissions_role_fkey: FOREIGN KEY (role) REFERENCES roles(id) | store_role_permissions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--
-- === VIEW private.pdv_return_receipts (staging; produção: AUSENTE) ===
--   SELECT r.session_id,
--      r.id,
--      jsonb_build_object('id', r.id, 'created_at', r.created_at, 'number', o.order_number, 'operator', _pdv_operator_name(r.tenant_id, r.operator_id), 'approver', _pdv_operator_name(r.tenant_id, r.approved_by), 'reason', r.reason, 'total', r.total_amount, 'refunds', r.refunds, 'items', ( SELECT jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', a.quantity, 'amount', a.amount, 'restocked', a.restocked) ORDER BY i.id) AS jsonb_agg
--             FROM (pdv_return_items a
--               JOIN order_items i ON ((i.id = a.order_item_id)))
--            WHERE (a.return_id = r.id))) AS receipt
--     FROM (pdv_returns r
--       JOIN orders o ON ((o.id = r.order_id)));
--
-- === DEFINIÇÕES COMPLETAS (staging) ===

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

-- public.report_cash(uuid,timestamptz,timestamptz,jsonb)
CREATE OR REPLACE FUNCTION public.report_cash(p_tenant uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_filters jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 k text;
 v jsonb;
 grain text;
 method_filter text := p_filters->>'payment_method';
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF jsonb_typeof(p_filters) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 FOR k,v IN SELECT * FROM jsonb_each(p_filters) LOOP
   IF k='page' AND jsonb_typeof(v)='number' AND v::text ~ '^[1-9][0-9]{0,16}$' THEN CONTINUE; END IF;
   IF jsonb_typeof(v)='string' THEN
     IF k IN ('register_id','operator_id','cash_session_id') AND p_filters->>k ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$' THEN CONTINUE; END IF;
     IF k='payment_method' AND method_filter IN ('CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER') THEN CONTINUE; END IF;
     IF k='status' AND p_filters->>k IN ('OPEN','CLOSED','RECONCILED') THEN CONTINUE; END IF;
   END IF;
   RAISE EXCEPTION 'INVALID_FILTER';
 END LOOP;
 grain := CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;
 RETURN (
 WITH periods(cur,lo,hi) AS (VALUES(true,p_from,p_to),(false,p_from-(p_to-p_from),p_from)),
 movements AS (
   SELECT p.cur,m.session_id,m.method,m.kind,m.amount,
     date_trunc(grain,m.created_at AT TIME ZONE 'America/Sao_Paulo') stamp,
     CASE WHEN m.kind IN ('WITHDRAWAL','REFUND') THEN -m.amount ELSE m.amount END signed
   FROM periods p JOIN private.pdv_settled_movements m ON m.created_at>=lo AND m.created_at<hi
   WHERE m.tenant_id=p_tenant
 ), activity AS (
   SELECT DISTINCT cur,session_id,bool_or(method_filter IS NULL OR method=method_filter) matched
   FROM movements GROUP BY cur,session_id
 ), candidates AS (
   SELECT p.cur,s.id,s.register_id,s.operator_id,s.opened_at,s.closed_at,s.status,s.opening_float,
     s.expected,s.counted,s.difference,s.reconciled_at,s.reconciled_by,
     s.closed_at>=lo AND s.closed_at<hi closing,
     a.session_id IS NOT NULL OR (s.opened_at>=lo AND s.opened_at<hi) OR s.status='OPEN' listed,
     method_filter IS NULL OR a.matched matched
   FROM periods p CROSS JOIN public.pdv_cash_sessions s
   LEFT JOIN activity a ON a.cur=p.cur AND a.session_id=s.id
   WHERE s.tenant_id=p_tenant AND (a.session_id IS NOT NULL OR s.status='OPEN'
     OR (s.opened_at>=lo AND s.opened_at<hi) OR (s.closed_at>=lo AND s.closed_at<hi))
 ), selected AS (
   SELECT c.*,(SELECT sum(value::numeric) FROM jsonb_each(c.difference)
     WHERE method_filter IS NULL OR key=method_filter) diff
   FROM candidates c WHERE matched
   AND (NOT p_filters?'register_id' OR register_id=(p_filters->>'register_id')::uuid)
   AND (NOT p_filters?'operator_id' OR operator_id=(p_filters->>'operator_id')::uuid)
   AND (NOT p_filters?'cash_session_id' OR id=(p_filters->>'cash_session_id')::uuid)
   AND (NOT p_filters?'status' OR status=p_filters->>'status')
 ), flows AS (
   SELECT m.*,CASE WHEN kind='OPENING' THEN 0 ELSE greatest(signed,0) END incoming,
     greatest(-signed,0) outgoing
   FROM movements m JOIN selected s ON s.id=m.session_id AND s.cur=m.cur
   WHERE method_filter IS NULL OR method=method_filter
 ), totals AS (
   SELECT p.cur,jsonb_build_object(
     'opening',coalesce(sum(amount) FILTER(WHERE kind='OPENING'),0),
     'sales',coalesce(sum(amount) FILTER(WHERE kind='SALE'),0),
     'supply',coalesce(sum(amount) FILTER(WHERE kind='SUPPLY'),0),
     'adjustments',coalesce(sum(amount) FILTER(WHERE kind='ADJUSTMENT'),0),
     'withdrawals',coalesce(sum(amount) FILTER(WHERE kind='WITHDRAWAL'),0),
     'refunds',coalesce(sum(amount) FILTER(WHERE kind='REFUND'),0),
     'inflow',coalesce(sum(incoming),0),'outflow',coalesce(sum(outgoing),0),
     'balance',coalesce(sum(signed),0),'cash_balance',coalesce(sum(signed) FILTER(WHERE method='CASH'),0)
   ) || (SELECT jsonb_build_object(
     'closing_difference',coalesce(sum(diff) FILTER(WHERE closing),0),
     'shortage',coalesce(sum(diff) FILTER(WHERE closing AND diff<0),0),
     'overage',coalesce(sum(diff) FILTER(WHERE closing AND diff>0),0),
     'sessions_open',count(*) FILTER(WHERE listed AND status='OPEN'),
     'sessions_closed',count(*) FILTER(WHERE listed AND status<>'OPEN'),
     'sessions_pending',count(*) FILTER(WHERE listed AND status='CLOSED'),
     'sessions_reconciled',count(*) FILTER(WHERE listed AND status='RECONCILED')
   ) FROM selected s WHERE s.cur=p.cur) stats
   FROM periods p LEFT JOIN flows USING(cur) GROUP BY p.cur
 ), timeline AS (
   SELECT stamp,sum(incoming) inflow,sum(outgoing) outflow,sum(sum(signed)) OVER(ORDER BY stamp) balance
   FROM flows WHERE cur GROUP BY stamp
 ), methods AS (
   SELECT method,(jsonb_build_object('CASH','Dinheiro','PIX','PIX','CREDIT','Crédito','DEBIT','Débito',
     'VOUCHER','Vale-refeição','OTHER','Outros')->>method) label,
     sum(incoming) inflow,sum(outgoing) outflow,sum(signed) balance
   FROM flows WHERE cur GROUP BY method
 ), kinds AS (
   SELECT kind,sum(signed) balance FROM flows WHERE cur GROUP BY kind
 ), names AS (
   SELECT c.id,c.operator_id,c.register_id,c.opened_at,concat(r.number,' · ',r.name) register,
     public._pdv_operator_name(p_tenant,c.operator_id) operator_name,sp.avatar_url avatar
   FROM candidates c JOIN public.pdv_registers r ON r.tenant_id=p_tenant AND r.id=c.register_id
   LEFT JOIN public.staff_profiles sp ON sp.tenant_id=p_tenant AND sp.user_id=c.operator_id
   WHERE c.cur AND c.listed
 ), page AS (
   SELECT * FROM selected WHERE cur AND listed ORDER BY opened_at DESC,id LIMIT 50
   OFFSET 50*(coalesce((p_filters->>'page')::bigint,1)-1)
 ), session_totals AS (
   SELECT session_id,sum(amount) FILTER(WHERE kind='SALE') total,
     sum(amount) FILTER(WHERE kind='WITHDRAWAL') withdrawal,
     sum(amount) FILTER(WHERE kind='SUPPLY') supply,sum(amount) FILTER(WHERE kind='REFUND') return_total
   FROM flows WHERE cur GROUP BY session_id
 ), cards AS (
   SELECT n.*,s.closed_at,s.status,s.opening_float,coalesce(t.total,0) total,
     coalesce(t.withdrawal,0) withdrawal,coalesce(t.supply,0) supply,coalesce(t.return_total,0) return_total,
     CASE WHEN s.status='OPEN' THEN public._pdv_cash_expected(s.id) ELSE s.expected END expected,
     CASE WHEN s.status<>'OPEN' THEN s.counted END counted,
     CASE WHEN s.status<>'OPEN' THEN s.difference END difference,
     s.status='RECONCILED' reconciled,s.reconciled_at,
     CASE WHEN s.reconciled_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,s.reconciled_by) END reconciler
   FROM page s JOIN names n USING(id) LEFT JOIN session_totals t ON t.session_id=s.id
 )
 SELECT jsonb_build_object(
   'kpis',a.stats,'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(b.stats->>key)::numeric)
       /nullif(abs((b.stats->>key)::numeric),0),1)) FROM jsonb_each_text(a.stats)),
   'grain',grain,'series',coalesce((SELECT jsonb_agg(t ORDER BY stamp) FROM timeline t),'[]'),
   'by_method',coalesce((SELECT jsonb_agg(m ORDER BY method) FROM methods m),'[]'),
   'by_kind',coalesce((SELECT jsonb_agg(g ORDER BY kind) FROM kinds g),'[]'),
   'sessions',coalesce((SELECT jsonb_agg(c ORDER BY opened_at DESC,id) FROM cards c),'[]'),
   'count',(SELECT count(*) FROM selected WHERE cur AND listed),
   'options',(SELECT jsonb_build_object('register_id',jsonb_object_agg(register_id,register),
     'operator_id',jsonb_object_agg(operator_id,operator_name),
     'cash_session_id',jsonb_object_agg(id,register||' · '||to_char(opened_at AT TIME ZONE 'America/Sao_Paulo','DD/MM/YYYY HH24:MI')))
     FROM names)
 ) FROM totals a,totals b WHERE a.cur AND NOT b.cur);
END $function$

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

-- public._store_caller_role(uuid)
CREATE OR REPLACE FUNCTION public._store_caller_role(p_tenant uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._tenant_role_of_caller(p_tenant); $function$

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

-- public._pdv_is_manager(uuid)
CREATE OR REPLACE FUNCTION public._pdv_is_manager(p_tenant uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id = tu.tenant_id
    WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE'
      AND tu.role_id IN ('OWNER','MANAGER'));
$function$

;

-- public._store_tool_enabled(uuid,text)
CREATE OR REPLACE FUNCTION public._store_tool_enabled(p_tenant uuid, p_tool text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT COALESCE((SELECT s.enabled FROM public.store_tools s WHERE s.tenant_id=p_tenant AND s.tool=p_tool),false);
$function$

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
