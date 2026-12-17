-- E24 (Modos Mesa/Comanda/Pedido/Delivery no PDV): definições vivas lidas do STAGING (xpplivujnumamospioto) e da PRODUÇÃO (qjmhlbipmwobnuctzpft) em 15/12/2026.
-- PRODUÇÃO agora está em E28 (main 54e4095, Cloud Run tag pdve628, migrações E6..E28 aplicadas em 15/12/2026). A E29 (20261224000100) existe SÓ no staging (chega no próximo pacote).
-- Ordem do próximo pacote em produção: E29 -> E24.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=MESMO = md5 normalizado igual; prod=AUSENTE = ainda não existe em produção.
-- ATENÇÃO CRLF: em PRODUÇÃO _tenant_role_of_caller(uuid) e update_order_payment_status(uuid,text,text) têm \r no texto vivo (staging não). Qualquer guarda por md5 TEM de normalizar com replace(def,E'\r','') e o rollback tem de restaurar o texto original exato (com \r). PGlite deve provar LF e CRLF.
-- A E24 NÃO deve alterar close_tab, _tab_can_collect, pos_sale_v3, confirm_order_payment, update_order_payment_status, report_sales, report_cash nem nenhuma tabela/trigger/policy existente,
--   salvo necessidade comprovada; nesse caso PARE e explique no PR (se mesmo assim houver patch: guarda md5 normalizado + texto original exato em private.pdv_e24_restore + rollback byte-idêntico + PGlite LF/CRLF).
-- NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen'). Gating do PDV v2: _pdv_v2_enabled(tenant) (hoje só mercado-teste-dc em produção; stg-adega-a no staging).
-- Fuso do banco: UTC; datas para a tela em America/Sao_Paulo.
--
-- ATENÇÃO — salão: dining_tabs.status ∈ OPEN, BILL_REQUESTED, WAITER_AUTHORIZED, AWAITING_PAYMENT, CLOSED, CANCELLED. close_tab(p_tab_id,p_payments) é o fechamento do painel/garçom:
--   exige auth.uid() com papel e manage_tables, soma orders.subtotal (DINE_IN, não cancelados) + taxa de serviço (service_fee_percent, service_fee_removed), pagamentos em amount_cents (métodos CASH, CREDIT_CARD, DEBIT_CARD, PIX, CAIXA),
--   PIX só com tab_pix_charges paga e integral, grava tab_payments, fecha a comanda, encerra chamados e grava tab_events. NÃO passa pelo caixa do PDV (sem cash_session).
-- ATENÇÃO — caixa do PDV: pdv_cash_movements (kind OPENING/SALE/SUPPLY/WITHDRAWAL/REFUND/ADJUSTMENT; method CASH/PIX/CREDIT/DEBIT/VOUCHER/OTHER; order_id e return_id opcionais; client_key) é imutável (trigger) e o esperado da gaveta vem de _pdv_cash_expected via private.pdv_settled_movements.
--   Métodos diferentes entre salão (CREDIT_CARD/DEBIT_CARD/CAIXA) e PDV (CREDIT/DEBIT): mapear explicitamente.
-- ATENÇÃO — faturamento: a receita do salão já está em orders (rodadas) e entra em report_sales pela data do pedido. Receber a comanda no PDV NÃO pode criar pedido novo nem duplicar receita; só registra o dinheiro na sessão de caixa.
--   Confira em report_cash/report_sales (definições abaixo) como movimentos SALE sem order_id são tratados antes de decidir o vínculo.
-- ATENÇÃO — pedidos: orders.payment_status 'PAYMENT_ON_DELIVERY' (pagar na entrega/retirada), 'PENDING' + awaiting_online_payment (Pix online — NÃO receber no caixa), 'PAID', 'REFUNDED'. Guardas em orders: guard_online_payment_status/_online_payment_transition_guard (definições abaixo).
-- ATENÇÃO — PII: orders.customer_phone/customer_email/delivery_address são dados pessoais; na lista do PDV mostrar só nome abreviado + número do pedido + bairro no máximo.
--
-- === DADOS REAIS ===
-- staging: {"tabs_open":0,"tabs_closed":0,"tab_payments":0,"orders_pay_on_delivery_open":59,"pdv_sessions_open":2,"last_migration":"20261224000100"}  (staging NÃO tem comandas: os testes precisam criar as próprias)
-- produção: {"tabs_open":2,"tabs_closed":13,"tab_payments":14,"orders_pay_on_delivery_open":13,"pdv_sessions_open":0,"last_migration":"20261223000100"}
--
-- === FUNÇÕES (só leitura/reuso) ===
-- _dine_in_config(uuid)  md5=2566756f040c43971abc0c34b3516f2a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _dining_tabs_close_sessions()  md5=80abd74a032996638f20e85346b401c8  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _garcom_v3_tab_guard()  md5=7479deb34fb51dde0fccc0e64f809d1b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _online_payment_transition_guard()  md5=eb91e74f9ffef51c2f86973044ffdc00  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_cash_expected(uuid)  md5=8bca4f9b670b7ad5125e6baa6ce0acb0  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_cash_lock(text,text)  md5=b43842ce18792bfbfe3a5c78bb8b3eee  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_cash_movements_immutable()  md5=0d1e5aedcbf64c65121ec13d1befea70  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_cash_session_json(uuid)  md5=82be9ee5452f24994db6a280e7345201  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_cash_settings(uuid)  md5=0251910cbc857ac2d732a19f23638bf5  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_consume(uuid,text,numeric,text,uuid)  md5=1692d0faab59bdd29dfe714644cdb871  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_e17_card(pdv_cash_sessions)  md5=55e3afa9e6911bee964a0cb70a88530d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_operator_name(uuid,uuid)  md5=e003aac862fa1da5c876d2d517e1886b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_sale_payments_immutable()  md5=1926fbb90097575e3db69c2e58be5b6e  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _salon_lock_tenant(uuid)  md5=b0695abd46c073cc682780c335f44222  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _salon_tab_for_table(uuid)  md5=993ba71a1ff038044557640a256e45ff  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- _tab_can_collect(uuid,uuid)  md5=f946acac87c3bcd873b958287af108ed  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _tab_total_cents(uuid,uuid)  md5=cb988a76c787ae335c37ac6be97fa695  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _table_active_tab(uuid,uuid)  md5=0f5c769605208cacc1d61658deffb908  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _tenant_role_of_caller(uuid)  md5=6173fc14e5f85d500df411a6c811cbd6  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres}
-- cancel_tab_pix(uuid,uuid)  md5=8d5bf2fecd02e3a030c998c053e20ace  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- close_tab(uuid,jsonb)  md5=deb05136f8ad718eb58433776ceee216  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- confirm_order_payment(uuid,jsonb,uuid)  md5=123374b7b9dc1bb310fde6dc21a1f7e7  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- confirm_tab_pix(uuid,jsonb)  md5=ec9b1fe8f689d6058637d02c6b64f282  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- e23_channel(uuid,uuid,uuid,text,text)  md5=e7f83b25d08f4e4c0e7339a2d84c0652  crlf=false  prod=MESMO  crlf_prod=false  secdef=false  acl={postgres=X/postgres}
-- get_dine_in_order_table_labels(uuid,uuid[])  md5=7214a363020ab9ec5c3f00933c4a58cc  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_tab_pix_charge(uuid,uuid)  md5=67203747491d5c101a58f099f010006b  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- guard_online_payment_status()  md5=4ffa4bf986afe16cbface95f161a946f  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- list_payments_to_confirm(uuid)  md5=bf1ab0892350c91206e4227a9bcfa6fa  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- log_audit_event(character varying,character varying,text,character varying,text,text,uuid)  md5=2e2a59581b7fcf1d2c08787d96eb4489  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- pdv_cash_movement(text,text,numeric,text,text,uuid,text)  md5=ad15e3bdbd9242e8bdd86090fdb96dc2  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_cash_session_detail(uuid,uuid)  md5=b4f7e383fb5c218afb44e30e39b9299c  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_close_cash_session(text,jsonb,text,text)  md5=d6d21f1a533c5330fafe5b589de9d374  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_grant_approval(text,text,numeric,text,text)  md5=abcdd076136ba61af8e01a9aba24f015  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_my_cash_summary(text)  md5=f5c63c8256e8a53b6665e915af0379f2  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_pending_pix(text)  md5=b1164208177b5ca142d28e8ff0f6d8c2  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)  md5=db3c0fe072ff5ea2ed258ed4225b1dad  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- report_cash(uuid,timestamp with time zone,timestamp with time zone,jsonb)  md5=1b02727502d6579622e436eaf98752d1  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- report_sales(uuid,timestamp with time zone,timestamp with time zone,jsonb)  md5=74d6cf019b9b9267f227128503757683  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- reserve_tab_pix(uuid,uuid)  md5=f0803312d88fd85c147c6d1aaa9fe87f  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- reserve_tab_receipt(uuid,uuid,text)  md5=2c6c627ff6b147bc50ac63557fa60467  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- reserve_tab_receipt(uuid,uuid)  md5=a216421935d93812351da6c93bb95580  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- staff_open_tab(uuid)  md5=9d85f4a647c8d1b6e813cd96e553ea55  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- staff_submit_table_round(uuid,jsonb,uuid)  md5=720bf2d0d95b1ca03a954e8e638993e3  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- update_order_payment_status(uuid,text,text)  md5=5cdcc5487d38f20dbd2ccecbe046e999  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- update_order_status(uuid,text,text)  md5=4a04d1e35705618824ca72528f1768b4  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
--
-- === VIEWS PRIVADAS (iguais em produção) ===
-- private.pdv_settled_movements acl={postgres=arwdDxtm/postgres}
--   SELECT id, tenant_id, session_id, kind, method, amount, reason, order_id, return_id, created_by, approved_by, created_at, client_key FROM pdv_cash_movements m WHERE (NOT (EXISTS ( SELECT FROM orders o WHERE ((o.id = m.order_id) AND (m.kind = 'SALE'::text) AND (m.method = 'PIX'::text) AND ((o.origin)::text = 'pos'::text) AND ((o.payment_method)::text = 'PIX'::text) AND (((o.status)::text = 'CANCELLED'::text) OR ((o.payment_status)::text = 'PENDING'::text))))));
-- private.pdv_return_receipts acl={postgres=arwdDxtm/postgres}
--   SELECT r.session_id, r.id, jsonb_build_object('id', r.id, 'created_at', r.created_at, 'number', o.order_number, 'operator', _pdv_operator_name(r.tenant_id, r.operator_id), 'approver', _pdv_operator_name(r.tenant_id, r.approved_by), 'reason', r.reason, 'total', r.total_amount, 'refunds', r.refunds, 'items', ( SELECT jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', a.quantity, 'amount', a.amount, 'restocked', a.restocked) ORDER BY i.id) AS jsonb_agg FROM (pdv_return_items a JOIN order_items i ON ((i.id = a.order_item_id))) WHERE (a.return_id = r.id))) AS receipt FROM (pdv_returns r JOIN orders o ON ((o.id = r.order_id)));
--
-- === TABELAS (colunas, constraints, índices, policies, triggers, acl) ===
--
-- dining_tab_tables  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}
--   colunas: tenant_id uuid NOT NULL, tab_id uuid NOT NULL, table_id uuid NOT NULL, joined_by uuid, joined_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: dining_tab_tables_joined_by_fkey: FOREIGN KEY (joined_by) REFERENCES users(id) ON DELETE SET NULL | dining_tab_tables_pkey: PRIMARY KEY (tenant_id, table_id) | dining_tab_tables_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | dining_tab_tables_tenant_id_tab_id_fkey: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE CASCADE | dining_tab_tables_tenant_id_table_id_fkey: FOREIGN KEY (tenant_id, table_id) REFERENCES dining_tables(tenant_id, id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX dining_tab_tables_pkey ON public.dining_tab_tables USING btree (tenant_id, table_id) | CREATE INDEX dining_tab_tables_tab ON public.dining_tab_tables USING btree (tenant_id, tab_id)
--   policies: dining_tab_tables_staff_read [PERMISSIVE SELECT authenticated] USING _salon_can_read_tab(tenant_id, tab_id) CHECK -
--   triggers: -
--
-- dining_tables  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=arwd/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, label text NOT NULL, area text, seats integer NOT NULL DEFAULT 2, qr_token text NOT NULL DEFAULT encode(gen_random_bytes(24), 'hex'::text), active boolean NOT NULL DEFAULT true, created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: dining_tables_area_check: CHECK (((area IS NULL) OR (length(area) <= 80))) | dining_tables_label_check: CHECK (((length(btrim(label)) >= 1) AND (length(btrim(label)) <= 80))) | dining_tables_pkey: PRIMARY KEY (id) | dining_tables_qr_token_key: UNIQUE (qr_token) | dining_tables_seats_check: CHECK (((seats >= 1) AND (seats <= 100))) | dining_tables_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | dining_tables_tenant_id_id_key: UNIQUE (tenant_id, id) | dining_tables_tenant_id_label_key: UNIQUE (tenant_id, label)
--   índices: CREATE UNIQUE INDEX dining_tables_pkey ON public.dining_tables USING btree (id) | CREATE UNIQUE INDEX dining_tables_qr_token_key ON public.dining_tables USING btree (qr_token) | CREATE INDEX dining_tables_tenant_active_idx ON public.dining_tables USING btree (tenant_id, active, label) | CREATE UNIQUE INDEX dining_tables_tenant_id_id_key ON public.dining_tables USING btree (tenant_id, id) | CREATE UNIQUE INDEX dining_tables_tenant_id_label_key ON public.dining_tables USING btree (tenant_id, label)
--   policies: dining_tables_owner_manage [PERMISSIVE ALL authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]) CHECK has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]) | dining_tables_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK - | entrega1_tables_read [RESTRICTIVE SELECT authenticated] USING ((_store_caller_role(tenant_id) IS NULL) OR has_store_permission(tenant_id, 'manage_tables'::text)) CHECK -
--   triggers: dining_tables_name_guard: CREATE TRIGGER dining_tables_name_guard BEFORE UPDATE OF label ON public.dining_tables FOR EACH ROW WHEN ((old.label IS DISTINCT FROM new.label)) EXECUTE FUNCTION _dining_tables_name_guard() | dining_tables_rotate_guard: CREATE TRIGGER dining_tables_rotate_guard AFTER UPDATE OF qr_token ON public.dining_tables FOR EACH ROW WHEN ((old.qr_token IS DISTINCT FROM new.qr_token)) EXECUTE FUNCTION _dining_tables_rotate_guard()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=arwd/postgres}
--
-- dining_tabs  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, mode text NOT NULL, table_id uuid NOT NULL, card_number integer, status text NOT NULL DEFAULT 'OPEN'::text, opened_at timestamp with time zone NOT NULL DEFAULT now(), closed_at timestamp with time zone, waiter_id uuid, guests integer NOT NULL DEFAULT 1, service_fee_percent numeric(5,2) NOT NULL DEFAULT 0, service_fee_removed boolean NOT NULL DEFAULT false, merged_into_tab_id uuid, responsible_user_id uuid, responsible_since timestamp with time zone, holder_claimable boolean NOT NULL DEFAULT false, closed_by uuid, waiter_authorized_by uuid, waiter_authorized_at timestamp with time zone
--   constraints: dining_tabs_closed_by_fkey: FOREIGN KEY (closed_by) REFERENCES users(id) ON DELETE SET NULL | dining_tabs_guests_check: CHECK (((guests >= 1) AND (guests <= 100))) | dining_tabs_merge_tenant_fk: FOREIGN KEY (tenant_id, merged_into_tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | dining_tabs_mode_check: CHECK ((mode = ANY (ARRAY['TABLE'::text, 'INDIVIDUAL'::text]))) | dining_tabs_pkey: PRIMARY KEY (id) | dining_tabs_responsible_user_id_fkey: FOREIGN KEY (responsible_user_id) REFERENCES auth.users(id) ON DELETE SET NULL | dining_tabs_service_fee_percent_check: CHECK (((service_fee_percent >= (0)::numeric) AND (service_fee_percent <= (30)::numeric))) | dining_tabs_status_check: CHECK ((status = ANY (ARRAY['OPEN'::text, 'BILL_REQUESTED'::text, 'WAITER_AUTHORIZED'::text, 'AWAITING_PAYMENT'::text, 'CLOSED'::text, 'CANCELLED'::text]))) | dining_tabs_table_tenant_fk: FOREIGN KEY (tenant_id, table_id) REFERENCES dining_tables(tenant_id, id) ON DELETE RESTRICT | dining_tabs_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | dining_tabs_tenant_id_id_key: UNIQUE (tenant_id, id) | dining_tabs_waiter_authorized_by_fkey: FOREIGN KEY (waiter_authorized_by) REFERENCES users(id) ON DELETE SET NULL | dining_tabs_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--   índices: CREATE UNIQUE INDEX dining_tabs_one_active_table_v3 ON public.dining_tabs USING btree (tenant_id, table_id) WHERE ((mode = 'TABLE'::text) AND (status = ANY (ARRAY['OPEN'::text, 'BILL_REQUESTED'::text, 'WAITER_AUTHORIZED'::text, 'AWAITING_PAYMENT'::text]))) | CREATE UNIQUE INDEX dining_tabs_pkey ON public.dining_tabs USING btree (id) | CREATE UNIQUE INDEX dining_tabs_tenant_id_id_key ON public.dining_tabs USING btree (tenant_id, id) | CREATE INDEX dining_tabs_tenant_status_idx ON public.dining_tabs USING btree (tenant_id, status, opened_at)
--   policies: dining_tabs_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK - | entrega1_tabs_read [RESTRICTIVE SELECT authenticated] USING ((_store_caller_role(tenant_id) IS NULL) OR has_store_permission(tenant_id, 'manage_tables'::text)) CHECK -
--   triggers: dining_tabs_close_sessions: CREATE TRIGGER dining_tabs_close_sessions AFTER UPDATE OF status ON public.dining_tabs FOR EACH ROW WHEN (((new.status = ANY (ARRAY['CLOSED'::text, 'CANCELLED'::text])) AND (old.status IS DISTINCT FROM new.status))) EXECUTE FUNCTION _dining_tabs_close_sessions() | dining_tabs_track_waiter: CREATE TRIGGER dining_tabs_track_waiter BEFORE INSERT OR UPDATE OF status ON public.dining_tabs FOR EACH ROW EXECUTE FUNCTION _dining_tabs_track_waiter() | garcom_v3_tab_guard: CREATE TRIGGER garcom_v3_tab_guard BEFORE UPDATE ON public.dining_tabs FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tab_guard() | garcom_v3_tab_tracking: CREATE TRIGGER garcom_v3_tab_tracking AFTER INSERT OR UPDATE OF status ON public.dining_tabs FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- order_items  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), order_id uuid NOT NULL, product_id uuid, product_name character varying(255) NOT NULL, quantity numeric(14,3) NOT NULL, unit_price numeric(10,2) NOT NULL, total_price numeric(10,2) NOT NULL, notes text, unit character varying(16) NOT NULL DEFAULT 'un'::character varying, original_unit_price numeric(10,2), discount_amount numeric(10,2) NOT NULL DEFAULT 0, item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying, offer_id uuid, card_id uuid, station text, fired_at timestamp with time zone, unit_cost numeric(12,4)
--   constraints: order_items_card_id_fkey: FOREIGN KEY (card_id) REFERENCES campaign_cards(id) ON DELETE SET NULL | order_items_custom_product: CHECK ((((item_kind)::text = 'CUSTOM'::text) = (product_id IS NULL))) | order_items_discount_amount_check: CHECK ((discount_amount >= (0)::numeric)) | order_items_item_kind_check: CHECK (((item_kind)::text = ANY ((ARRAY['PRODUCT'::character varying, 'OFFER'::character varying, 'CARD_PRODUCT'::character varying, 'CUSTOM'::character varying])::text[]))) | order_items_offer_id_fkey: FOREIGN KEY (offer_id) REFERENCES offers(id) ON DELETE SET NULL | order_items_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE | order_items_pkey: PRIMARY KEY (id) | order_items_product_id_fkey: FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT | order_items_quantity_check: CHECK ((quantity > (0)::numeric)) | order_items_station_check: CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text])))) | order_items_total_price_check: CHECK ((total_price >= (0)::numeric)) | order_items_unit_price_check: CHECK ((unit_price >= (0)::numeric))
--   índices: CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id) | CREATE INDEX menu_best_sellers_items_idx ON public.order_items USING btree (order_id, product_id) INCLUDE (quantity) | CREATE UNIQUE INDEX order_items_pkey ON public.order_items USING btree (id)
--   policies: online_payment_gate [RESTRICTIVE SELECT authenticated] USING (EXISTS ( SELECT 1 FROM orders o WHERE (o.id = order_items.order_id))) CHECK - | order_items_customer_select [PERMISSIVE SELECT public] USING (EXISTS ( SELECT 1 FROM (orders o JOIN customers c ON ((c.id = o.customer_id))) WHERE ((o.id = order_items.order_id) AND (c.user_id = auth.uid()) AND (c.tenant_id = o.tenant_id)))) CHECK - | order_items_staff_select [PERMISSIVE SELECT public] USING (is_ceo(auth.uid()) OR (EXISTS ( SELECT 1 FROM orders o WHERE ((o.id = order_items.order_id) AND (has_tenant_role(auth.uid(), o.tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text]) OR ((o.driver_id = auth.uid()) AND has_tenant_role(auth.uid(), o.tenant_id, ARRAY['DRIVER'::text]))))))) CHECK - | order_items_waiter_select [PERMISSIVE SELECT authenticated] USING (EXISTS ( SELECT 1 FROM orders o WHERE ((o.id = order_items.order_id) AND ((o.fulfillment_type)::text = 'DINE_IN'::text) AND has_tenant_scoped_role(o.tenant_id, ARRAY['WAITER'::text])))) CHECK -
--   triggers: carousel_order_guard: CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard() | order_item_dine_in_station: CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item() | order_item_product_options_snapshot: CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item() | pdv_sale_cost: CREATE TRIGGER pdv_sale_cost BEFORE INSERT ON public.order_items FOR EACH ROW WHEN ((new.product_id IS NOT NULL)) EXECUTE FUNCTION _pdv_sale_cost() | trg_order_items_protect: CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,anon=r/postgres,authenticated=r/postgres,service_role=arwdDxtm/postgres}
--
-- order_payments  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), order_id uuid, tenant_id uuid, provider text NOT NULL, provider_payment_id text, method text NOT NULL, amount numeric(12,2) NOT NULL, status text NOT NULL DEFAULT 'creating'::text, raw_status text, paid_at timestamp with time zone, application_fee numeric(12,2), brcode text, checkout_url text, expires_at timestamp with time zone, lease_until timestamp with time zone, created_at timestamp with time zone NOT NULL DEFAULT now(), retain_until timestamp with time zone NOT NULL DEFAULT (now() + '5 years'::interval), anonymized_at timestamp with time zone
--   constraints: order_payments_amount_check: CHECK ((amount > (0)::numeric)) | order_payments_application_fee_check: CHECK (((application_fee IS NULL) OR (application_fee = (0)::numeric))) | order_payments_check: CHECK (((provider <> 'manual_pix'::text) OR (method = 'pix'::text))) | order_payments_method_check: CHECK ((method = ANY (ARRAY['pix'::text, 'card'::text]))) | order_payments_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL | order_payments_order_id_key: UNIQUE (order_id) | order_payments_pkey: PRIMARY KEY (id) | order_payments_provider_check: CHECK ((provider = ANY (ARRAY['mercadopago'::text, 'pagbank'::text, 'infinitepay'::text, 'manual_pix'::text]))) | order_payments_provider_provider_payment_id_key: UNIQUE (provider, provider_payment_id) | order_payments_status_check: CHECK ((status = ANY (ARRAY['creating'::text, 'pending'::text, 'awaiting_confirmation'::text, 'paid'::text, 'failed'::text, 'expired'::text]))) | order_payments_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE SET NULL
--   índices: CREATE UNIQUE INDEX order_payments_order_id_key ON public.order_payments USING btree (order_id) | CREATE UNIQUE INDEX order_payments_pkey ON public.order_payments USING btree (id) | CREATE UNIQUE INDEX order_payments_provider_provider_payment_id_key ON public.order_payments USING btree (provider, provider_payment_id) | CREATE INDEX order_payments_retention ON public.order_payments USING btree (retain_until) WHERE ((anonymized_at IS NULL) OR (tenant_id IS NOT NULL)) | CREATE INDEX order_payments_tenant_status ON public.order_payments USING btree (tenant_id, status)
--   policies: online_payment_gate [RESTRICTIVE SELECT authenticated] USING (EXISTS ( SELECT 1 FROM orders o WHERE (o.id = order_payments.order_id))) CHECK - | order_payments_staff [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text]) CHECK -
--   triggers: payment_privacy_guard: CREATE TRIGGER payment_privacy_guard BEFORE INSERT OR UPDATE ON public.order_payments FOR EACH ROW EXECUTE FUNCTION _payment_privacy_guard()
--
-- orders  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, customer_id uuid, driver_id uuid, order_number integer NOT NULL DEFAULT nextval('orders_order_number_seq'::regclass), customer_name character varying(255) NOT NULL, customer_phone character varying(32) NOT NULL, customer_email character varying(255), delivery_address text NOT NULL, address_details jsonb, subtotal numeric(10,2) NOT NULL, delivery_fee numeric(10,2) NOT NULL DEFAULT 0.00, discount numeric(10,2) NOT NULL DEFAULT 0.00, total_amount numeric(10,2) NOT NULL, payment_method character varying(32) NOT NULL, payment_status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying, fulfillment_type character varying(32) NOT NULL DEFAULT 'DELIVERY'::character varying, status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying, notes text, origin character varying(32) NOT NULL DEFAULT 'direct'::character varying, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now(), prep_time_minutes integer, idempotency_key uuid, coupon_id uuid, coupon_code character varying(50), campaign_id uuid, card_id uuid, offer_id uuid, attribution_source character varying(16), store_delivery_share numeric(10,2), driver_payout numeric(10,2), driver_accepted_at timestamp with time zone, picked_up_at timestamp with time zone, delivered_at timestamp with time zone, tab_id uuid, round_no integer, ordered_by_session_id uuid, archived_at timestamp with time zone, archived_by uuid, awaiting_online_payment boolean NOT NULL DEFAULT false, waiter_id uuid, delivered_by uuid, totem_device_id uuid, operator_id uuid, register_id uuid, cash_session_id uuid, pdv_device_id uuid
--   constraints: orders_archive_state: CHECK ((((archived_at IS NULL) AND (archived_by IS NULL)) OR ((archived_at IS NOT NULL) AND (archived_by IS NOT NULL) AND ((status)::text = ANY ((ARRAY['CANCELLED'::character varying, 'DELIVERED'::character varying])::text[]))))) | orders_attribution_source_check: CHECK (((attribution_source IS NULL) OR ((attribution_source)::text = ANY ((ARRAY['CARD'::character varying, 'OFFER'::character varying, 'CAROUSEL'::character varying, 'COUPON'::character varying, 'DIRECT'::character varying])::text[])))) | orders_campaign_fk: FOREIGN KEY (tenant_id, campaign_id) REFERENCES campaigns(tenant_id, id) ON DELETE SET NULL (campaign_id) | orders_card_fk: FOREIGN KEY (tenant_id, card_id) REFERENCES campaign_cards(tenant_id, id) ON DELETE SET NULL (card_id) | orders_coupon_fk: FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id) ON DELETE SET NULL (coupon_id) | orders_customer_id_fkey: FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE SET NULL | orders_delivered_by_fkey: FOREIGN KEY (delivered_by) REFERENCES users(id) ON DELETE SET NULL | orders_delivery_fee_check: CHECK ((delivery_fee >= (0)::numeric)) | orders_dine_in_details_check: CHECK (((((fulfillment_type)::text = 'DINE_IN'::text) AND (tab_id IS NOT NULL) AND (round_no > 0)) OR (((fulfillment_type)::text <> 'DINE_IN'::text) AND (tab_id IS NULL) AND (round_no IS NULL) AND (ordered_by_session_id IS NULL)))) | orders_dine_in_session_tenant_fk: FOREIGN KEY (tenant_id, ordered_by_session_id) REFERENCES tab_sessions(tenant_id, id) ON DELETE SET NULL (ordered_by_session_id) | orders_dine_in_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | orders_discount_check: CHECK ((discount >= (0)::numeric)) | orders_driver_id_fkey: FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE SET NULL | orders_fee_split_nonneg: CHECK (((COALESCE(store_delivery_share, (0)::numeric) >= (0)::numeric) AND (COALESCE(driver_payout, (0)::numeric) >= (0)::numeric))) | orders_fulfillment_type_check: CHECK (((fulfillment_type)::text = ANY ((ARRAY['DELIVERY'::character varying, 'PICKUP'::character varying, 'DINE_IN'::character varying])::text[]))) | orders_offer_fk: FOREIGN KEY (tenant_id, offer_id) REFERENCES offers(tenant_id, id) ON DELETE SET NULL (offer_id) | orders_payment_method_check: CHECK (((payment_method)::text = ANY ((ARRAY['PIX'::character varying, 'CREDIT_CARD'::character varying, 'DEBIT_CARD'::character varying, 'CASH'::character varying])::text[]))) | orders_payment_status_check: CHECK (((payment_status)::text = ANY ((ARRAY['PENDING'::character varying, 'PAID'::character varying, 'PAYMENT_ON_DELIVERY'::character varying, 'REFUNDED'::character varying])::text[]))) | orders_pdv_cash_session_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | orders_pdv_device_fkey: FOREIGN KEY (pdv_device_id) REFERENCES pdv_devices(id) | orders_pdv_register_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) | orders_pkey: PRIMARY KEY (id) | orders_prep_time_minutes_check: CHECK (((prep_time_minutes IS NULL) OR ((prep_time_minutes >= 1) AND (prep_time_minutes <= 240)))) | orders_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying, 'READY'::character varying, 'WAITING_FOR_DRIVER'::character varying, 'OUT_FOR_DELIVERY'::character varying, 'DELIVERED'::character varying, 'CANCELLED'::character varying])::text[]))) | orders_subtotal_check: CHECK ((subtotal >= (0)::numeric)) | orders_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | orders_tenant_id_id_key: UNIQUE (tenant_id, id) | orders_total_amount_check: CHECK ((total_amount >= (0)::numeric)) | orders_total_consistency: CHECK ((total_amount = ((subtotal - discount) + delivery_fee))) | orders_totem_device_id_fkey: FOREIGN KEY (totem_device_id) REFERENCES totem_devices(id) ON DELETE SET NULL | orders_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--   índices: CREATE INDEX e23_orders_date ON public.orders USING btree (tenant_id, created_at) | CREATE INDEX e23_orders_operator ON public.orders USING btree (tenant_id, operator_id, created_at) WHERE (operator_id IS NOT NULL) | CREATE INDEX e23_orders_session ON public.orders USING btree (tenant_id, cash_session_id) WHERE (cash_session_id IS NOT NULL) | CREATE INDEX idx_orders_campaign ON public.orders USING btree (campaign_id) WHERE (campaign_id IS NOT NULL) | CREATE INDEX idx_orders_card ON public.orders USING btree (card_id) WHERE (card_id IS NOT NULL) | CREATE INDEX idx_orders_coupon ON public.orders USING btree (coupon_id) WHERE (coupon_id IS NOT NULL) | CREATE INDEX idx_orders_created ON public.orders USING btree (created_at DESC) | CREATE INDEX idx_orders_driver ON public.orders USING btree (driver_id, status, created_at DESC) | CREATE INDEX idx_orders_offer ON public.orders USING btree (offer_id) WHERE (offer_id IS NOT NULL) | CREATE INDEX idx_orders_tenant_offer_created ON public.orders USING btree (tenant_id, created_at) WHERE (offer_id IS NOT NULL) | CREATE INDEX idx_orders_tenant_status ON public.orders USING btree (tenant_id, status) | CREATE INDEX menu_best_sellers_orders_idx ON public.orders USING btree (tenant_id, created_at, id) WHERE (((status)::text <> ALL ((ARRAY['CANCELLED'::character varying, 'CANCELLED_BY_CUSTOMER'::character varying, 'REFUNDED'::character varying])::text[])) AND ((payment_status)::text <> 'REFUNDED'::text) AND (((payment_status)::text = 'PAID'::text) OR ((status)::text = 'DELIVERED'::text))) | CREATE INDEX menu_session_reorder_idx ON public.orders USING btree (tenant_id, ordered_by_session_id, tab_id, created_at) | CREATE INDEX orders_active_queue_v3 ON public.orders USING btree (tenant_id, created_at, id) WHERE ((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying])::text[])) | CREATE INDEX orders_awaiting_online_payment ON public.orders USING btree (tenant_id) WHERE awaiting_online_payment | CREATE UNIQUE INDEX orders_dine_in_idempotency_uidx ON public.orders USING btree (tenant_id, idempotency_key) WHERE (((fulfillment_type)::text = 'DINE_IN'::text) AND (idempotency_key IS NOT NULL)) | CREATE INDEX orders_dine_in_tab_round_idx ON public.orders USING btree (tenant_id, tab_id, round_no) WHERE ((fulfillment_type)::text = 'DINE_IN'::text) | CREATE INDEX orders_pdv_cash_session_idx ON public.orders USING btree (cash_session_id) WHERE (cash_session_id IS NOT NULL) | CREATE UNIQUE INDEX orders_pkey ON public.orders USING btree (id) | CREATE INDEX orders_tenant_archived_at_idx ON public.orders USING btree (tenant_id, archived_at) | CREATE UNIQUE INDEX orders_tenant_id_id_key ON public.orders USING btree (tenant_id, id) | CREATE INDEX orders_totem_device ON public.orders USING btree (totem_device_id) WHERE (totem_device_id IS NOT NULL) | CREATE INDEX orders_waiter_idx ON public.orders USING btree (tenant_id, waiter_id, created_at) WHERE (waiter_id IS NOT NULL) | CREATE UNIQUE INDEX uq_orders_tenant_idempotency ON public.orders USING btree (tenant_id, idempotency_key) WHERE (idempotency_key IS NOT NULL)
--   policies: entrega1_orders_minimize [RESTRICTIVE SELECT authenticated] USING ((_store_caller_role(tenant_id) IS NULL) OR ((_store_caller_role(tenant_id) <> 'KITCHEN'::text) AND (has_store_permission(tenant_id, 'view_orders'::text) OR has_store_permission(tenant_id, 'manage_orders'::text) OR (has_store_permission(tenant_id, 'waiter'::text) AND ((fulfillment_type)::text = 'DINE_IN'::text) AND _store_waiter_tab_visible(tab_id)) OR ((driver_id = auth.uid()) AND has_store_permission(tenant_id, 'view_assigned_orders'::text))))) CHECK - | entrega1_orders_write [RESTRICTIVE UPDATE authenticated] USING ((_store_caller_role(tenant_id) <> 'KITCHEN'::text) AND has_store_permission(tenant_id, 'manage_orders'::text)) CHECK ((_store_caller_role(tenant_id) <> 'KITCHEN'::text) AND has_store_permission(tenant_id, 'manage_orders'::text)) | orders_customer_select [PERMISSIVE SELECT public] USING (EXISTS ( SELECT 1 FROM customers c WHERE ((c.id = orders.customer_id) AND (c.user_id = auth.uid()) AND (c.tenant_id = orders.tenant_id)))) CHECK - | orders_driver_select_assigned [PERMISSIVE SELECT public] USING ((NOT awaiting_online_payment) AND _pr_b_driver(id)) CHECK - | orders_staff_select [PERMISSIVE SELECT public] USING ((NOT awaiting_online_payment) AND _pr_b_staff(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text])) CHECK - | orders_waiter_select [PERMISSIVE SELECT authenticated] USING (((fulfillment_type)::text = 'DINE_IN'::text) AND has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text])) CHECK -
--   triggers: aa_online_payment_transition_guard: CREATE TRIGGER aa_online_payment_transition_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('status') | ab_online_payment_flag_guard: CREATE TRIGGER ab_online_payment_flag_guard BEFORE UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('payment') | carousel_cancel_components: CREATE TRIGGER carousel_cancel_components AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _carousel_cancel_components() | delivery_order_tracking: CREATE TRIGGER delivery_order_tracking AFTER UPDATE OF status, delivered_at ON public.orders FOR EACH ROW EXECUTE FUNCTION _delivery_dispute_tracking_signal() | garcom_v3_order_total_guard: CREATE TRIGGER garcom_v3_order_total_guard BEFORE INSERT OR UPDATE OF tenant_id, tab_id, fulfillment_type, subtotal, status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_order_total_guard() | garcom_v3_order_tracking: CREATE TRIGGER garcom_v3_order_tracking AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal() | guard_online_payment_status: CREATE TRIGGER guard_online_payment_status BEFORE UPDATE OF payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_online_payment_status() | legal_customer_checkout: CREATE TRIGGER legal_customer_checkout BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _legal_business_gate() | online_payment_received_kitchen: CREATE TRIGGER online_payment_received_kitchen AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _orders_kitchen_signal() | online_payment_received_notify: CREATE TRIGGER online_payment_received_notify AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _pr_b_notify() | orders_cancel_driver_offers: CREATE TRIGGER orders_cancel_driver_offers AFTER UPDATE OF status, driver_id, awaiting_online_payment ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_cancel_driver_offers() | orders_dine_in_guard: CREATE TRIGGER orders_dine_in_guard BEFORE INSERT ON public.orders FOR EACH ROW WHEN ((((new.fulfillment_type)::text = 'DINE_IN'::text) AND (new.tab_id IS NOT NULL))) EXECUTE FUNCTION _orders_dine_in_guard() | orders_module_enabled_guard: CREATE TRIGGER orders_module_enabled_guard BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_order_module_enabled() | orders_release_driver: CREATE TRIGGER orders_release_driver AFTER UPDATE OF status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_release_driver() | orders_set_waiter: CREATE TRIGGER orders_set_waiter BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_set_waiter() | pdv_prevent_double_return: CREATE TRIGGER pdv_prevent_double_return BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.origin)::text = 'pos'::text) AND ((((new.status)::text = 'CANCELLED'::text) AND ((old.status)::text IS DISTINCT FROM (new.status)::text)) OR (((new.payment_status)::text = 'REFUNDED'::text) AND ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))))) EXECUTE FUNCTION private.pdv_prevent_double_return() | pr_b_orders_notify: CREATE TRIGGER pr_b_orders_notify AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _pr_b_notify() | salon_delivery_code_order_guard: CREATE TRIGGER salon_delivery_code_order_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_order_guard() | salon_order_create_delivery_code: CREATE TRIGGER salon_order_create_delivery_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_create_delivery_code() | salon_order_pickup_call: CREATE TRIGGER salon_order_pickup_call AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_pickup_call() | salon_order_seat: CREATE TRIGGER salon_order_seat AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_record_seat() | stock_order_reservation_lifecycle: CREATE TRIGGER stock_order_reservation_lifecycle AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _stock_order_reservation_lifecycle() | trg_orders_a_fee_split: CREATE TRIGGER trg_orders_a_fee_split BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_fee_split() | trg_orders_audit_changes: CREATE TRIGGER trg_orders_audit_changes AFTER UPDATE OF status, payment_status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_audit_changes() | trg_orders_before_delete_guard: CREATE TRIGGER trg_orders_before_delete_guard BEFORE DELETE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_before_delete_guard() | trg_orders_block_anonymous: CREATE TRIGGER trg_orders_block_anonymous BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes() | trg_orders_create_handoff_code: CREATE TRIGGER trg_orders_create_handoff_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_create_handoff_code() | trg_orders_kitchen_signal: CREATE TRIGGER trg_orders_kitchen_signal AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_kitchen_signal() | trg_orders_pickup_arrival_ins: CREATE TRIGGER trg_orders_pickup_arrival_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | trg_orders_pickup_arrival_upd: CREATE TRIGGER trg_orders_pickup_arrival_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync() | trg_orders_promo_lifecycle: CREATE TRIGGER trg_orders_promo_lifecycle AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.status)::text IS DISTINCT FROM (new.status)::text) OR ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))) EXECUTE FUNCTION _orders_promo_lifecycle() | trg_orders_protect_columns: CREATE TRIGGER trg_orders_protect_columns BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_protect_columns() | trg_orders_total_consistency: CREATE TRIGGER trg_orders_total_consistency BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_total_consistency_check() | trg_totem_arrival_payment_approved: CREATE TRIGGER trg_totem_arrival_payment_approved AFTER UPDATE OF payment_status ON public.orders FOR EACH ROW WHEN (((new.totem_device_id IS NOT NULL) AND ((new.payment_status)::text = 'PAID'::text))) EXECUTE FUNCTION _orders_pickup_arrival_sync() | tv_refresh_orders: CREATE TRIGGER tv_refresh_orders AFTER UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _tv_notify_refresh() | upsell_order_changed: CREATE TRIGGER upsell_order_changed AFTER INSERT OR UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _upsell_order_changed() | zz_totem_payment_transition_guard: CREATE TRIGGER zz_totem_payment_transition_guard BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _totem_payment_transition_guard()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arwDxtm/postgres}
--   PRODUÇÃO cols DIFERENTE: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, customer_id uuid, driver_id uuid, order_number integer NOT NULL DEFAULT nextval('orders_order_number_seq'::regclass), customer_name character varying(255) NOT NULL, customer_phone character varying(32) NOT NULL, customer_email character varying(255), delivery_address text NOT NULL, address_details jsonb, subtotal numeric(10,2) NOT NULL, delivery_fee numeric(10,2) NOT NULL DEFAULT 0.00, discount numeric(10,2) NOT NULL DEFAULT 0.00, total_amount numeric(10,2) NOT NULL, payment_method character varying(32) NOT NULL, payment_status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying, fulfillment_type character varying(32) NOT NULL DEFAULT 'DELIVERY'::character varying, status character varying(32) NOT NULL DEFAULT 'PENDING'::character varying, notes text, origin character varying(32) NOT NULL DEFAULT 'direct'::character varying, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now(), prep_time_minutes integer, idempotency_key uuid, coupon_id uuid, coupon_code character varying(50), campaign_id uuid, card_id uuid, offer_id uuid, attribution_source character varying(16), driver_accepted_at timestamp with time zone, picked_up_at timestamp with time zone, delivered_at timestamp with time zone, store_delivery_share numeric(10,2), driver_payout numeric(10,2), tab_id uuid, round_no integer, ordered_by_session_id uuid, archived_at timestamp with time zone, archived_by uuid, awaiting_online_payment boolean NOT NULL DEFAULT false, waiter_id uuid, delivered_by uuid, totem_device_id uuid, operator_id uuid, register_id uuid, cash_session_id uuid, pdv_device_id uuid
--   PRODUÇÃO cons DIFERENTE: chk_orders_prep_time: CHECK (((prep_time_minutes >= 1) AND (prep_time_minutes <= 240))) | orders_archive_state: CHECK ((((archived_at IS NULL) AND (archived_by IS NULL)) OR ((archived_at IS NOT NULL) AND (archived_by IS NOT NULL) AND ((status)::text = ANY ((ARRAY['CANCELLED'::character varying, 'DELIVERED'::character varying])::text[]))))) | orders_attribution_source_check: CHECK (((attribution_source IS NULL) OR ((attribution_source)::text = ANY ((ARRAY['CARD'::character varying, 'OFFER'::character varying, 'CAROUSEL'::character varying, 'COUPON'::character varying, 'DIRECT'::character varying])::text[])))) | orders_campaign_fk: FOREIGN KEY (tenant_id, campaign_id) REFERENCES campaigns(tenant_id, id) ON DELETE SET NULL (campaign_id) | orders_card_fk: FOREIGN KEY (tenant_id, card_id) REFERENCES campaign_cards(tenant_id, id) ON DELETE SET NULL (card_id) | orders_coupon_fk: FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id) ON DELETE SET NULL (coupon_id) | orders_customer_id_fkey: FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE SET NULL | orders_delivered_by_fkey: FOREIGN KEY (delivered_by) REFERENCES users(id) ON DELETE SET NULL | orders_delivery_fee_check: CHECK ((delivery_fee >= (0)::numeric)) | orders_dine_in_details_check: CHECK (((((fulfillment_type)::text = 'DINE_IN'::text) AND (tab_id IS NOT NULL) AND (round_no > 0)) OR (((fulfillment_type)::text <> 'DINE_IN'::text) AND (tab_id IS NULL) AND (round_no IS NULL) AND (ordered_by_session_id IS NULL)))) | orders_dine_in_session_tenant_fk: FOREIGN KEY (tenant_id, ordered_by_session_id) REFERENCES tab_sessions(tenant_id, id) ON DELETE SET NULL (ordered_by_session_id) | orders_dine_in_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE RESTRICT | orders_discount_check: CHECK ((discount >= (0)::numeric)) | orders_driver_id_fkey: FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE SET NULL | orders_fee_split_nonneg: CHECK (((COALESCE(store_delivery_share, (0)::numeric) >= (0)::numeric) AND (COALESCE(driver_payout, (0)::numeric) >= (0)::numeric))) | orders_fulfillment_type_check: CHECK (((fulfillment_type)::text = ANY ((ARRAY['DELIVERY'::character varying, 'PICKUP'::character varying, 'DINE_IN'::character varying])::text[]))) | orders_offer_fk: FOREIGN KEY (tenant_id, offer_id) REFERENCES offers(tenant_id, id) ON DELETE SET NULL (offer_id) | orders_payment_method_check: CHECK (((payment_method)::text = ANY ((ARRAY['PIX'::character varying, 'CREDIT_CARD'::character varying, 'DEBIT_CARD'::character varying, 'CASH'::character varying])::text[]))) | orders_payment_status_check: CHECK (((payment_status)::text = ANY ((ARRAY['PENDING'::character varying, 'PAID'::character varying, 'PAYMENT_ON_DELIVERY'::character varying, 'REFUNDED'::character varying])::text[]))) | orders_pdv_cash_session_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | orders_pdv_device_fkey: FOREIGN KEY (pdv_device_id) REFERENCES pdv_devices(id) | orders_pdv_register_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) | orders_pkey: PRIMARY KEY (id) | orders_status_check: CHECK (((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying, 'READY'::character varying, 'WAITING_FOR_DRIVER'::character varying, 'OUT_FOR_DELIVERY'::character varying, 'DELIVERED'::character varying, 'CANCELLED'::character varying])::text[]))) | orders_subtotal_check: CHECK ((subtotal >= (0)::numeric)) | orders_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | orders_tenant_id_id_key: UNIQUE (tenant_id, id) | orders_total_amount_check: CHECK ((total_amount >= (0)::numeric)) | orders_total_consistency: CHECK ((total_amount = ((subtotal - discount) + delivery_fee))) | orders_totem_device_id_fkey: FOREIGN KEY (totem_device_id) REFERENCES totem_devices(id) ON DELETE SET NULL | orders_waiter_id_fkey: FOREIGN KEY (waiter_id) REFERENCES users(id) ON DELETE SET NULL
--
-- pdv_cash_movements  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=ar/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, session_id uuid NOT NULL, kind text NOT NULL, method text NOT NULL DEFAULT 'CASH'::text, amount numeric(12,2) NOT NULL, reason text, order_id uuid, return_id uuid, created_by uuid NOT NULL, approved_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), client_key uuid
--   constraints: pdv_cash_movements_amount_check: CHECK ((abs(amount) <= (1000000)::numeric)) | pdv_cash_movements_check: CHECK (
CASE kind
    WHEN 'OPENING'::text THEN (amount >= (0)::numeric)
    WHEN 'ADJUSTMENT'::text THEN (amount <> (0)::numeric)
    ELSE (amount > (0)::numeric)
END) | pdv_cash_movements_kind_check: CHECK ((kind = ANY (ARRAY['OPENING'::text, 'SALE'::text, 'SUPPLY'::text, 'WITHDRAWAL'::text, 'REFUND'::text, 'ADJUSTMENT'::text]))) | pdv_cash_movements_method_check: CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT'::text, 'DEBIT'::text, 'VOUCHER'::text, 'OTHER'::text]))) | pdv_cash_movements_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_cash_movements_pkey: PRIMARY KEY (id) | pdv_cash_movements_reason_check: CHECK (((reason IS NULL) OR (length(reason) <= 300))) | pdv_cash_movements_tenant_id_session_id_fkey: FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id) | pdv_cash_return_fk: FOREIGN KEY (return_id) REFERENCES pdv_returns(id) NOT VALID
--   índices: CREATE UNIQUE INDEX pdv_cash_client_key ON public.pdv_cash_movements USING btree (session_id, client_key) WHERE (client_key IS NOT NULL) | CREATE UNIQUE INDEX pdv_cash_movements_one_opening ON public.pdv_cash_movements USING btree (session_id) WHERE (kind = 'OPENING'::text) | CREATE UNIQUE INDEX pdv_cash_movements_pkey ON public.pdv_cash_movements USING btree (id) | CREATE INDEX pdv_cash_movements_session_idx ON public.pdv_cash_movements USING btree (session_id, created_at) | CREATE INDEX pdv_cash_movements_tenant_idx ON public.pdv_cash_movements USING btree (tenant_id, created_at DESC)
--   policies: pdv_cash_movements_read [PERMISSIVE SELECT authenticated] USING ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean CHECK -
--   triggers: pdv_cash_movements_no_truncate: CREATE TRIGGER pdv_cash_movements_no_truncate BEFORE TRUNCATE ON public.pdv_cash_movements FOR EACH STATEMENT EXECUTE FUNCTION _pdv_cash_movements_immutable() | pdv_cash_movements_no_update: CREATE TRIGGER pdv_cash_movements_no_update BEFORE DELETE OR UPDATE ON public.pdv_cash_movements FOR EACH ROW EXECUTE FUNCTION _pdv_cash_movements_immutable()
--
-- pdv_cash_sessions  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arw/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, register_id uuid NOT NULL, device_id uuid, operator_id uuid NOT NULL, status text NOT NULL DEFAULT 'OPEN'::text, opening_float numeric(12,2) NOT NULL, opened_at timestamp with time zone NOT NULL DEFAULT now(), closed_at timestamp with time zone, closed_by uuid, close_mode text, counted jsonb, expected jsonb, difference jsonb, reconciled_by uuid, reconciled_at timestamp with time zone, notes text, reconcile_note text
--   constraints: pdv_cash_sessions_check: CHECK (((status = 'OPEN'::text) = (closed_at IS NULL))) | pdv_cash_sessions_close_mode_check: CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text])))) | pdv_cash_sessions_counted_check: CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text))) | pdv_cash_sessions_device_id_fkey: FOREIGN KEY (device_id) REFERENCES pdv_devices(id) | pdv_cash_sessions_difference_check: CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text))) | pdv_cash_sessions_expected_check: CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text))) | pdv_cash_sessions_notes_check: CHECK (((notes IS NULL) OR (length(notes) <= 1000))) | pdv_cash_sessions_opening_float_check: CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric))) | pdv_cash_sessions_pkey: PRIMARY KEY (id) | pdv_cash_sessions_reconcile_note_check: CHECK ((length(reconcile_note) <= 1000)) | pdv_cash_sessions_status_check: CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text]))) | pdv_cash_sessions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_cash_sessions_tenant_id_id_key: UNIQUE (tenant_id, id) | pdv_cash_sessions_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--   índices: CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions USING btree (tenant_id, operator_id) WHERE (status = 'OPEN'::text) | CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions USING btree (register_id) WHERE (status = 'OPEN'::text) | CREATE UNIQUE INDEX pdv_cash_sessions_pkey ON public.pdv_cash_sessions USING btree (id) | CREATE UNIQUE INDEX pdv_cash_sessions_tenant_id_id_key ON public.pdv_cash_sessions USING btree (tenant_id, id) | CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions USING btree (tenant_id, status, opened_at DESC)
--   policies: pdv_cash_sessions_read [PERMISSIVE SELECT authenticated] USING ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean CHECK -
--   triggers: pdv_e17_lock: CREATE TRIGGER pdv_e17_lock BEFORE UPDATE ON public.pdv_cash_sessions FOR EACH ROW EXECUTE FUNCTION _pdv_e17_lock()
--
-- pdv_devices  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, register_id uuid, kind text NOT NULL, name text NOT NULL, token_hash text NOT NULL, user_agent text, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), last_seen_at timestamp with time zone, revoked_at timestamp with time zone, revoked_by uuid
--   constraints: pdv_devices_kind_check: CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text]))) | pdv_devices_name_check: CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40))) | pdv_devices_pkey: PRIMARY KEY (id) | pdv_devices_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | pdv_devices_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id) | pdv_devices_token_hash_check: CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text)) | pdv_devices_token_hash_key: UNIQUE (token_hash) | pdv_devices_user_agent_check: CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)))
--   índices: CREATE UNIQUE INDEX pdv_devices_pkey ON public.pdv_devices USING btree (id) | CREATE INDEX pdv_devices_tenant_idx ON public.pdv_devices USING btree (tenant_id, revoked_at) | CREATE UNIQUE INDEX pdv_devices_token_hash_key ON public.pdv_devices USING btree (token_hash)
--   policies: -
--   triggers: -
--
-- pdv_registers  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, number integer NOT NULL, name text NOT NULL, active boolean NOT NULL DEFAULT true, scale_enabled boolean NOT NULL DEFAULT false, scale_protocol text NOT NULL DEFAULT 'NONE'::text, scale_baud integer NOT NULL DEFAULT 9600, customer_display_enabled boolean NOT NULL DEFAULT false, printer jsonb NOT NULL DEFAULT '{}'::jsonb, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_registers_name_check: CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40))) | pdv_registers_number_check: CHECK (((number >= 1) AND (number <= 999))) | pdv_registers_pkey: PRIMARY KEY (id) | pdv_registers_printer_check: CHECK (((jsonb_typeof(printer) = 'object'::text) AND (length((printer)::text) <= 4000))) | pdv_registers_scale_baud_check: CHECK ((scale_baud = ANY (ARRAY[2400, 4800, 9600, 19200]))) | pdv_registers_scale_protocol_check: CHECK ((scale_protocol = ANY (ARRAY['NONE'::text, 'TOLEDO_PRT'::text, 'FILIZOLA'::text, 'ELGIN_DP'::text]))) | pdv_registers_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | pdv_registers_tenant_id_id_key: UNIQUE (tenant_id, id) | pdv_registers_tenant_id_number_key: UNIQUE (tenant_id, number)
--   índices: CREATE UNIQUE INDEX pdv_registers_pkey ON public.pdv_registers USING btree (id) | CREATE UNIQUE INDEX pdv_registers_tenant_id_id_key ON public.pdv_registers USING btree (tenant_id, id) | CREATE UNIQUE INDEX pdv_registers_tenant_id_number_key ON public.pdv_registers USING btree (tenant_id, number)
--   policies: -
--   triggers: -
--
-- pdv_sale_payments  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, order_id uuid NOT NULL, cash_session_id uuid NOT NULL, method text NOT NULL, amount numeric(12,2) NOT NULL, received_amount numeric(12,2), change_amount numeric(12,2) NOT NULL DEFAULT 0, reference text, created_by uuid NOT NULL, created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_sale_payments_amount_check: CHECK (((amount > (0)::numeric) AND (amount < 'Infinity'::numeric))) | pdv_sale_payments_cash_session_id_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | pdv_sale_payments_change_amount_check: CHECK (((change_amount >= (0)::numeric) AND (change_amount < 'Infinity'::numeric))) | pdv_sale_payments_check: CHECK (((method = 'CASH'::text) OR ((received_amount IS NULL) AND (change_amount = (0)::numeric)))) | pdv_sale_payments_check1: CHECK (
CASE
    WHEN (received_amount IS NULL) THEN (change_amount = (0)::numeric)
    ELSE (received_amount = (amount + change_amount))
END) | pdv_sale_payments_method_check: CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT_CARD'::text, 'DEBIT_CARD'::text, 'OTHER'::text]))) | pdv_sale_payments_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_sale_payments_pkey: PRIMARY KEY (id) | pdv_sale_payments_reference_check: CHECK ((length(reference) <= 120)) | pdv_sale_payments_tenant_id_cash_session_id_fkey: FOREIGN KEY (tenant_id, cash_session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
--   índices: CREATE INDEX pdv_sale_payments_order_idx ON public.pdv_sale_payments USING btree (tenant_id, order_id) | CREATE UNIQUE INDEX pdv_sale_payments_pkey ON public.pdv_sale_payments USING btree (id) | CREATE INDEX pdv_sale_payments_session_idx ON public.pdv_sale_payments USING btree (cash_session_id)
--   policies: pdv_sale_payments_read [PERMISSIVE SELECT authenticated] USING (EXISTS ( SELECT FROM pdv_cash_sessions s WHERE ((s.id = pdv_sale_payments.cash_session_id) AND (s.tenant_id = pdv_sale_payments.tenant_id)))) CHECK -
--   triggers: pdv_sale_payments_immutable: CREATE TRIGGER pdv_sale_payments_immutable BEFORE DELETE OR UPDATE ON public.pdv_sale_payments FOR EACH ROW EXECUTE FUNCTION _pdv_sale_payments_immutable()
--
-- tab_events  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, tab_id uuid NOT NULL, event_type text NOT NULL, actor_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tab_events_actor_id_fkey: FOREIGN KEY (actor_id) REFERENCES users(id) ON DELETE SET NULL | tab_events_event_type_check: CHECK ((event_type = ANY (ARRAY['SESSION_APPROVED'::text, 'SERVICE_FEE_REMOVED'::text, 'ITEM_CANCELLED'::text, 'DISCOUNT'::text, 'TAB_CLOSED'::text]))) | tab_events_pkey: PRIMARY KEY (id) | tab_events_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE CASCADE | tab_events_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX tab_events_pkey ON public.tab_events USING btree (id) | CREATE INDEX tab_events_tenant_tab_idx ON public.tab_events USING btree (tenant_id, tab_id, created_at)
--   policies: tab_events_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- tab_payments  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, tab_id uuid NOT NULL, method text NOT NULL, amount_cents integer NOT NULL, change_given_cents integer NOT NULL DEFAULT 0, received_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tab_payments_amount_cents_check: CHECK ((amount_cents > 0)) | tab_payments_change_given_cents_check: CHECK ((change_given_cents >= 0)) | tab_payments_change_method_check: CHECK (((method = 'CASH'::text) OR (change_given_cents = 0))) | tab_payments_method_check: CHECK ((method = ANY (ARRAY['CASH'::text, 'CREDIT_CARD'::text, 'DEBIT_CARD'::text, 'PIX'::text, 'CAIXA'::text]))) | tab_payments_pkey: PRIMARY KEY (id) | tab_payments_received_by_fkey: FOREIGN KEY (received_by) REFERENCES users(id) ON DELETE SET NULL | tab_payments_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE CASCADE | tab_payments_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX tab_payments_pkey ON public.tab_payments USING btree (id) | CREATE INDEX tab_payments_tenant_tab_idx ON public.tab_payments USING btree (tenant_id, tab_id)
--   policies: tab_payments_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- tab_pix_charges  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, tab_id uuid NOT NULL, provider text NOT NULL DEFAULT 'mercadopago'::text, provider_payment_id text, amount_cents integer NOT NULL, status text NOT NULL DEFAULT 'creating'::text, raw_status text, brcode text, expires_at timestamp with time zone, lease_until timestamp with time zone, paid_at timestamp with time zone, needs_review boolean NOT NULL DEFAULT false, review_reason text, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tab_pix_charges_amount_cents_check: CHECK ((amount_cents > 0)) | tab_pix_charges_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL | tab_pix_charges_pkey: PRIMARY KEY (id) | tab_pix_charges_provider_check: CHECK ((provider = 'mercadopago'::text)) | tab_pix_charges_provider_provider_payment_id_key: UNIQUE (provider, provider_payment_id) | tab_pix_charges_review_reason_check: CHECK (((review_reason IS NULL) OR (char_length(review_reason) <= 120))) | tab_pix_charges_status_check: CHECK ((status = ANY (ARRAY['creating'::text, 'pending'::text, 'paid'::text, 'expired'::text, 'cancelled'::text, 'failed'::text]))) | tab_pix_charges_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tab_pix_charges_tenant_id_tab_id_fkey: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE CASCADE
--   índices: CREATE UNIQUE INDEX tab_pix_charges_one_live ON public.tab_pix_charges USING btree (tab_id) WHERE (status = ANY (ARRAY['creating'::text, 'pending'::text])) | CREATE UNIQUE INDEX tab_pix_charges_pkey ON public.tab_pix_charges USING btree (id) | CREATE UNIQUE INDEX tab_pix_charges_provider_provider_payment_id_key ON public.tab_pix_charges USING btree (provider, provider_payment_id) | CREATE INDEX tab_pix_charges_tenant_tab ON public.tab_pix_charges USING btree (tenant_id, tab_id, created_at DESC)
--   policies: tab_pix_charges_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK -
--   triggers: -
--
-- tab_sessions  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, tab_id uuid NOT NULL, auth_user_id uuid NOT NULL, display_name text NOT NULL, device_id text NOT NULL, approved_by uuid, approved_at timestamp with time zone, expires_at timestamp with time zone NOT NULL DEFAULT (now() + '06:00:00'::interval), created_at timestamp with time zone NOT NULL DEFAULT now(), ended_at timestamp with time zone, ended_reason text, approval_requested_at timestamp with time zone, joined_via text NOT NULL DEFAULT 'QR'::text
--   constraints: tab_sessions_approval_expiry_check: CHECK (((approved_at IS NULL) OR (approved_at <= expires_at))) | tab_sessions_approved_by_fkey: FOREIGN KEY (approved_by) REFERENCES users(id) ON DELETE SET NULL | tab_sessions_auth_user_id_fkey: FOREIGN KEY (auth_user_id) REFERENCES auth.users(id) ON DELETE CASCADE | tab_sessions_device_id_check: CHECK (((length(device_id) >= 1) AND (length(device_id) <= 120))) | tab_sessions_display_name_check: CHECK (((length(btrim(display_name)) >= 1) AND (length(btrim(display_name)) <= 80))) | tab_sessions_ended_reason_check: CHECK (((ended_reason IS NULL) OR (ended_reason = ANY (ARRAY['REMOVED'::text, 'STAFF_RESET'::text, 'TAB_CLOSED'::text, 'REJECTED'::text, 'TRANSFERRED'::text])))) | tab_sessions_joined_via_check: CHECK ((joined_via = ANY (ARRAY['QR'::text, 'INVITE'::text, 'STAFF'::text]))) | tab_sessions_pkey: PRIMARY KEY (id) | tab_sessions_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE CASCADE | tab_sessions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tab_sessions_tenant_id_id_key: UNIQUE (tenant_id, id) | tab_sessions_tenant_user_device_key: UNIQUE (tenant_id, auth_user_id, device_id, tab_id)
--   índices: CREATE INDEX tab_sessions_auth_user_idx ON public.tab_sessions USING btree (auth_user_id, expires_at) | CREATE INDEX tab_sessions_pending_idx ON public.tab_sessions USING btree (tenant_id, tab_id) WHERE ((approved_at IS NULL) AND (ended_at IS NULL)) | CREATE UNIQUE INDEX tab_sessions_pkey ON public.tab_sessions USING btree (id) | CREATE UNIQUE INDEX tab_sessions_tenant_id_id_key ON public.tab_sessions USING btree (tenant_id, id) | CREATE UNIQUE INDEX tab_sessions_tenant_user_device_key ON public.tab_sessions USING btree (tenant_id, auth_user_id, device_id, tab_id)
--   policies: tab_sessions_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK -
--   triggers: salon_session_seat: CREATE TRIGGER salon_session_seat AFTER INSERT ON public.tab_sessions FOR EACH ROW EXECUTE FUNCTION _salon_record_seat() | tab_sessions_guard: CREATE TRIGGER tab_sessions_guard BEFORE INSERT ON public.tab_sessions FOR EACH ROW EXECUTE FUNCTION _tab_sessions_guard()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- tenant_modules  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: tenant_id uuid NOT NULL, module_key text NOT NULL, enabled boolean NOT NULL DEFAULT false, config jsonb NOT NULL DEFAULT '{}'::jsonb, updated_by uuid, updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: tenant_modules_module_key_check: CHECK ((module_key = ANY (ARRAY['addons'::text, 'barcode'::text, 'counter'::text, 'credit_tab'::text, 'delivery'::text, 'dine_in'::text, 'kds'::text, 'loyalty'::text, 'nota_fiscal'::text, 'pickup'::text, 'pos'::text, 'printing'::text, 'quotes'::text, 'reserve_exchange'::text, 'scheduling'::text, 'service_fee'::text, 'store_presentation'::text, 'street_vendor'::text, 'substitution'::text, 'totem'::text, 'variants'::text, 'weight'::text]))) | tenant_modules_pkey: PRIMARY KEY (tenant_id, module_key) | tenant_modules_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tenant_modules_updated_by_fkey: FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
--   índices: CREATE INDEX idx_tenant_modules_enabled ON public.tenant_modules USING btree (tenant_id, module_key) WHERE enabled | CREATE UNIQUE INDEX tenant_modules_pkey ON public.tenant_modules USING btree (tenant_id, module_key)
--   policies: tenant_modules_select_members [PERMISSIVE SELECT authenticated] USING is_tenant_module_member(tenant_id) CHECK -
--   triggers: salon_delivery_code_setting_guard: CREATE TRIGGER salon_delivery_code_setting_guard BEFORE INSERT OR UPDATE OF config ON public.tenant_modules FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_setting_guard()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--   PRODUÇÃO cons DIFERENTE: tenant_modules_module_key_check: CHECK ((module_key = ANY (ARRAY['addons'::text, 'barcode'::text, 'counter'::text, 'credit_tab'::text, 'delivery'::text, 'dine_in'::text, 'kds'::text, 'loyalty'::text, 'pickup'::text, 'pos'::text, 'printing'::text, 'quotes'::text, 'reserve_exchange'::text, 'scheduling'::text, 'service_fee'::text, 'store_presentation'::text, 'street_vendor'::text, 'substitution'::text, 'totem'::text, 'variants'::text, 'weight'::text]))) | tenant_modules_pkey: PRIMARY KEY (tenant_id, module_key) | tenant_modules_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | tenant_modules_updated_by_fkey: FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
--
-- waiter_calls  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, tab_id uuid NOT NULL, type text NOT NULL, status text NOT NULL DEFAULT 'OPEN'::text, created_at timestamp with time zone NOT NULL DEFAULT now(), handled_by uuid, handled_at timestamp with time zone, payment_choice text, cash_tendered_cents integer, route text NOT NULL DEFAULT 'ALL'::text, assigned_to uuid, accepted_by uuid, accepted_at timestamp with time zone, dispatched_by uuid, dispatched_at timestamp with time zone, escalated_at timestamp with time zone, order_id uuid
--   constraints: waiter_calls_accepted_by_fkey: FOREIGN KEY (accepted_by) REFERENCES users(id) ON DELETE SET NULL | waiter_calls_assigned_to_fkey: FOREIGN KEY (assigned_to) REFERENCES users(id) ON DELETE SET NULL | waiter_calls_dispatched_by_fkey: FOREIGN KEY (dispatched_by) REFERENCES users(id) ON DELETE SET NULL | waiter_calls_handled_by_fkey: FOREIGN KEY (handled_by) REFERENCES users(id) ON DELETE SET NULL | waiter_calls_order_tenant_fk: FOREIGN KEY (tenant_id, order_id) REFERENCES orders(tenant_id, id) ON DELETE CASCADE | waiter_calls_payment_choice_check: CHECK ((payment_choice = ANY (ARRAY['CAIXA'::text, 'CARD'::text, 'CASH'::text, 'PIX'::text]))) | waiter_calls_pkey: PRIMARY KEY (id) | waiter_calls_route_check: CHECK ((route = ANY (ARRAY['ALL'::text, 'ASSIGNED'::text, 'CENTRAL'::text]))) | waiter_calls_status_check: CHECK ((status = ANY (ARRAY['OPEN'::text, 'HANDLED'::text, 'CANCELLED'::text]))) | waiter_calls_tab_tenant_fk: FOREIGN KEY (tenant_id, tab_id) REFERENCES dining_tabs(tenant_id, id) ON DELETE CASCADE | waiter_calls_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | waiter_calls_type_check: CHECK ((type = ANY (ARRAY['CALL'::text, 'BILL'::text, 'HELP'::text])))
--   índices: CREATE UNIQUE INDEX waiter_calls_one_open_order ON public.waiter_calls USING btree (order_id) WHERE ((order_id IS NOT NULL) AND (status = 'OPEN'::text)) | CREATE UNIQUE INDEX waiter_calls_pkey ON public.waiter_calls USING btree (id) | CREATE INDEX waiter_calls_tenant_open_idx ON public.waiter_calls USING btree (tenant_id, created_at) WHERE (status = 'OPEN'::text)
--   policies: entrega1_waiter_calls_read [RESTRICTIVE SELECT authenticated] USING ((_store_caller_role(tenant_id) IS DISTINCT FROM 'WAITER'::text) OR has_store_permission(tenant_id, 'waiter'::text)) CHECK - | waiter_calls_staff_read [PERMISSIVE SELECT authenticated] USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'WAITER'::text, 'CASHIER'::text]) CHECK - | waiter_calls_waiter_routing [RESTRICTIVE SELECT authenticated] USING _waiter_call_visible(tenant_id, route, assigned_to, accepted_by, status, created_at, escalated_at, handled_by) CHECK -
--   triggers: garcom_v3_call_accepted: CREATE TRIGGER garcom_v3_call_accepted AFTER UPDATE OF accepted_by ON public.waiter_calls FOR EACH ROW EXECUTE FUNCTION _garcom_v3_call_accepted() | salon_call_transfer_route: CREATE TRIGGER salon_call_transfer_route BEFORE UPDATE OF tab_id ON public.waiter_calls FOR EACH ROW WHEN ((new.status = 'OPEN'::text)) EXECUTE FUNCTION _waiter_calls_route() | waiter_calls_guard: CREATE TRIGGER waiter_calls_guard BEFORE INSERT ON public.waiter_calls FOR EACH ROW EXECUTE FUNCTION _waiter_calls_guard() | waiter_calls_route: CREATE TRIGGER waiter_calls_route BEFORE INSERT ON public.waiter_calls FOR EACH ROW EXECUTE FUNCTION _waiter_calls_route()
--   PRODUÇÃO acl DIFERENTE: {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--
-- === DEFINIÇÕES COMPLETAS (staging; produção igual após normalizar CR) ===

-- _dine_in_config(uuid)
CREATE OR REPLACE FUNCTION public._dine_in_config(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT COALESCE(tm.config, '{}'::jsonb)
  FROM public.tenant_modules tm
  WHERE tm.tenant_id = p_tenant AND tm.module_key = 'dine_in' AND tm.enabled
$function$

;

-- _dining_tabs_close_sessions()
CREATE OR REPLACE FUNCTION public._dining_tabs_close_sessions()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 UPDATE public.tab_sessions SET expires_at = LEAST(expires_at, now()), ended_at = now(), ended_reason = 'TAB_CLOSED'
 WHERE tenant_id = NEW.tenant_id AND tab_id = NEW.id AND ended_at IS NULL;
 UPDATE public.dining_tab_invites SET revoked_at = now() WHERE tenant_id = NEW.tenant_id AND tab_id = NEW.id AND revoked_at IS NULL;
 DELETE FROM public.dining_tab_tables WHERE tenant_id = NEW.tenant_id AND tab_id = NEW.id;
 RETURN NEW;
END;
$function$

;

-- _garcom_v3_tab_guard()
CREATE OR REPLACE FUNCTION public._garcom_v3_tab_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_total integer; v_paid bigint; v_pix bigint;
BEGIN
 IF OLD.status IN ('CLOSED','CANCELLED') AND NEW.status IS DISTINCT FROM OLD.status THEN
  RAISE EXCEPTION 'TAB_CLOSED: esta comanda não pode ser reaberta.';
 END IF;
 IF (NEW.service_fee_removed,NEW.service_fee_percent) IS DISTINCT FROM (OLD.service_fee_removed,OLD.service_fee_percent)
  AND EXISTS(SELECT 1 FROM public.tab_pix_charges c WHERE c.tenant_id=OLD.tenant_id AND c.tab_id=OLD.id AND c.status IN ('creating','pending')) THEN
  RAISE EXCEPTION 'TAB_PAYMENT_IN_PROGRESS: cancele a cobrança antes de alterar o total.';
 END IF;
 IF NEW.status='CANCELLED' AND OLD.status<>'CANCELLED' AND public._tab_total_cents(OLD.tenant_id,OLD.id)>0 THEN
  RAISE EXCEPTION 'PAYMENT_REQUIRED: conta com consumo só encerra após pagamento.';
 END IF;
 IF NEW.status='CLOSED' AND OLD.status<>'CLOSED' THEN
  v_total:=public._tab_total_cents(OLD.tenant_id,OLD.id);
  SELECT COALESCE(sum(tp.amount_cents),0),COALESCE(sum(tp.amount_cents) FILTER(WHERE tp.method='PIX'),0) INTO v_paid,v_pix
   FROM public.tab_payments tp WHERE tp.tenant_id=OLD.tenant_id AND tp.tab_id=OLD.id;
  IF v_total<=0 OR v_paid<>v_total THEN RAISE EXCEPTION 'PAYMENT_REQUIRED: pagamento integral confirmado é obrigatório.' USING ERRCODE='P0402'; END IF;
  IF v_pix>0 AND NOT EXISTS(SELECT 1 FROM public.tab_pix_charges c WHERE c.tenant_id=OLD.tenant_id AND c.tab_id=OLD.id AND c.status='paid' AND c.paid_at IS NOT NULL AND NOT c.needs_review AND c.amount_cents=v_pix) THEN
   RAISE EXCEPTION 'PIX_NOT_CONFIRMED: pagamento Pix ainda não confirmado.' USING ERRCODE='P0402';
  END IF;
 END IF;
 RETURN NEW;
END;
$function$

;

-- _online_payment_transition_guard()
CREATE OR REPLACE FUNCTION public._online_payment_transition_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF current_setting('dc.totem_approve_order', true) IS NOT DISTINCT FROM OLD.id::text
    AND OLD.totem_device_id IS NOT NULL
    AND NEW.totem_device_id IS NOT DISTINCT FROM OLD.totem_device_id
    AND NEW.tenant_id IS NOT DISTINCT FROM OLD.tenant_id
    AND NEW.payment_status='PAID'
    AND NEW.status IN ('CONFIRMED','PREPARING','READY') THEN
   NEW.awaiting_online_payment := false;
   RETURN NEW;
 END IF;
 IF TG_ARGV[0]='status' AND (OLD.awaiting_online_payment OR NEW.awaiting_online_payment) THEN
   IF NEW.status<>'CANCELLED' THEN
     IF OLD.totem_device_id IS NOT NULL THEN
       RAISE EXCEPTION 'TOTEM_PAYMENT_REQUIRED' USING ERRCODE='42501';
     END IF;
     RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
   END IF;
   IF current_setting('role',true) NOT IN ('service_role','none') AND NOT EXISTS(
     SELECT 1 FROM public.customers c WHERE c.id=OLD.customer_id AND c.tenant_id=OLD.tenant_id AND c.user_id=auth.uid()) THEN
     RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
   END IF;
 END IF;
 IF OLD.awaiting_online_payment AND NEW.payment_status='PAID' THEN
   IF OLD.status='CANCELLED' THEN RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501'; END IF;
   -- Provider charges already require service_role via guard_online_payment_status.
   -- Legacy manual PIX may be confirmed only by an active OWNER/MANAGER.
   IF current_setting('role',true) NOT IN ('service_role','none')
     AND NOT (public._pr_b_staff(OLD.tenant_id,ARRAY['OWNER','MANAGER']) AND (
 (OLD.payment_method='PIX' AND NOT EXISTS(SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id))
 OR EXISTS(SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id AND p.tenant_id=OLD.tenant_id
 AND p.provider IN ('manual_pix','infinitepay') AND p.status='paid'))) THEN
     RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
   END IF;
   NEW.awaiting_online_payment:=false;
 ELSIF OLD.awaiting_online_payment AND NOT NEW.awaiting_online_payment THEN
   RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
 ELSIF NEW.awaiting_online_payment IS DISTINCT FROM OLD.awaiting_online_payment
   AND current_setting('role',true) NOT IN ('service_role','none') THEN
   RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $function$

;

-- _pdv_cash_expected(uuid)
CREATE OR REPLACE FUNCTION public._pdv_cash_expected(sid uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_object_agg(k,total) FROM (
 SELECT k,coalesce(sum(CASE WHEN kind IN ('WITHDRAWAL','REFUND') THEN -amount ELSE amount END),0) total
 FROM unnest(ARRAY['CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER']) k
 LEFT JOIN private.pdv_settled_movements ON session_id=sid AND method=k GROUP BY k) totals
$function$

;

-- _pdv_cash_lock(text,text)
CREATE OR REPLACE FUNCTION public._pdv_cash_lock(token text, perm text)
 RETURNS pdv_cash_sessions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices:=public._pdv_device_by_token(token);
 s public.pdv_cash_sessions;
BEGIN
 IF d.id IS NULL OR d.kind<>'POS' OR d.revoked_at IS NOT NULL THEN RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho inválido.'; END IF;
 IF NOT public._pdv_v2_enabled(d.tenant_id) THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV desativado.'; END IF;
 IF NOT EXISTS(SELECT FROM public.staff_profiles p JOIN public.tenant_users u USING(tenant_id,user_id)
 WHERE p.tenant_id=d.tenant_id AND p.user_id=auth.uid() AND p.active AND u.status='ACTIVE')
 OR (perm IS NOT NULL AND NOT public._store_user_permission(auth.uid(),d.tenant_id,perm))
 THEN RAISE EXCEPTION 'POS_FORBIDDEN: sem permissão para esta ação.'; END IF;
 IF NOT public._rate_limit_hit('pdv_cash',auth.uid()::text,d.tenant_id,120,60)
 THEN RAISE EXCEPTION 'RATE_LIMITED: tente novamente em instantes.'; END IF;
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=d.tenant_id AND operator_id=auth.uid()
 AND (register_id=d.register_id OR (d.register_id IS NULL AND device_id=d.id))
 ORDER BY (status='OPEN') DESC,opened_at DESC LIMIT 1 FOR UPDATE;
 IF s.id IS NULL THEN RAISE EXCEPTION 'CASH_SESSION_REQUIRED: abra o caixa.'; END IF;
 IF s.status<>'OPEN' THEN RAISE EXCEPTION 'CASH_SESSION_CLOSED: caixa já fechado.'; END IF;
 RETURN s;
END $function$

;

-- _pdv_cash_movements_immutable()
CREATE OR REPLACE FUNCTION public._pdv_cash_movements_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RAISE EXCEPTION 'CASH_MOVEMENT_IMMUTABLE: movimento de caixa não pode ser alterado nem apagado; registre um ajuste.' USING ERRCODE = '42501';
END $function$

;

-- _pdv_cash_session_json(uuid)
CREATE OR REPLACE FUNCTION public._pdv_cash_session_json(p_session uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object('id', s.id, 'tenant_id', s.tenant_id, 'status', s.status,
    'register', jsonb_build_object('id', r.id, 'number', r.number, 'name', r.name),
    'device_id', s.device_id, 'operator_id', s.operator_id, 'operator_name', public._pdv_operator_name(s.tenant_id, s.operator_id),
    'opening_float', s.opening_float, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
    'movements', (SELECT count(*) FROM public.pdv_cash_movements m WHERE m.session_id = s.id))
  FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id = s.register_id
  WHERE s.id = p_session;
$function$

;

-- _pdv_cash_settings(uuid)
CREATE OR REPLACE FUNCTION public._pdv_cash_settings(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_build_object(
 'pdv_blind_close',CASE WHEN jsonb_typeof(c->'pdv_blind_close')='boolean' THEN c->'pdv_blind_close' ELSE 'true'::jsonb END,
 'pdv_show_difference',c->'pdv_show_difference' IS NOT DISTINCT FROM 'true'::jsonb,
 'pdv_withdrawal_limit',CASE WHEN jsonb_typeof(w)='number' AND w>='0'::jsonb THEN w ELSE '200'::jsonb END,
 'pdv_close_diff_limit',CASE WHEN jsonb_typeof(d)='number' AND d>='0'::jsonb THEN d ELSE '5'::jsonb END)
 FROM (SELECT config c,config->'pdv_withdrawal_limit' w,config->'pdv_close_diff_limit' d
 FROM (SELECT (SELECT config FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos') config) settings) m
$function$

;

-- _pdv_consume(uuid,text,numeric,text,uuid)
CREATE OR REPLACE FUNCTION public._pdv_consume(sid uuid, operation text, val numeric, secret text, ref uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.pdv_approvals;
BEGIN
 IF secret IS NULL THEN RAISE EXCEPTION 'APPROVAL_REQUIRED: solicite autorização do gerente.'; END IF;
 SELECT * INTO a FROM public.pdv_approvals WHERE token_hash=public._sha256_hex(secret)
 AND requested_by=auth.uid() AND session_id=sid AND action=operation AND amount=val
 AND result='GRANTED' AND consumed_at IS NULL FOR UPDATE;
 IF a.id IS NULL OR a.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'APPROVAL_INVALID: solicite nova autorização.'; END IF;
 UPDATE public.pdv_approvals SET consumed_at=clock_timestamp(),consumed_ref=ref WHERE id=a.id;
 RETURN a.approver_id;
END $function$

;

-- _pdv_device_by_token(text)
CREATE OR REPLACE FUNCTION public._pdv_device_by_token(p_token text)
 RETURNS pdv_devices
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT d.* FROM public.pdv_devices d JOIN public.tenants t ON t.id = d.tenant_id
  WHERE d.token_hash = public._pdv_token_hash(p_token) AND d.revoked_at IS NULL AND t.status = 'ACTIVE';
$function$

;

-- _pdv_e17_card(pdv_cash_sessions)
CREATE OR REPLACE FUNCTION public._pdv_e17_card(s pdv_cash_sessions)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
SELECT public._pdv_cash_session_json(s.id)||jsonb_build_object(
 'expected',coalesce(s.expected,public._pdv_cash_expected(s.id)),
 'difference',s.difference,'delta',(SELECT sum(value::numeric) FROM jsonb_each(s.difference)),
 'return_count',(SELECT count(*) FROM public.pdv_returns WHERE session_id=s.id),
     'return_total',coalesce(sum(amount) FILTER(WHERE kind='REFUND'),0),'sale_count',count(DISTINCT order_id) FILTER(WHERE kind='SALE'),
 'total',coalesce(sum(amount) FILTER(WHERE kind='SALE'),0),
 'withdrawal',coalesce(sum(amount) FILTER(WHERE kind='WITHDRAWAL'),0),
 'supply',coalesce(sum(amount) FILTER(WHERE kind='SUPPLY'),0),
 'methods',(SELECT jsonb_object_agg(method,total) FROM (
   SELECT method,sum(amount) total FROM private.pdv_settled_movements WHERE session_id=s.id AND kind='SALE' GROUP BY method) v),
 'approvals',(SELECT count(*) FROM public.pdv_approvals WHERE session_id=s.id),
 'last_sale',(SELECT to_jsonb(v) FROM (
   SELECT r.summary->>'order_number' number,min(m.created_at) at_time,sum(m.amount) amount
   FROM private.pdv_settled_movements m JOIN private.pdv_e6_receipts r USING(order_id)
   WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary ORDER BY 2 DESC,1 DESC LIMIT 1) v))
 FROM private.pdv_settled_movements WHERE session_id=s.id
$function$

;

-- _pdv_operator_name(uuid,uuid)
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

-- _pdv_sale_payments_immutable()
CREATE OR REPLACE FUNCTION public._pdv_sale_payments_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    RAISE EXCEPTION 'PAYMENT_IMMUTABLE: pagamentos do PDV não podem ser alterados ou excluídos.';
END $function$

;

-- _pdv_v2_enabled(uuid)
CREATE OR REPLACE FUNCTION public._pdv_v2_enabled(p_tenant uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.tenant_modules m JOIN public.tenants t ON t.id = m.tenant_id
    WHERE m.tenant_id = p_tenant AND m.module_key = 'pos' AND m.enabled AND t.status = 'ACTIVE'
      AND COALESCE(m.config, '{}'::jsonb) -> 'pdv_v2' = 'true'::jsonb);
$function$

;

-- _salon_lock_tenant(uuid)
CREATE OR REPLACE FUNCTION public._salon_lock_tenant(p_tenant uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF p_tenant IS NOT NULL THEN PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('salon-topology:'||p_tenant::text,0)); END IF;
END $function$

;

-- _salon_tab_for_table(uuid)
CREATE OR REPLACE FUNCTION public._salon_tab_for_table(p_table uuid)
 RETURNS uuid
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT x.id FROM (SELECT t.id,t.opened_at FROM public.dining_tabs t WHERE t.table_id=p_table AND t.status IN('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT')
 UNION ALL SELECT t.id,t.opened_at FROM public.dining_tab_tables m JOIN public.dining_tabs t ON t.id=m.tab_id AND t.tenant_id=m.tenant_id WHERE m.table_id=p_table AND t.status IN('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT')) x ORDER BY x.opened_at LIMIT 1;
$function$

;

-- _store_role_defaults(text)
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

-- _store_user_permission(uuid,uuid,text)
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

-- _tab_can_collect(uuid,uuid)
CREATE OR REPLACE FUNCTION public._tab_can_collect(p_tab uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT public._store_user_permission(p_user,(SELECT tenant_id FROM public.dining_tabs WHERE id=p_tab),'manage_tables') AND EXISTS (
  SELECT 1 FROM public.dining_tabs tb JOIN public.tenant_users tu ON tu.tenant_id=tb.tenant_id AND tu.user_id=p_user AND tu.status='ACTIVE'
  JOIN public.tenants t ON t.id=tb.tenant_id AND t.status='ACTIVE'
  WHERE tb.id=p_tab AND public._dine_in_config(tb.tenant_id) IS NOT NULL AND COALESCE((public._dine_in_config(tb.tenant_id)->>'salon_open')::boolean,true) AND (
   tu.role_id='OWNER' OR (tu.role_id IN ('MANAGER','CASHIER') AND COALESCE(public._dine_in_config(tb.tenant_id)->'close_roles','["OWNER","MANAGER","CASHIER"]'::jsonb) ? tu.role_id)
   OR (tu.role_id='WAITER' AND tb.status IN ('WAITER_AUTHORIZED','AWAITING_PAYMENT','CLOSED') AND tb.waiter_authorized_at IS NOT NULL AND tb.waiter_authorized_by IS NOT NULL AND public._waiter_serves_tab(p_tab,p_user)))
 );
$function$

;

-- _tab_total_cents(uuid,uuid)
CREATE OR REPLACE FUNCTION public._tab_total_cents(p_tenant uuid, p_tab uuid)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tab public.dining_tabs; v_subtotal numeric; v_fee numeric;
BEGIN
  SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id = p_tab AND tb.tenant_id = p_tenant;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT COALESCE(sum(o.subtotal), 0) INTO v_subtotal FROM public.orders o
  WHERE o.tenant_id = p_tenant AND o.tab_id = p_tab AND o.fulfillment_type = 'DINE_IN' AND o.status <> 'CANCELLED';
  v_fee := CASE WHEN v_tab.service_fee_removed THEN 0 ELSE round(v_subtotal * v_tab.service_fee_percent / 100, 2) END;
  RETURN round((v_subtotal + v_fee) * 100)::integer;
END;
$function$

;

-- _table_active_tab(uuid,uuid)
CREATE OR REPLACE FUNCTION public._table_active_tab(p_tenant uuid, p_table uuid)
 RETURNS uuid
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT t.id FROM public.dining_tabs t WHERE t.tenant_id=p_tenant AND t.id=public._salon_tab_for_table(p_table);
$function$

;

-- _tenant_role_of_caller(uuid)
CREATE OR REPLACE FUNCTION public._tenant_role_of_caller(p_tenant_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT tu.role_id
    FROM public.tenant_users tu
    JOIN public.tenants t ON t.id = tu.tenant_id
    WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant_id
      AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE'
    LIMIT 1;
$function$

;

-- cancel_tab_pix(uuid,uuid)
CREATE OR REPLACE FUNCTION public.cancel_tab_pix(p_tab uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tab public.dining_tabs;
BEGIN
 PERFORM public._salon_lock_tenant((SELECT tenant_id FROM public.dining_tabs WHERE id=p_tab));

 SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id=p_tab FOR UPDATE;
 IF NOT FOUND OR NOT public._tab_can_collect(p_tab,p_user) THEN RAISE EXCEPTION 'Acesso negado.' USING ERRCODE='42501'; END IF;
 UPDATE public.tab_pix_charges SET status='cancelled',raw_status='staff_cancelled',brcode=NULL,lease_until=NULL
 WHERE tab_id=p_tab AND tenant_id=v_tab.tenant_id AND status IN ('creating','pending');
 UPDATE public.dining_tabs SET status=CASE WHEN waiter_authorized_at IS NOT NULL AND waiter_authorized_by IS NOT NULL THEN 'WAITER_AUTHORIZED' ELSE 'BILL_REQUESTED' END
 WHERE id=p_tab AND tenant_id=v_tab.tenant_id AND status='AWAITING_PAYMENT';
 PERFORM public._tab_access_log(v_tab.tenant_id,p_tab,'PIX_CANCELLED','STAFF',p_user,NULL);
END;
$function$

;

-- close_tab(uuid,jsonb)
CREATE OR REPLACE FUNCTION public.close_tab(p_tab_id uuid, p_payments jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_tenant uuid;
  v_role text;
  v_config jsonb;
  v_tab public.dining_tabs;
  v_subtotal numeric;
  v_fee numeric;
  v_total_cents integer;
  v_paid integer;
  v_payment jsonb;
  v_method text;
  v_amount integer;
  v_change integer;
BEGIN
 PERFORM public._salon_lock_tenant((SELECT tenant_id FROM public.dining_tabs WHERE id=p_tab_id));
 IF NOT public.has_store_permission((SELECT tenant_id FROM public.dining_tabs WHERE id=p_tab_id),'manage_tables') THEN RAISE EXCEPTION 'FORBIDDEN: sem acesso às mesas.' USING ERRCODE='42501'; END IF;
  SELECT tb.* INTO v_tab FROM public.dining_tabs tb WHERE tb.id = p_tab_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'TAB_NOT_FOUND: comanda não encontrada.'; END IF;
  v_tenant := v_tab.tenant_id;
  v_role := public._tenant_role_of_caller(v_tenant);
  IF auth.uid() IS NULL OR COALESCE(v_role, '') NOT IN ('OWNER', 'MANAGER', 'CASHIER', 'WAITER') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para encerrar a conta.' USING ERRCODE = '42501';
  END IF;
  v_config := public._dine_in_config(v_tenant);
  IF v_config IS NULL THEN RAISE EXCEPTION 'MODULE_DISABLED: salão indisponível.'; END IF;

  -- B4: Garçom SÓ pode fechar se o dono autorizou (WAITER_AUTHORIZED).
  IF v_role = 'WAITER' THEN
    IF NOT public._tab_can_collect(p_tab_id, auth.uid()) THEN
      RAISE EXCEPTION 'WAITER_NOT_AUTHORIZED: garçom não autorizado a fechar esta comanda.' USING ERRCODE = '42501';
    END IF;
  ELSE
    IF v_role <> 'OWNER' AND NOT (COALESCE(v_config -> 'close_roles', '["OWNER","MANAGER","CASHIER"]'::jsonb) ? v_role) THEN
      RAISE EXCEPTION 'FORBIDDEN: seu papel não está autorizado a encerrar contas.' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF v_tab.status NOT IN ('OPEN', 'BILL_REQUESTED', 'WAITER_AUTHORIZED', 'AWAITING_PAYMENT') THEN
    RAISE EXCEPTION 'TAB_CLOSED: esta conta já foi encerrada.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.tab_pix_charges c WHERE c.tenant_id=v_tenant AND c.tab_id=p_tab_id AND c.status IN ('creating','pending')) THEN
    RAISE EXCEPTION 'PIX_NOT_CONFIRMED: cancele o Pix pendente antes de confirmar outro pagamento.' USING ERRCODE='P0402';
  END IF;
  IF EXISTS (SELECT 1 FROM public.tab_payments tp WHERE tp.tenant_id=v_tenant AND tp.tab_id=p_tab_id) THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_RECORDED: pagamento já registrado; confira a conta.';
  END IF;
  IF p_payments IS NULL OR jsonb_typeof(p_payments) <> 'array' OR jsonb_array_length(p_payments) = 0 THEN
    RAISE EXCEPTION 'PAYMENT_REQUIRED: informe ao menos um pagamento.';
  END IF;

  SELECT COALESCE(sum(o.subtotal), 0) INTO v_subtotal FROM public.orders o
  WHERE o.tenant_id = v_tenant AND o.tab_id = p_tab_id AND o.fulfillment_type = 'DINE_IN' AND o.status <> 'CANCELLED';
  v_fee := CASE WHEN v_tab.service_fee_removed THEN 0 ELSE round(v_subtotal * v_tab.service_fee_percent / 100, 2) END;
  v_total_cents := round((v_subtotal + v_fee) * 100)::integer;
  SELECT sum((p.value ->> 'amount_cents')::integer) INTO v_paid FROM jsonb_array_elements(p_payments) p;
  IF v_paid IS DISTINCT FROM v_total_cents THEN
    RAISE EXCEPTION 'PAYMENT_TOTAL_MISMATCH: pagamentos devem totalizar R$ %.', (v_total_cents::numeric / 100);
  END IF;

  FOR v_payment IN SELECT value FROM jsonb_array_elements(p_payments) LOOP
    v_method := v_payment ->> 'method';
    v_amount := (v_payment ->> 'amount_cents')::integer;
    v_change := COALESCE((v_payment ->> 'change_given_cents')::integer, 0);
    IF v_method IS NULL OR v_amount IS NULL OR v_method NOT IN ('CASH', 'CREDIT_CARD', 'DEBIT_CARD', 'PIX', 'CAIXA') OR v_amount <= 0
       OR v_change < 0 OR (v_method <> 'CASH' AND v_change <> 0) THEN
      RAISE EXCEPTION 'INVALID_PAYMENT: forma ou valor de pagamento inválido.';
    END IF;

    -- A5: Regra crítica: se o pagamento for PIX, ele SÓ pode fechar se o Pix estiver pago/confirmado!
    IF v_method = 'PIX' THEN
      IF NOT EXISTS (
        SELECT 1 FROM public.tab_pix_charges c
        WHERE c.tab_id = p_tab_id AND c.tenant_id = v_tenant
          AND c.status = 'paid' AND c.paid_at IS NOT NULL
          AND NOT c.needs_review AND c.amount_cents = v_total_cents
          AND v_amount = v_total_cents AND jsonb_array_length(p_payments)=1
      ) THEN
        RAISE EXCEPTION 'PIX_NOT_CONFIRMED: o pagamento via Pix ainda não foi confirmado.' USING ERRCODE = 'P0402';
      END IF;
    END IF;

    INSERT INTO public.tab_payments (tenant_id, tab_id, method, amount_cents, change_given_cents, received_by)
    VALUES (v_tenant, p_tab_id, v_method, v_amount, v_change, auth.uid());
  END LOOP;

  UPDATE public.dining_tabs SET status = 'CLOSED', closed_at = now()
  WHERE id = p_tab_id AND tenant_id = v_tenant;
  UPDATE public.waiter_calls SET status = 'HANDLED', handled_by = auth.uid(), handled_at = now()
  WHERE tenant_id = v_tenant AND tab_id = p_tab_id AND status = 'OPEN';
  INSERT INTO public.tab_events (tenant_id, tab_id, event_type, actor_id, details)
  VALUES (v_tenant, p_tab_id, 'TAB_CLOSED', auth.uid(), jsonb_build_object('total_cents', v_total_cents, 'service_fee', v_fee));
END;
$function$

;

-- confirm_order_payment(uuid,jsonb,uuid)
CREATE OR REPLACE FUNCTION public.confirm_order_payment(p_id uuid, p_confirmation jsonb, p_manual_user uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_payment public.order_payments%ROWTYPE; v_order public.orders%ROWTYPE; v_order_id uuid;
BEGIN
 SELECT order_id INTO v_order_id FROM public.order_payments WHERE id=p_id;
 SELECT * INTO v_order FROM public.orders WHERE id=v_order_id FOR UPDATE;
 SELECT * INTO v_payment FROM public.order_payments WHERE id=p_id FOR UPDATE;
 IF v_payment.id IS NULL OR v_payment.anonymized_at IS NOT NULL OR v_payment.order_id IS NULL THEN RAISE EXCEPTION 'Pagamento indisponível.'; END IF;
 IF p_manual_user IS NOT NULL AND NOT (public._store_user_permission(p_manual_user,v_payment.tenant_id,'manage_orders') OR public._store_user_permission(p_manual_user,v_payment.tenant_id,'manage_cashier')) THEN RAISE EXCEPTION 'FORBIDDEN: sem permissão para receber pagamentos.' USING ERRCODE='42501'; END IF;
 IF v_payment.status='paid' THEN RETURN; END IF;
 IF (v_order.status='CANCELLED' AND
 (p_manual_user IS NOT NULL OR NOT EXISTS(SELECT FROM private.pdv_pix_void WHERE order_id=v_order_id))) OR v_order.payment_status IN ('PAID','REFUNDED') OR v_payment.amount<>v_order.total_amount
 THEN RAISE EXCEPTION 'Pedido não aceita confirmação.'; END IF;
 IF p_manual_user IS NOT NULL THEN
  IF v_payment.provider NOT IN ('manual_pix','infinitepay') OR v_payment.status<>'awaiting_confirmation' OR NOT EXISTS(
   SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id=tu.tenant_id
   WHERE tu.tenant_id=v_payment.tenant_id AND tu.user_id=p_manual_user AND tu.status='ACTIVE' AND tu.role_id IN ('OWNER','MANAGER','CASHIER') AND t.status='ACTIVE')
  THEN RAISE EXCEPTION 'Confirmação manual não permitida.' USING ERRCODE='42501'; END IF;
 ELSE
  IF v_payment.provider NOT IN ('mercadopago','pagbank') OR (p_confirmation->>'currency') IS DISTINCT FROM 'BRL'
   OR (p_confirmation->>'orderId') IS DISTINCT FROM v_payment.order_id::text
   OR (p_confirmation->>'amountCents')::numeric IS DISTINCT FROM (v_order.total_amount*100)
   OR coalesce((p_confirmation->>'paid')::boolean,false) IS NOT TRUE
   OR nullif(p_confirmation->>'providerPaymentId','') IS NULL
  THEN RAISE EXCEPTION 'Confirmação do provedor inválida.'; END IF;
 END IF;
 UPDATE public.order_payments SET status='paid',paid_at=now(),raw_status=CASE WHEN p_manual_user IS NOT NULL THEN 'manual_confirmed' ELSE left(p_confirmation->>'rawStatus',80) END,
  provider_payment_id=coalesce(p_confirmation->>'providerPaymentId',provider_payment_id) WHERE id=p_id;
 IF v_order.status='CANCELLED' THEN
  UPDATE private.pdv_pix_void SET review_at=now() WHERE order_id=v_order_id;
  RETURN;
 END IF;
 UPDATE public.orders SET payment_status='PAID',awaiting_online_payment=false,updated_at=now() WHERE id=v_payment.order_id;
 PERFORM public.log_audit_event('ONLINE_PAYMENT_CONFIRMED','orders',
  CASE WHEN p_manual_user IS NULL THEN 'Confirmação consultada no provedor' ELSE 'Confirmação manual pela equipe autorizada' END,
  v_payment.order_id::text,'PENDING','PAID',v_payment.tenant_id);
END; $function$

;

-- confirm_tab_pix(uuid,jsonb)
CREATE OR REPLACE FUNCTION public.confirm_tab_pix(p_id uuid, p_confirmation jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_charge public.tab_pix_charges;
  v_tab public.dining_tabs;
  v_raw text;
  v_total integer;
  v_closed boolean := false;
  v_reason text := null;
BEGIN
 PERFORM public._salon_lock_tenant((SELECT tenant_id FROM public.tab_pix_charges WHERE id=p_id));

  SELECT c.tab_id INTO v_charge.tab_id FROM public.tab_pix_charges c WHERE c.id = p_id;
  IF v_charge.tab_id IS NULL THEN RAISE EXCEPTION 'Pagamento indisponível.'; END IF;
  SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id = v_charge.tab_id FOR UPDATE;
  SELECT * INTO v_charge FROM public.tab_pix_charges c WHERE c.id = p_id FOR UPDATE;
  IF v_charge.status = 'paid' THEN
    RETURN jsonb_build_object('status', 'paid', 'closed', v_tab.status = 'CLOSED', 'needs_review', v_charge.needs_review);
  END IF;
  v_raw := left(COALESCE(p_confirmation ->> 'rawStatus', ''), 40);
  IF COALESCE((p_confirmation ->> 'paid')::boolean, false) IS NOT TRUE THEN
    UPDATE public.tab_pix_charges SET raw_status = v_raw,
      status = CASE WHEN status = 'pending' AND v_raw IN ('rejected','cancelled','canceled','declined') THEN 'failed'
                    WHEN status = 'pending' AND v_raw = 'expired' THEN 'expired' ELSE status END,
      brcode = CASE WHEN v_raw IN ('rejected','cancelled','canceled','declined','expired') THEN NULL ELSE brcode END
    WHERE id = p_id RETURNING * INTO v_charge;
    IF v_charge.status NOT IN ('creating','pending') THEN
      UPDATE public.dining_tabs SET status=CASE WHEN waiter_authorized_at IS NOT NULL AND waiter_authorized_by IS NOT NULL THEN 'WAITER_AUTHORIZED' ELSE 'BILL_REQUESTED' END WHERE id=v_charge.tab_id AND tenant_id=v_charge.tenant_id AND status='AWAITING_PAYMENT' AND NOT EXISTS (SELECT 1 FROM public.tab_pix_charges c WHERE c.tenant_id=v_charge.tenant_id AND c.tab_id=v_charge.tab_id AND c.status IN ('creating','pending'));
    END IF;
    RETURN jsonb_build_object('status', v_charge.status, 'closed', false, 'needs_review', false);
  END IF;
  IF v_charge.provider_payment_id IS NULL OR p_confirmation ->> 'providerPaymentId' IS DISTINCT FROM v_charge.provider_payment_id
     OR p_confirmation ->> 'orderId' IS DISTINCT FROM ('tab:' || v_charge.tab_id::text)
     OR p_confirmation ->> 'currency' IS DISTINCT FROM 'BRL'
     OR (p_confirmation ->> 'amountCents')::integer IS DISTINCT FROM v_charge.amount_cents THEN
    RAISE EXCEPTION 'Confirmação não corresponde à cobrança.';
  END IF;

  v_total := public._tab_total_cents(v_charge.tenant_id, v_charge.tab_id);
  IF v_charge.status = 'pending' AND v_tab.status = 'AWAITING_PAYMENT' AND v_total = v_charge.amount_cents
     AND NOT EXISTS (SELECT 1 FROM public.tab_payments tp WHERE tp.tenant_id = v_charge.tenant_id AND tp.tab_id = v_charge.tab_id) THEN
    -- Record provider confirmation before the close guard checks the payment ledger.
    UPDATE public.tab_pix_charges SET status='paid', paid_at=now(), needs_review=false WHERE id=p_id AND tenant_id=v_charge.tenant_id;
    INSERT INTO public.tab_payments (tenant_id, tab_id, method, amount_cents, change_given_cents, received_by)
    VALUES (v_charge.tenant_id, v_charge.tab_id, 'PIX', v_charge.amount_cents, 0, NULL);
    UPDATE public.dining_tabs SET status = 'CLOSED', closed_at = now() WHERE id = v_charge.tab_id AND tenant_id = v_charge.tenant_id;
    UPDATE public.waiter_calls SET status = 'HANDLED', handled_at = now()
    WHERE tenant_id = v_charge.tenant_id AND tab_id = v_charge.tab_id AND status = 'OPEN';
    INSERT INTO public.tab_events (tenant_id, tab_id, event_type, actor_id, details)
    VALUES (v_charge.tenant_id, v_charge.tab_id, 'TAB_CLOSED', NULL,
            jsonb_build_object('total_cents', v_total, 'via', 'pix_mercadopago', 'charge_id', v_charge.id));
    v_closed := true;
  ELSE
    v_reason := CASE WHEN v_tab.status NOT IN ('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT') THEN 'Conta já encerrada quando o PIX foi pago'
                     ELSE 'Total da conta mudou depois do PIX' END;
    IF v_tab.status IN ('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT') THEN
      INSERT INTO public.waiter_calls (tenant_id, tab_id, type) VALUES (v_charge.tenant_id, v_charge.tab_id, 'HELP');
    END IF;
  END IF;
  UPDATE public.tab_pix_charges SET status = 'paid', paid_at = now(), raw_status = v_raw, brcode = NULL, lease_until = NULL,
    needs_review = NOT v_closed, review_reason = v_reason
  WHERE id = p_id;
  RETURN jsonb_build_object('status', 'paid', 'closed', v_closed, 'needs_review', NOT v_closed);
END;
$function$

;

-- e23_channel(uuid,uuid,uuid,text,text)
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

-- get_dine_in_order_table_labels(uuid,uuid[])
CREATE OR REPLACE FUNCTION public.get_dine_in_order_table_labels(p_tenant_id uuid, p_order_ids uuid[])
 RETURNS TABLE(order_id uuid, table_label text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_ceo(auth.uid()) OR
    public.has_tenant_role(auth.uid(), p_tenant_id, ARRAY['OWNER', 'MANAGER', 'OPERATOR', 'CASHIER', 'DELIVERY_MANAGER'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: acesso negado aos rótulos das mesas.' USING ERRCODE = '42501';
  END IF;

  IF cardinality(p_order_ids) > 500 THEN
    RAISE EXCEPTION 'TOO_MANY_ORDERS: máximo de 500 pedidos por consulta.' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  SELECT o.id, dt.label
  FROM (SELECT * FROM public.orders WHERE NOT awaiting_online_payment) o
  JOIN public.dining_tabs tb ON tb.id = o.tab_id AND tb.tenant_id = o.tenant_id
  JOIN public.dining_tables dt ON dt.id = COALESCE((SELECT z.table_id FROM public._salon_order_seats z WHERE z.order_id=o.id AND z.tenant_id=o.tenant_id),tb.table_id) AND dt.tenant_id = tb.tenant_id
  WHERE o.tenant_id = p_tenant_id
    AND o.fulfillment_type = 'DINE_IN'
    AND o.id = ANY(COALESCE(p_order_ids, ARRAY[]::uuid[]));
END;
$function$

;

-- get_tab_pix_charge(uuid,uuid)
CREATE OR REPLACE FUNCTION public.get_tab_pix_charge(p_tab uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tab public.dining_tabs; v_charge public.tab_pix_charges;
BEGIN
 SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id=p_tab;
 IF NOT FOUND OR NOT public._tab_can_collect(p_tab,p_user) THEN RAISE EXCEPTION 'Acesso negado.' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_charge FROM public.tab_pix_charges c WHERE c.tab_id=p_tab AND c.tenant_id=v_tab.tenant_id ORDER BY c.created_at DESC,c.id DESC LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('charge',to_jsonb(v_charge)-'lease_until'-'created_by','tab_status',v_tab.status,'slug',(SELECT t.slug FROM public.tenants t WHERE t.id=v_tab.tenant_id));
END;
$function$

;

-- guard_online_payment_status()
CREATE OR REPLACE FUNCTION public.guard_online_payment_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.payment_status IS DISTINCT FROM OLD.payment_status AND EXISTS(
  SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id) THEN
  IF current_setting('role',true) IS DISTINCT FROM 'service_role' AND NOT (
 NEW.payment_status='PAID' AND public._pr_b_staff(OLD.tenant_id,ARRAY['OWNER','MANAGER']) AND EXISTS(
 SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id AND p.tenant_id=OLD.tenant_id
 AND p.provider IN ('manual_pix','infinitepay') AND p.status='paid' AND p.paid_at IS NOT NULL)) THEN
   RAISE EXCEPTION 'Use a confirmação segura do pagamento.' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END; $function$

;

-- has_store_permission(uuid,text)
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$

;

-- list_payments_to_confirm(uuid)
CREATE OR REPLACE FUNCTION public.list_payments_to_confirm(p_tenant uuid)
 RETURNS TABLE(order_number integer, amount numeric, method text, created_at timestamp with time zone, customer_first_name text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NOT public._pr_b_staff(p_tenant,ARRAY['OWNER','MANAGER']) THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT o.order_number::integer,o.total_amount::numeric,o.payment_method::text,o.created_at,
 split_part(btrim(o.customer_name),' ',1)
 FROM public.orders o LEFT JOIN public.order_payments p ON p.order_id=o.id AND p.tenant_id=o.tenant_id
 WHERE o.tenant_id=p_tenant AND o.awaiting_online_payment AND o.status NOT IN ('CANCELLED','DELIVERED')
 AND ((p.provider IN ('manual_pix','infinitepay') AND p.status='awaiting_confirmation')
 OR (p.id IS NULL AND o.payment_method='PIX')) ORDER BY o.created_at;
END $function$

;

-- log_audit_event(character varying,character varying,text,character varying,text,text,uuid)
CREATE OR REPLACE FUNCTION public.log_audit_event(p_action character varying, p_resource character varying, p_details text, p_resource_id character varying DEFAULT NULL::character varying, p_previous_value text DEFAULT NULL::text, p_new_value text DEFAULT NULL::text, p_tenant_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_user_role VARCHAR(32) := 'ANONYMOUS';
    v_user_name VARCHAR(255) := 'Sistema';
    v_tenant_id UUID := p_tenant_id;
    v_tenant_name VARCHAR(255) := NULL;
    v_is_ceo BOOLEAN := false;
    v_log_id UUID;
BEGIN
    IF v_user_id IS NOT NULL THEN
        SELECT u.name, tu.role_id, COALESCE(v_tenant_id, tu.tenant_id)
        INTO v_user_name, v_user_role, v_tenant_id
        FROM public.users u
        LEFT JOIN public.tenant_users tu ON tu.user_id = u.id AND tu.status = 'ACTIVE'
        WHERE u.id = v_user_id
        LIMIT 1;

        v_is_ceo := public.is_ceo(v_user_id);
    END IF;

    IF v_tenant_id IS NOT NULL THEN
        SELECT name INTO v_tenant_name FROM public.tenants WHERE id = v_tenant_id;
    END IF;

    INSERT INTO public.audit_logs (
        user_id,
        user_name,
        user_role,
        tenant_id,
        tenant_name,
        action,
        resource,
        resource_id,
        details,
        previous_value,
        new_value,
        is_ceo_support
    ) VALUES (
        COALESCE(v_user_id::text, 'system'),
        CASE WHEN p_action IN ('HANDOFF_CODE_RESET','ORDER_PICKUP_CONFIRMED','ORDER_DELIVERY_CONFIRMED','ORDER_ASSIGNED_DRIVER') THEN split_part(btrim(COALESCE(v_user_name,'Sistema')),' ',1) ELSE COALESCE(v_user_name,'Sistema') END,
        COALESCE(v_user_role, 'SYSTEM'),
        v_tenant_id,
        v_tenant_name,
        p_action,
        p_resource,
        p_resource_id,
        p_details,
        p_previous_value,
        p_new_value,
        v_is_ceo
    ) RETURNING id INTO v_log_id;

    RETURN v_log_id;
END;
$function$

;

-- pdv_cash_movement(text,text,numeric,text,text,uuid,text)
CREATE OR REPLACE FUNCTION public.pdv_cash_movement(p_device_token text, p_kind text, p_amount numeric, p_reason_code text, p_reason_text text, p_client_key uuid, p_approval_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_cash_movement');
 m public.pdv_cash_movements;
 label text;
 detail text:=nullif(btrim(p_reason_text),'');
 replay boolean;
 manager uuid;
 mid uuid:=gen_random_uuid();
BEGIN
 IF p_client_key IS NULL OR p_amount IS NULL OR p_amount NOT BETWEEN .01 AND 100000 OR round(p_amount,2)<>p_amount
 THEN RAISE EXCEPTION 'INVALID_AMOUNT: confira o valor e a chave.'; END IF;
 label:=CASE
 WHEN p_kind IN ('SUPPLY','WITHDRAWAL') AND p_reason_code='OUTRO' AND length(detail)>=3 THEN 'Outro'
 WHEN p_kind='SUPPLY' AND p_reason_code='REFORCO_TROCO' THEN 'Reforço de troco'
 WHEN p_kind='WITHDRAWAL' THEN CASE p_reason_code WHEN 'COFRE' THEN 'Cofre' WHEN 'DEPOSITO_BANCO' THEN 'Depósito bancário'
 WHEN 'PAGAMENTO_FORNECEDOR' THEN 'Pagamento de fornecedor' WHEN 'TROCO_OUTRO_CAIXA' THEN 'Troco para outro caixa' END END;
 IF label IS NULL OR length(concat_ws(': ',label,detail))>300 THEN RAISE EXCEPTION 'INVALID_REASON: confira o motivo.'; END IF;
 label:=concat_ws(': ',label,detail);
 SELECT * INTO m FROM public.pdv_cash_movements WHERE session_id=s.id AND client_key=p_client_key;
 replay:=FOUND;
 IF replay THEN
   IF (m.kind,m.amount,m.reason) IS DISTINCT FROM (p_kind,p_amount,label)
   THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave usada em outro movimento.'; END IF;
 ELSE
   IF p_kind='WITHDRAWAL' THEN
     IF p_amount>(public._pdv_cash_expected(s.id)->>'CASH')::numeric THEN RAISE EXCEPTION 'WITHDRAWAL_EXCEEDS_CASH: dinheiro insuficiente para sangria.'; END IF;
     IF p_amount>(public._pdv_cash_settings(s.tenant_id)->>'pdv_withdrawal_limit')::numeric THEN
       manager:=public._pdv_consume(s.id,p_kind,p_amount,p_approval_token,mid);
     END IF;
   END IF;
   INSERT INTO public.pdv_cash_movements(id,tenant_id,session_id,kind,amount,reason,created_by,approved_by,client_key)
   VALUES(mid,s.tenant_id,s.id,p_kind,p_amount,label,s.operator_id,manager,p_client_key) RETURNING * INTO m;
 END IF;
 RETURN jsonb_build_object('id',m.id,'kind',m.kind,'amount',m.amount,'reason',m.reason,'created_at',m.created_at,
 'operator',public._pdv_operator_name(s.tenant_id,m.created_by),'approved_by',m.approved_by,
 'approver',CASE WHEN m.approved_by IS NOT NULL THEN public._pdv_operator_name(s.tenant_id,m.approved_by) END,'replayed',replay);
END $function$

;

-- pdv_cash_session_detail(uuid,uuid)
CREATE OR REPLACE FUNCTION public.pdv_cash_session_detail(p_tenant uuid, p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE s public.pdv_cash_sessions;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND id=p_session;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: Caixa indisponível.'; END IF;
 RETURN public._pdv_e17_card(s)||jsonb_build_object('returns',coalesce((SELECT jsonb_agg(receipt ORDER BY receipt->>'created_at' DESC)
   FROM private.pdv_return_receipts WHERE session_id=s.id),'[]'),'pix_reviews',(SELECT string_agg('#'||o.order_number::text, ', ' ORDER BY v.review_at DESC)
 FROM private.pdv_pix_void v JOIN public.orders o ON o.id=v.order_id WHERE v.session_id=s.id AND v.review_at IS NOT NULL),'counted',s.counted,'notes',s.notes,
 'reconcile_note',s.reconcile_note,'reconciled_at',s.reconciled_at,
 'reconciler',CASE WHEN s.reconciled_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,s.reconciled_by) END,
 'events',coalesce((SELECT jsonb_agg(event ORDER BY moment DESC) FROM (
 SELECT min(m.created_at) moment,jsonb_build_object('kind','SALE','number',r.summary->>'order_number',
 'at_time',min(m.created_at),'amount',sum(m.amount),'methods',string_agg(DISTINCT m.method,',')) event
 FROM private.pdv_settled_movements m JOIN private.pdv_e6_receipts r USING(order_id)
 WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',kind,'at_time',created_at,'reason',reason,'amount',amount,
 'actor',public._pdv_operator_name(p_tenant,created_by),
 'approver',CASE WHEN approved_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,approved_by) END)
 FROM private.pdv_settled_movements WHERE session_id=s.id AND kind<>'SALE'
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',action,'result',result,'amount',amount,'at_time',created_at,
 'approver',CASE WHEN approver_id IS NOT NULL THEN public._pdv_operator_name(p_tenant,approver_id) END)
 FROM public.pdv_approvals WHERE session_id=s.id) timeline),'[]'));
END
$function$

;

-- pdv_close_cash_session(text,jsonb,text,text)
CREATE OR REPLACE FUNCTION public.pdv_close_cash_session(p_device_token text, p_counted jsonb, p_notes text DEFAULT NULL::text, p_approval_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_close_register');
 cfg jsonb:=public._pdv_cash_settings(s.tenant_id);
 totals jsonb:=public._pdv_cash_expected(s.id);
 diff jsonb;
 delta numeric;
 result jsonb;
BEGIN
 IF EXISTS(SELECT FROM public.orders WHERE cash_session_id=s.id AND origin='pos'
 AND payment_method='PIX' AND payment_status='PENDING' AND status<>'CANCELLED') THEN
  RAISE EXCEPTION 'PIX_PENDING: Há PIX aguardando pagamento neste caixa.';
 END IF;
 totals:=public._pdv_cash_expected(s.id);
 IF jsonb_typeof(p_counted) IS DISTINCT FROM 'object' OR NOT p_counted?'CASH' OR length(p_notes)>1000
 THEN RAISE EXCEPTION 'INVALID_COUNT: confira a contagem e a observação.'; END IF;
 IF EXISTS(SELECT FROM jsonb_each(p_counted) WHERE NOT totals?key OR CASE WHEN jsonb_typeof(value)='number'
 THEN value::numeric NOT BETWEEN 0 AND 9999999999.99 OR round(value::numeric,2)<>value::numeric ELSE true END)
 THEN RAISE EXCEPTION 'INVALID_COUNT: confira os valores.'; END IF;
 SELECT jsonb_object_agg(key,coalesce((p_counted->>key)::numeric,0)-value::numeric) INTO diff FROM jsonb_each(totals);
 delta:=abs((diff->>'CASH')::numeric);
 IF delta>(cfg->>'pdv_close_diff_limit')::numeric THEN
   PERFORM public._pdv_consume(s.id,'CLOSE_DIFFERENCE',delta,p_approval_token,s.id);
 END IF;
 UPDATE public.pdv_cash_sessions SET status='CLOSED',closed_at=clock_timestamp(),closed_by=s.operator_id,
 close_mode=CASE WHEN (cfg->>'pdv_blind_close')::boolean THEN 'BLIND' ELSE 'OPEN' END,
 counted=p_counted,expected=totals,difference=diff,notes=p_notes WHERE id=s.id RETURNING * INTO s;
 result:=jsonb_build_object('status',s.status,'closed_at',s.closed_at,'close_mode',s.close_mode);
 IF s.close_mode='OPEN' THEN RETURN result||jsonb_build_object('counted',p_counted,'expected',totals,'difference',diff); END IF;
 IF (cfg->>'pdv_show_difference')::boolean THEN
   result:=result||jsonb_build_object('difference_registered',EXISTS(SELECT FROM jsonb_each(diff) WHERE value::numeric<>0));
 END IF;
 RETURN result;
END $function$

;

-- pdv_grant_approval(text,text,numeric,text,text)
CREATE OR REPLACE FUNCTION public.pdv_grant_approval(p_device_token text, p_action text, p_amount numeric, p_approver_username text, p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,CASE WHEN p_action='RETURN' THEN 'pdv_sell' WHEN p_action='WITHDRAWAL' THEN 'pdv_cash_movement' ELSE 'pdv_close_register' END);
 verification jsonb;
 manager uuid;
 outcome text;
 secret text;
 expiry timestamptz;
 value_to_bind numeric:=p_amount;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('WITHDRAWAL','CLOSE_DIFFERENCE','RETURN') OR p_amount IS NULL
 OR p_amount NOT BETWEEN 0 AND 9999999999.99 OR round(p_amount,2)<>p_amount
 OR (p_action='WITHDRAWAL' AND p_amount NOT BETWEEN .01 AND 100000)
 THEN RAISE EXCEPTION 'INVALID_AMOUNT: confira a ação e o valor.'; END IF;
 -- Contagem entra pelo cliente. A diferença nunca faz a viagem de volta.
 IF p_action='CLOSE_DIFFERENCE' THEN
   value_to_bind:=abs(p_amount-(public._pdv_cash_expected(s.id)->>'CASH')::numeric);
 END IF;
 verification:=public.staff_verify_pin(s.tenant_id,p_approver_username,p_pin);
 manager:=(verification->>'user_id')::uuid;
 IF verification->>'ok'='true' THEN
   IF manager=s.operator_id OR NOT public._store_user_permission(manager,s.tenant_id,'pdv_approve') THEN outcome:='DENIED';
   ELSE
     outcome:='GRANTED';
     secret:=translate(encode(extensions.gen_random_bytes(32),'base64'),'+/=','-_');
     expiry:=clock_timestamp()+interval '60 seconds';
   END IF;
 ELSIF verification->>'reason' IN ('LOCKED','RATE_LIMITED') THEN outcome:=verification->>'reason';
 ELSE outcome:='BAD_CREDENTIALS'; END IF;
 INSERT INTO public.pdv_approvals(tenant_id,session_id,action,amount,requested_by,approver_id,approver_username,result,token_hash,expires_at,device_id)
 VALUES(s.tenant_id,s.id,p_action,value_to_bind,s.operator_id,manager,left(p_approver_username,60),outcome,
 CASE WHEN secret IS NOT NULL THEN public._sha256_hex(secret) END,expiry,(public._pdv_device_by_token(p_device_token)).id);
 IF outcome<>'GRANTED' THEN RETURN jsonb_build_object('ok',false,'reason',outcome); END IF;
 RETURN jsonb_build_object('ok',true,'approval_token',secret,'expires_at',expiry,'approver_name',verification->>'display_name');
END $function$

;

-- pdv_my_cash_summary(text)
CREATE OR REPLACE FUNCTION public.pdv_my_cash_summary(p_device_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,NULL);
 cfg jsonb:=public._pdv_cash_settings(s.tenant_id);
BEGIN
 RETURN cfg||jsonb_build_object('opening_float',s.opening_float,'opened_at',s.opened_at,
 'register',(SELECT name FROM public.pdv_registers WHERE id=s.register_id),
 'operator',public._pdv_operator_name(s.tenant_id,s.operator_id),
 'sale_count',(SELECT count(DISTINCT order_id) FROM private.pdv_settled_movements WHERE session_id=s.id AND kind='SALE'),
 'sales',coalesce((SELECT jsonb_agg(CASE WHEN (cfg->>'pdv_blind_close')::boolean THEN to_jsonb(v)-'amount' ELSE to_jsonb(v) END ORDER BY created_at DESC,number DESC)
 FROM (SELECT (r.summary->>'order_number')::integer number,min(created_at) created_at,sum(amount) amount
 FROM private.pdv_settled_movements JOIN private.pdv_e6_receipts r USING(order_id) WHERE session_id=s.id AND kind='SALE' GROUP BY order_id,r.summary ORDER BY min(created_at) DESC LIMIT 5) v),'[]'),
 'movements',coalesce((SELECT jsonb_agg(jsonb_build_object('kind',kind,'reason',reason,'amount',amount,'created_at',created_at) ORDER BY created_at DESC)
 FROM private.pdv_settled_movements WHERE session_id=s.id AND kind IN ('SUPPLY','WITHDRAWAL')),'[]'));
END $function$

;

-- pdv_pending_pix(text)
CREATE OR REPLACE FUNCTION public.pdv_pending_pix(p_device_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,NULL);
BEGIN
 RETURN jsonb_build_object('reviews',(SELECT string_agg('#'||o.order_number::text, ', ' ORDER BY v.review_at DESC)
 FROM private.pdv_pix_void v JOIN public.orders o ON o.id=v.order_id JOIN public.pdv_cash_sessions c ON c.id=v.session_id
 WHERE c.tenant_id=s.tenant_id AND c.register_id=s.register_id AND v.review_at IS NOT NULL),
 'sale',(SELECT r.summary FROM public.orders o JOIN private.pdv_e6_receipts r ON r.order_id=o.id
 WHERE o.cash_session_id=s.id AND o.operator_id=s.operator_id AND o.origin='pos' AND o.payment_method='PIX'
 AND o.payment_status='PENDING' AND o.status<>'CANCELLED' ORDER BY o.id LIMIT 1));
END $function$

;

-- pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)
CREATE OR REPLACE FUNCTION public.pos_sale_v3(p_device_token text, p_items jsonb, p_payments jsonb, p_idempotency_key uuid, p_customer_name text DEFAULT NULL::text, p_customer_phone text DEFAULT NULL::text, p_customer_id uuid DEFAULT NULL::uuid, p_coupon_code text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    d public.pdv_devices;
    v_session uuid;
    v_register uuid;
    v_tenant uuid;
    v_hash text;
    v_catalog jsonb := '[]';
    item jsonb;
    pay jsonb;
    v_amount numeric;
    v_received numeric;
    v_change numeric;
    v_paid numeric := 0;
    v_max numeric := 0;
    v_method text;
    v_payments jsonb := '[]';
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
    d := public._pdv_device_by_token(p_device_token);
    IF d.id IS NULL OR d.kind <> 'POS' THEN
        RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho inválido ou desconectado.';
    END IF;
    v_tenant := d.tenant_id;
    IF NOT public._pdv_v2_enabled(v_tenant) THEN
        RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.';
    END IF;
    IF NOT public._store_user_permission(v_user,v_tenant,'pdv_sell')
       OR EXISTS (SELECT FROM public.staff_profiles WHERE tenant_id=v_tenant AND user_id=v_user AND NOT active) THEN
        RAISE EXCEPTION 'POS_FORBIDDEN: seu usuário não pode vender nesta loja.';
    END IF;
    v_role := public._tenant_role_of_caller(v_tenant);
    IF p_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'INVALID_KEY: informe a chave da venda.';
    END IF;
    v_hash := public._sha256_hex(jsonb_build_array(d.id,v_user,p_items,p_payments,p_customer_name,
        p_customer_phone,p_customer_id,p_coupon_code,p_notes)::text);
    PERFORM pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':' || p_idempotency_key::text, 0));
    SELECT id INTO v_existing FROM public.orders WHERE tenant_id=v_tenant AND idempotency_key=p_idempotency_key;
    IF FOUND THEN
        SELECT summary INTO v_result FROM private.pdv_e6_receipts WHERE order_id=v_existing AND fingerprint=v_hash;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave já utilizada em outra venda.';
        END IF;
        -- Repeticao autorizada mesmo apos o fechamento do caixa.
        RETURN v_result || jsonb_build_object('replayed', true);
    END IF;
    -- Sem caixa fixo, vale somente o caixa escolhido na abertura neste aparelho.
    SELECT id,register_id INTO v_session,v_register FROM public.pdv_cash_sessions
     WHERE tenant_id=v_tenant AND operator_id=v_user AND status='OPEN'
       AND (register_id=d.register_id OR (d.register_id IS NULL AND device_id=d.id))
     FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'CASH_SESSION_REQUIRED: abra seu caixa neste aparelho antes de vender.';
    END IF;
    IF length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_NOTE: observação com mais de 500 caracteres.';
    END IF;
    IF NOT public._rate_limit_hit('pos_sale', public._sha256_hex(v_user::text), v_tenant, 60, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas vendas em sequência; aguarde.';
    END IF;

    IF p_customer_id IS NOT NULL THEN
        SELECT id, name, phone INTO v_cust_id, v_cust_name, v_cust_phone
        FROM public.customers WHERE id = p_customer_id AND tenant_id = v_tenant;
        IF v_cust_id IS NULL THEN
            RAISE EXCEPTION 'CUSTOMER_NOT_FOUND: cliente não encontrado nesta loja.';
        END IF;
    END IF;
    v_name := left(COALESCE(NULLIF(btrim(p_customer_name), ''), v_cust_name, 'Cliente Balcão'), 120);
    v_phone := left(COALESCE(NULLIF(regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g'), ''), v_cust_phone, ''), 32);


    IF (CASE WHEN jsonb_typeof(p_items)='array' THEN jsonb_array_length(p_items) ELSE 0 END) NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'INVALID_ITEMS: informe de 1 a 100 itens.';
    END IF;
    FOR item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
        IF item->>'kind' = 'CUSTOM' THEN
            IF NOT public._store_user_permission(v_user,v_tenant,'pdv_price_override') THEN
                RAISE EXCEPTION 'PRICE_OVERRIDE_REQUIRED: sem permissão para itens avulsos.';
            END IF;
            IF item - ARRAY['kind','name','unitPrice','quantity','notes'] <> '{}'
               OR jsonb_typeof(item->'name') IS DISTINCT FROM 'string'
               OR length(btrim(item->>'name')) NOT BETWEEN 1 AND 80
               OR jsonb_typeof(item->'quantity') IS DISTINCT FROM 'number'
               OR item->>'quantity' !~ '^[1-9][0-9]{0,2}$'
               OR jsonb_typeof(item->'unitPrice') IS DISTINCT FROM 'number'
               OR (item->>'unitPrice')::numeric NOT BETWEEN 0.01 AND 99999.99
               OR scale((item->>'unitPrice')::numeric)>2
               OR jsonb_typeof(item->'notes') <> 'string' OR length(item->>'notes')>500 THEN
                RAISE EXCEPTION 'INVALID_CUSTOM: confira nome, preço, quantidade e observação do item avulso.';
            END IF;
            v_subtotal := v_subtotal + (item->>'unitPrice')::numeric * (item->>'quantity')::int;
            -- O rateio de _carousel_insert_base exclui linhas marcadas como promocionais.
            v_lines := v_lines || jsonb_build_object('item_kind','CUSTOM','name',btrim(item->>'name'),
                'quantity',item->'quantity','unit_price',item->'unitPrice','notes',item->>'notes','is_promotional',true);
        ELSE
            v_catalog := v_catalog || jsonb_build_array(item);
        END IF;
    END LOOP;

    IF v_catalog <> '[]' THEN
        FOR v_line IN SELECT * FROM public._price_items(v_tenant, v_catalog, true) LOOP
            IF v_line.r_stock < v_line.r_quantity THEN
                RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
                    v_line.r_name, trim_scale(v_line.r_stock), trim_scale(v_line.r_quantity);
            END IF;
            v_subtotal := v_subtotal + round(v_line.r_unit_price * v_line.r_quantity, 2);
            IF NOT v_line.r_is_promotional THEN
                v_base := v_base + round(v_line.r_unit_price * v_line.r_quantity, 2);
            END IF;
            v_lines := v_lines || jsonb_build_object('product_id', v_line.r_product_id, 'quantity', trim_scale(v_line.r_quantity),
                'notes', v_line.r_notes, 'name', v_line.r_name, 'unit', v_line.r_unit, 'unit_price', v_line.r_unit_price,
                'original_price', v_line.r_original_price, 'is_promotional', v_line.r_is_promotional, 'item_kind', 'PRODUCT');
        END LOOP;
    ELSE
        PERFORM set_config('app.carousel_plan','[]',true);
        PERFORM set_config('app.product_option_items','[]',true);
    END IF;

    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        IF NOT public._store_user_permission(v_user,v_tenant,'pdv_discount') THEN
            RAISE EXCEPTION 'DISCOUNT_FORBIDDEN: sem permissão para aplicar cupom.';
        END IF;
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(v_tenant, p_coupon_code, p_customer_id, v_base, true);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;
    v_total := v_subtotal - v_discount;

    IF (CASE WHEN jsonb_typeof(p_payments)='array' THEN jsonb_array_length(p_payments) ELSE 0 END) NOT BETWEEN 1 AND 4 THEN
        RAISE EXCEPTION 'INVALID_PAYMENTS: informe de um a quatro pagamentos.';
    END IF;
    FOR pay IN SELECT value FROM jsonb_array_elements(p_payments) LOOP
        IF jsonb_typeof(pay) <> 'object' OR COALESCE(pay->>'method','') NOT IN ('CASH','PIX','CREDIT_CARD','DEBIT_CARD','OTHER')
           OR jsonb_typeof(pay->'amount') IS DISTINCT FROM 'number'
           OR jsonb_typeof(pay->'reference') <> 'string' OR length(pay->>'reference')>120
           OR pay - ARRAY['method','amount','received','reference'] <> '{}' THEN
            RAISE EXCEPTION 'INVALID_PAYMENT: confira forma, valor e referência do pagamento.';
        END IF;
        v_amount := (pay->>'amount')::numeric;
        IF v_amount <= 0 OR v_amount > 1000000 OR scale(v_amount)>2 THEN
            RAISE EXCEPTION 'INVALID_PAYMENT: valor fora do limite do caixa ou com mais de duas casas.';
        END IF;
        IF pay ? 'received' AND (pay->>'method'<>'CASH' OR jsonb_typeof(pay->'received') <> 'number') THEN
            RAISE EXCEPTION 'INVALID_RECEIVED: informe o valor recebido apenas em dinheiro.';
        END IF;
        v_received := (pay->>'received')::numeric;
        IF v_received < v_amount OR scale(v_received)>2 OR v_received>9999999999.99 THEN
            RAISE EXCEPTION 'INVALID_RECEIVED: valor recebido insuficiente ou inválido.';
        END IF;
        v_change := coalesce(v_received-v_amount,0);
        v_paid := v_paid + v_amount;
        IF v_amount > v_max THEN
            v_max := v_amount;
            v_method := CASE WHEN pay->>'method'='OTHER' THEN 'CASH' ELSE pay->>'method' END;
        END IF;
        v_payments := v_payments || jsonb_build_object('method',pay->>'method','amount',v_amount,
            'received',v_received,'change',v_change);
    END LOOP;
    IF jsonb_array_length(v_payments)>1 AND v_payments @> '[{"method":"PIX"}]' THEN
        RAISE EXCEPTION 'PIX_SPLIT_UNSUPPORTED: PIX exige pagamento integral.';
    END IF;
    IF v_paid <> v_total THEN
        RAISE EXCEPTION 'PAYMENT_TOTAL_MISMATCH: soma dos pagamentos diferente do total da venda.';
    END IF;

    SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') INTO v_actor FROM public.users u WHERE u.id = v_user;
    v_actor := COALESCE(v_actor, 'Equipe') || ' (' || v_role || ')';

    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code,
                               operator_id, register_id, cash_session_id, pdv_device_id)
    VALUES (v_tenant, p_customer_id, v_name, v_phone, NULL, 'Venda no Balcão (PDV)', NULL,
            v_subtotal, 0, v_discount, v_total, v_method,
            CASE WHEN v_method = 'PIX' THEN 'PENDING' ELSE 'PAID' END,
            'PICKUP', 'DELIVERED', NULLIF(btrim(COALESCE(p_notes, '')), ''), 'pos', NULL, p_idempotency_key, v_coupon_id, v_coupon_code,
            v_user, v_register, v_session, d.id)
    RETURNING id INTO v_order_id;

    PERFORM public._insert_order_lines(v_order_id, v_tenant, v_lines, v_discount, v_base, v_actor);

    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(v_tenant, v_coupon_id, v_order_id, p_customer_id, v_discount, 'POS', v_user);
    END IF;

    IF p_customer_id IS NOT NULL THEN
        PERFORM set_config('app.internal_customer_update', 'true', true);
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total,
            first_order_date = COALESCE(first_order_date, CURRENT_DATE), last_order_date = CURRENT_DATE, updated_at = now()
        WHERE id = p_customer_id AND tenant_id = v_tenant;
        PERFORM set_config('app.internal_customer_update', 'false', true);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'DELIVERED', 'Venda registrada no PDV', v_actor);

    INSERT INTO public.pdv_sale_payments(tenant_id,order_id,cash_session_id,method,amount,
                                         received_amount,change_amount,reference,created_by)
    SELECT v_tenant,v_order_id,v_session,x->>'method',(x->>'amount')::numeric,
           (x->>'received')::numeric,(x->>'change')::numeric,p_payments->(n::int-1)->>'reference',v_user
      FROM jsonb_array_elements(v_payments) WITH ORDINALITY AS parts(x,n);

    INSERT INTO public.pdv_cash_movements(tenant_id,session_id,kind,method,amount,order_id,created_by)
    SELECT v_tenant,v_session,'SALE',
           CASE x->>'method' WHEN 'CREDIT_CARD' THEN 'CREDIT' WHEN 'DEBIT_CARD' THEN 'DEBIT' ELSE x->>'method' END,
           (x->>'amount')::numeric,v_order_id,v_user
      FROM jsonb_array_elements(v_payments) AS parts(x);

    v_result := public._checkout_order_summary(v_order_id,false)
        || jsonb_build_object('payments',v_payments,'cashSessionId',v_session);
    INSERT INTO private.pdv_e6_receipts VALUES (v_order_id,v_hash,v_result);
    RETURN v_result;
END;
$function$

;

-- report_cash(uuid,timestamp with time zone,timestamp with time zone,jsonb)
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

-- report_sales(uuid,timestamp with time zone,timestamp with time zone,jsonb)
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

-- reserve_tab_pix(uuid,uuid)
CREATE OR REPLACE FUNCTION public.reserve_tab_pix(p_tab uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tab public.dining_tabs; v_total integer; v_charge public.tab_pix_charges; v_claimed boolean:=false; v_slug text; v_label text;
BEGIN
 PERFORM public._salon_lock_tenant((SELECT tenant_id FROM public.dining_tabs WHERE id=p_tab));

 SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id=p_tab FOR UPDATE;
 IF NOT FOUND OR NOT public._tab_can_collect(p_tab,p_user) THEN RAISE EXCEPTION 'Acesso negado: garçom precisa de autorização para esta conta.' USING ERRCODE='42501'; END IF;
 IF v_tab.status NOT IN ('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT') THEN RAISE EXCEPTION 'Comanda encerrada.'; END IF;
 IF NOT public._rate_limit_hit('tab_pix_create',public._sha256_hex(p_tab::text),v_tab.tenant_id,10,600) THEN RAISE EXCEPTION 'Muitas tentativas de gerar o PIX. Aguarde.'; END IF;
 IF EXISTS (SELECT 1 FROM public.tab_payments tp WHERE tp.tenant_id=v_tab.tenant_id AND tp.tab_id=p_tab) THEN RAISE EXCEPTION 'Comanda com pagamento registrado.'; END IF;
 v_total:=public._tab_total_cents(v_tab.tenant_id,p_tab);
 IF v_total<=0 THEN RAISE EXCEPTION 'Comanda sem itens para cobrar.'; END IF;
 SELECT * INTO v_charge FROM public.tab_pix_charges c WHERE c.tenant_id=v_tab.tenant_id AND c.tab_id=p_tab AND c.status IN ('creating','pending') FOR UPDATE;
 IF FOUND THEN
  IF v_charge.status='pending' AND v_charge.expires_at IS NOT NULL AND v_charge.expires_at<=now() THEN
   UPDATE public.tab_pix_charges SET status='expired',brcode=NULL WHERE id=v_charge.id AND tenant_id=v_tab.tenant_id; v_charge:=NULL;
  ELSIF v_charge.amount_cents<>v_total THEN
   UPDATE public.tab_pix_charges SET status='cancelled',raw_status='total_changed',brcode=NULL WHERE id=v_charge.id AND tenant_id=v_tab.tenant_id; v_charge:=NULL;
  ELSIF v_charge.status='creating' AND (v_charge.lease_until IS NULL OR v_charge.lease_until<=now()) THEN
   UPDATE public.tab_pix_charges SET lease_until=now()+interval '45 seconds' WHERE id=v_charge.id AND tenant_id=v_tab.tenant_id RETURNING * INTO v_charge; v_claimed:=true;
  END IF;
 END IF;
 IF v_charge.id IS NULL THEN
  INSERT INTO public.tab_pix_charges(tenant_id,tab_id,amount_cents,lease_until,created_by)
  VALUES(v_tab.tenant_id,p_tab,v_total,now()+interval '45 seconds',p_user) RETURNING * INTO v_charge; v_claimed:=true;
 END IF;
 UPDATE public.dining_tabs SET status='AWAITING_PAYMENT' WHERE id=p_tab AND tenant_id=v_tab.tenant_id;
 SELECT t.slug INTO v_slug FROM public.tenants t WHERE t.id=v_tab.tenant_id;
 SELECT dt.label INTO v_label FROM public.dining_tables dt WHERE dt.id=v_tab.table_id AND dt.tenant_id=v_tab.tenant_id;
 RETURN jsonb_build_object('charge',to_jsonb(v_charge)-'lease_until'-'created_by','claimed',v_claimed,'slug',v_slug,'table_label',v_label);
END;
$function$

;

-- reserve_tab_receipt(uuid,uuid,text)
CREATE OR REPLACE FUNCTION public.reserve_tab_receipt(p_tab uuid, p_user uuid, p_override_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_tab public.dining_tabs;
 v_charge public.tab_pix_charges;
 v_total integer;
 v_paid_sum integer;
 v_payment_id uuid;
 v_method text;
 v_paid_at timestamptz;
 v_amount_cents integer;
 v_email text;
 v_attempt uuid;
 v_subtotal integer;
 v_payload jsonb;
BEGIN
 SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id=p_tab FOR UPDATE;
 IF NOT FOUND OR NOT public._receipt_staff_account_access(v_tab.id,p_user) THEN
  RAISE EXCEPTION 'FORBIDDEN: comprovante indisponível.' USING ERRCODE='42501';
 END IF;
 v_total:=public._tab_total_cents(v_tab.tenant_id,v_tab.id);
 SELECT * INTO v_charge FROM public.tab_pix_charges c WHERE c.tab_id=v_tab.id AND c.tenant_id=v_tab.tenant_id
  AND c.status='paid' AND c.paid_at IS NOT NULL AND NOT c.needs_review
  AND c.amount_cents=v_total
 ORDER BY c.paid_at DESC,c.id DESC LIMIT 1;
 IF v_charge.id IS NOT NULL THEN
  v_amount_cents:=v_charge.amount_cents;
  v_method:='PIX';
  v_paid_at:=v_charge.paid_at;
  v_payment_id:=v_charge.id;
 ELSE
  SELECT COALESCE(sum(p.amount_cents),0)::integer,
   string_agg(DISTINCT p.method::text,' + ' ORDER BY p.method::text),
   max(p.created_at),
   (array_agg(p.id ORDER BY p.created_at DESC,p.id DESC))[1]
  INTO v_paid_sum,v_method,v_paid_at,v_payment_id
  FROM public.tab_payments p
  WHERE p.tab_id=v_tab.id AND p.tenant_id=v_tab.tenant_id AND p.method<>'PIX';
  v_amount_cents:=v_paid_sum;
 END IF;
 IF v_tab.status<>'CLOSED' OR v_payment_id IS NULL OR v_amount_cents IS DISTINCT FROM v_total OR v_total<=0 THEN
  RAISE EXCEPTION 'Comprovante indisponível.';
 END IF;
 IF p_override_email IS NOT NULL THEN
  v_email:=lower(btrim(p_override_email));
  IF NOT public._receipt_is_valid_email(p_override_email) THEN
   RAISE EXCEPTION 'INVALID_EMAIL: informe um e-mail válido.' USING ERRCODE='22023';
  END IF;
 ELSE
  v_email:=public._tab_receipt_email(v_tab.id);
  IF v_email IS NULL OR NOT public._receipt_is_valid_email(v_email) THEN RAISE EXCEPTION 'Cliente sem e-mail para comprovante.'; END IF;
 END IF;
 IF (SELECT count(*) FROM public.tab_receipt_sends s WHERE s.tenant_id=v_tab.tenant_id AND s.tab_id=v_tab.id AND s.created_at>now()-interval '10 minutes')>=3 THEN
  RAISE EXCEPTION 'Muitos envios de comprovante. Aguarde.' USING ERRCODE='P0429';
 END IF;
 INSERT INTO public.tab_receipt_sends(tenant_id,tab_id,actor_id,charge_id)
 VALUES(v_tab.tenant_id,v_tab.id,p_user,v_charge.id) RETURNING id INTO v_attempt;
 SELECT round(COALESCE(sum(o.subtotal),0)*100)::integer INTO v_subtotal FROM public.orders o
 WHERE o.tab_id=v_tab.id AND o.tenant_id=v_tab.tenant_id AND o.fulfillment_type='DINE_IN' AND o.status<>'CANCELLED';
 SELECT jsonb_build_object('attempt_id',v_attempt,'recipient_email',v_email,'store_name',t.name,'table_label',dt.label,
  'items',COALESCE((SELECT jsonb_agg(jsonb_build_object('name',i.product_name,'quantity',trim_scale(i.quantity),'unit_price',i.unit_price,'total_price',i.total_price) ORDER BY o.round_no,i.id)
   FROM public.orders o JOIN public.order_items i ON i.order_id=o.id
   WHERE o.tab_id=v_tab.id AND o.tenant_id=v_tab.tenant_id AND o.fulfillment_type='DINE_IN' AND o.status<>'CANCELLED'),'[]'::jsonb),
  'service_fee_cents',v_amount_cents-v_subtotal,'total_cents',v_amount_cents,
  'method',v_method,'paid_at',COALESCE(v_paid_at,v_tab.closed_at,now()),'charge_id',v_payment_id)
 INTO v_payload FROM public.tenants t JOIN public.dining_tables dt ON dt.tenant_id=t.id AND dt.id=v_tab.table_id WHERE t.id=v_tab.tenant_id;
 RETURN v_payload;
END $function$

;

-- reserve_tab_receipt(uuid,uuid)
CREATE OR REPLACE FUNCTION public.reserve_tab_receipt(p_tab uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT public.reserve_tab_receipt(p_tab,p_user,NULL);
$function$

;

-- staff_open_tab(uuid)
CREATE OR REPLACE FUNCTION public.staff_open_tab(p_table_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_table public.dining_tables; v_tab public.dining_tabs; v_config jsonb; v_fee numeric := 0;
BEGIN
  PERFORM public._salon_lock_tenant((SELECT tenant_id FROM public.dining_tables WHERE id=p_table_id));
 IF NOT public.has_store_permission((SELECT tenant_id FROM public.dining_tables WHERE id=p_table_id),'manage_tables') THEN RAISE EXCEPTION 'FORBIDDEN: sem acesso às mesas.' USING ERRCODE='42501'; END IF;
  SELECT dt.* INTO v_table FROM public.dining_tables dt WHERE dt.id = p_table_id AND dt.active FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL
     OR NOT public.has_tenant_scoped_role(v_table.tenant_id, ARRAY['OWNER', 'MANAGER', 'WAITER', 'CASHIER']) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para abrir esta mesa.' USING ERRCODE = '42501';
  END IF;
  v_config := public._dine_in_config(v_table.tenant_id);
  IF v_config IS NULL THEN RAISE EXCEPTION 'MODULE_DISABLED: salão indisponível.'; END IF;
  SELECT tb.* INTO v_tab FROM public.dining_tabs tb
  WHERE tb.tenant_id = v_table.tenant_id AND (tb.table_id = v_table.id OR tb.id = public._salon_tab_for_table(v_table.id)) AND tb.status IN ('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT')
  ORDER BY tb.opened_at DESC LIMIT 1;
  IF FOUND THEN RETURN jsonb_build_object('tabId', v_tab.id, 'existing', true); END IF;
  IF EXISTS (SELECT 1 FROM public.tenant_modules tm WHERE tm.tenant_id = v_table.tenant_id AND tm.module_key = 'service_fee' AND tm.enabled) THEN
    v_fee := COALESCE((SELECT NULLIF(tm.config ->> 'percent', '')::numeric
      FROM public.tenant_modules tm WHERE tm.tenant_id = v_table.tenant_id AND tm.module_key = 'service_fee'), 10);
  END IF;
  INSERT INTO public.dining_tabs (tenant_id, mode, table_id, service_fee_percent, waiter_id)
  VALUES (v_table.tenant_id, CASE WHEN v_config ->> 'mode' = 'INDIVIDUAL' THEN 'INDIVIDUAL' ELSE 'TABLE' END, v_table.id, v_fee,
          (SELECT u.id FROM public.users u WHERE u.id = auth.uid()))
  RETURNING * INTO v_tab;
  PERFORM public._tab_access_log(v_tab.tenant_id, v_tab.id, 'TAB_OPENED_BY_STAFF', 'STAFF', auth.uid(), NULL);
  RETURN jsonb_build_object('tabId', v_tab.id, 'existing', false);
END;
$function$

;

-- staff_submit_table_round(uuid,jsonb,uuid)
CREATE OR REPLACE FUNCTION public.staff_submit_table_round(p_table_id uuid, p_items jsonb, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE tenant uuid; tab uuid; result jsonb; BEGIN
 SELECT tenant_id INTO tenant FROM public.dining_tables WHERE id=p_table_id AND active;
 PERFORM public._salon_assert_staff(tenant);
 PERFORM public._salon_lock_tenant(tenant);
 PERFORM 1 FROM public.dining_tables WHERE tenant_id=tenant ORDER BY id FOR UPDATE;
 tab:=public._salon_tab_for_table(p_table_id);
 PERFORM public._salon_assert_staff(tenant,tab); PERFORM public._salon_assert_changeable(tab);
 result:=public.submit_round(p_items,p_idempotency_key,NULL,tab);
 IF COALESCE((result->>'replayed')::boolean,false)=false THEN UPDATE public._salon_order_seats SET table_id=p_table_id WHERE order_id=(result->>'orderId')::uuid AND tenant_id=tenant; END IF;
 RETURN result;
END $function$

;

-- update_order_payment_status(uuid,text,text)
CREATE OR REPLACE FUNCTION public.update_order_payment_status(p_order_id uuid, p_new_payment_status text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_order RECORD;
    v_role TEXT;
    v_new TEXT := upper(btrim(COALESCE(p_new_payment_status, '')));
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: autenticação necessária.' USING ERRCODE = '42501';
    END IF;
    IF v_new NOT IN ('PAID','REFUNDED') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_STATUS: só é possível marcar PAID ou REFUNDED.';
    END IF;
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;
    v_role := public._tenant_role_of_caller(v_order.tenant_id);
    IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','CASHIER') THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;
    IF v_new = 'PAID' THEN
        IF v_order.payment_status NOT IN ('PENDING','PAYMENT_ON_DELIVERY') THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: pagamento em % não pode ir para PAID.', v_order.payment_status;
        END IF;
        IF v_order.status = 'CANCELLED' THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: pedido cancelado não pode ser marcado como pago.';
        END IF;
    ELSE -- REFUNDED
        IF v_role NOT IN ('OWNER','MANAGER') THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: somente OWNER/MANAGER registram estorno.' USING ERRCODE = '42501';
        END IF;
        IF v_order.payment_status <> 'PAID' THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: só pagamento PAID pode ser estornado.';
        END IF;
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'NOTE_REQUIRED: informe o motivo do estorno.';
        END IF;
    END IF;
    UPDATE public.orders SET payment_status = v_new, updated_at = now() WHERE id = p_order_id;
    IF v_note IS NOT NULL THEN
        PERFORM public.log_audit_event('ORDER_PAYMENT_NOTE', 'orders', left(v_note, 500), p_order_id::text,
                                       v_order.payment_status, v_new, v_order.tenant_id);
    END IF;
    RETURN jsonb_build_object('order_id', p_order_id, 'previous_payment_status', v_order.payment_status,
                              'payment_status', v_new);
END;
$function$

;

-- update_order_status(uuid,text,text)
CREATE OR REPLACE FUNCTION public.update_order_status(p_order_id uuid, p_new_status text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_order RECORD;
    v_role TEXT;
    v_new TEXT := upper(btrim(COALESCE(p_new_status, '')));
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
    v_actor TEXT;
    v_ok BOOLEAN := false;
    v_restocked INT := 0;
BEGIN
  PERFORM public._salon_lock_tenant((SELECT o.tenant_id FROM public.orders o WHERE o.id=p_order_id AND o.fulfillment_type='DINE_IN'));
    PERFORM public._assert_online_payment_ready(p_order_id);
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: autenticação necessária.' USING ERRCODE = '42501';
    END IF;
    IF v_new NOT IN ('PENDING','CONFIRMED','PREPARING','READY','WAITING_FOR_DRIVER','OUT_FOR_DELIVERY','DELIVERED','CANCELLED') THEN
        RAISE EXCEPTION 'INVALID_STATUS: status "%" inválido.', p_new_status;
    END IF;
    IF v_note IS NOT NULL AND length(v_note) > 500 THEN
        RAISE EXCEPTION 'INVALID_NOTE: nota com mais de 500 caracteres.';
    END IF;

    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;

    IF v_new='OUT_FOR_DELIVERY' AND v_order.fulfillment_type='DELIVERY' THEN
        RAISE EXCEPTION 'PICKUP_CODE_REQUIRED: peça o código ao entregador e confirme a retirada.';
    END IF;
    v_role := public._tenant_role_of_caller(v_order.tenant_id);
    IF v_role='KITCHEN' THEN RETURN public.kitchen_set_order_status(p_order_id,v_new); END IF;
    IF NOT public.has_store_permission(v_order.tenant_id,CASE WHEN v_role='WAITER' THEN 'waiter' WHEN v_role='DELIVERY_MANAGER' THEN 'dispatch_orders' ELSE 'manage_orders' END) THEN
      RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE='42501';
    END IF;

    IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','OPERATOR','CASHIER','DELIVERY_MANAGER','WAITER') THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;

    IF v_role='WAITER' AND (v_order.fulfillment_type<>'DINE_IN' OR NOT public._waiter_serves_tab(v_order.tab_id,auth.uid())) THEN
      RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE='42501';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='DELIVERED' AND v_order.status<>'OUT_FOR_DELIVERY' THEN
        RAISE EXCEPTION 'INVALID_STATE: Aguardando balcão. O pedido precisa ser servido antes da entrega.';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='DELIVERED' AND EXISTS(SELECT 1 FROM public.salon_order_delivery_codes c WHERE c.order_id=v_order.id AND c.confirmed_at IS NULL) THEN
        RAISE EXCEPTION 'DELIVERY_CODE_REQUIRED: informe o código de 4 dígitos do cliente para confirmar a entrega.';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='OUT_FOR_DELIVERY' AND v_role='WAITER' THEN
        RAISE EXCEPTION 'TRANSITION_FORBIDDEN: somente o balcão pode servir o pedido.' USING ERRCODE='42501';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='OUT_FOR_DELIVERY' AND v_order.status<>'READY' THEN
        RAISE EXCEPTION 'INVALID_STATE: somente um pedido pronto pode ser servido pelo balcão.';
    END IF;
    IF v_order.status = 'CANCELLED' THEN
        RAISE EXCEPTION 'ORDER_CANCELLED_IS_FINAL: pedido cancelado não pode ser reaberto.' USING ERRCODE = '42501';
    END IF;
    IF v_order.status = v_new THEN
        RAISE EXCEPTION 'STATUS_UNCHANGED: o pedido já está em %.', v_new;
    END IF;

    IF v_new = 'CANCELLED' THEN
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'NOTE_REQUIRED: informe o motivo do cancelamento.';
        END IF;
        IF v_role IN ('OWNER','MANAGER') THEN
            v_ok := true;
        ELSIF v_role IN ('OPERATOR','CASHIER') AND v_order.status IN ('PENDING','CONFIRMED') THEN
            v_ok := true;
        END IF;
    ELSIF public._status_rank(v_new) > public._status_rank(v_order.status) THEN
        IF v_role IN ('OWNER','MANAGER') THEN
            v_ok := true;
        ELSIF v_role IN ('OPERATOR','CASHIER') THEN
            v_ok := (v_order.status, v_new) IN (('PENDING','CONFIRMED'), ('CONFIRMED','PREPARING'), ('PREPARING','READY'))
                 OR (v_order.status = 'READY' AND v_new = 'WAITING_FOR_DRIVER' AND v_order.fulfillment_type = 'DELIVERY')
                 OR (v_order.status = 'READY' AND v_new = 'DELIVERED' AND v_order.fulfillment_type = 'PICKUP')
                 OR (v_order.fulfillment_type='DINE_IN' AND (v_order.status,v_new) IN (('READY','OUT_FOR_DELIVERY'),('OUT_FOR_DELIVERY','DELIVERED')));
        ELSIF v_role='WAITER' THEN
            v_ok := v_order.fulfillment_type='DINE_IN' AND (v_order.status,v_new) IN (('READY','OUT_FOR_DELIVERY'),('OUT_FOR_DELIVERY','DELIVERED'));
        ELSIF v_role = 'DELIVERY_MANAGER' THEN
            v_ok := (v_order.status, v_new) IN (('WAITING_FOR_DRIVER','OUT_FOR_DELIVERY'), ('OUT_FOR_DELIVERY','DELIVERED'));
        END IF;
    END IF;
    -- retrocesso de status nunca é permitido

    IF NOT v_ok THEN
        RAISE EXCEPTION 'TRANSITION_FORBIDDEN: papel % não pode mudar o pedido de % para %.', v_role, v_order.status, v_new
            USING ERRCODE = '42501';
    END IF;

    -- 1600: entrega marcada pela loja sem código do cliente = override manual com motivo e auditoria.
    IF v_new = 'DELIVERED' AND v_order.fulfillment_type = 'DELIVERY' THEN
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'NOTE_REQUIRED: informe o motivo para concluir a entrega sem o código do cliente.';
        END IF;
        PERFORM public.log_audit_event('DELIVERY_OVERRIDE_NO_CODE', 'orders', 'Entrega concluída pela loja sem código: ' || v_note,
            p_order_id::text, v_order.status::text, 'DELIVERED', v_order.tenant_id);
    END IF;
    -- 2100: retirada com fila de chegada ativa: concluir sem o código do cliente = override com motivo e auditoria.
    IF v_new = 'DELIVERED' AND v_order.fulfillment_type = 'PICKUP'
       AND EXISTS (SELECT 1 FROM public.pickup_arrivals a WHERE a.order_id = p_order_id AND a.handed_over_at IS NULL) THEN
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'PICKUP_CODE_REQUIRED: confirme a retirada com o código do cliente (ou informe o motivo).';
        END IF;
        PERFORM public.log_audit_event('PICKUP_OVERRIDE_NO_CODE', 'orders', 'Retirada concluída sem código: ' || v_note,
            p_order_id::text, v_order.status::text, 'DELIVERED', v_order.tenant_id);
    END IF;
    SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') INTO v_actor FROM public.users u WHERE u.id = auth.uid();
    v_actor := COALESCE(v_actor, 'Equipe') || ' (' || v_role || ')';

    UPDATE public.orders SET status = v_new, updated_at = now(),
        delivered_at = CASE WHEN v_new = 'DELIVERED' THEN now() ELSE delivered_at END,
        picked_up_at = CASE WHEN v_new = 'OUT_FOR_DELIVERY' THEN COALESCE(picked_up_at, now()) ELSE picked_up_at END
    WHERE id = p_order_id;
    -- 1600: saída marcada pela loja também gera o código de entrega do cliente.
    IF v_new = 'OUT_FOR_DELIVERY' AND v_order.fulfillment_type='DELIVERY' THEN
        UPDATE public.order_handoff_codes SET pickup_confirmed_at = COALESCE(pickup_confirmed_at, now()),
               delivery_code = COALESCE(delivery_code, public._handoff_code()) WHERE order_id = p_order_id;
    END IF;

    IF v_new = 'CANCELLED' THEN
        v_restocked := public._restock_order_items(p_order_id, v_actor);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (p_order_id, v_new, COALESCE(v_note, 'Status alterado para ' || v_new), v_actor);

    RETURN jsonb_build_object('order_id', p_order_id, 'previous_status', v_order.status, 'status', v_new,
                              'restocked_products', v_restocked);
END;
$function$

;
