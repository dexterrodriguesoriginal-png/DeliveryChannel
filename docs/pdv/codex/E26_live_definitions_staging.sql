-- E26: definições vivas lidas do STAGING (xpplivujnumamospioto) e PRODUÇÃO (qjmhlbipmwobnuctzpft) em 13/12/2026, após E6..E23 no staging.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=AUSENTE = chega com o pacote E6..E23.
-- A E26 NÃO deve alterar nenhuma função existente (só CRIAR report_cash e objetos novos). Se achar que precisa alterar, PARE e explique no PR.
-- Se mesmo assim houver patch: guarda por md5 normalizado + texto original exato (com \r) em private.pdv_e26_restore + rollback byte-idêntico + PGlite LF e CRLF.
-- NUNCA usar _store_tool_enabled(t,'pos'). Permissão do relatório: public.has_store_permission(tenant,'view_reports') (OWNER e MANAGER; CASHIER não).
-- PRODUÇÃO ainda não tem E6..E23 (ordem do pacote: E6 -> E9 -> E10 -> E16 -> E17 -> E15 -> E18 -> E21 -> E22 -> E23 -> E26). Produção: última migração 20261208000900.
-- Fuso do banco: UTC nos dois ambientes; agrupar por dia/hora com AT TIME ZONE 'America/Sao_Paulo' explicitamente.
--
-- ATENÇÃO — códigos de forma de pagamento DIFERENTES entre tabelas:
--   pdv_cash_movements.method / private.pdv_settled_movements.method / _pdv_cash_expected: 'CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER'
--   pdv_sale_payments.method: 'CASH','PIX','CREDIT_CARD','DEBIT_CARD','OTHER'; orders.payment_method: 'PIX','CREDIT_CARD','DEBIT_CARD','CASH'
--   Rótulos pt-BR comuns: Dinheiro, PIX, Crédito, Débito, Vale-refeição, Outros (mapear os dois conjuntos para os mesmos rótulos).
-- ATENÇÃO — use private.pdv_settled_movements (e não pdv_cash_movements cru) para somar: ela exclui a venda PIX do PDV cancelada/pendente,
--   igual ao fechamento (_pdv_cash_expected) e ao cartão do caixa (_pdv_e17_card). Assim o relatório bate com o fechamento.
-- ATENÇÃO — sinais: WITHDRAWAL e REFUND são gravados POSITIVOS e subtraídos no cálculo (ver _pdv_cash_expected). ADJUSTMENT/OPENING/SUPPLY/SALE somam.
-- Sessão fechada guarda expected/counted/difference (jsonb por forma); sessão aberta: esperado = _pdv_cash_expected(id) ao vivo (como _pdv_e17_card faz).
--
-- === DADOS REAIS (staging) ===
-- movimentos: [{"kind":"OPENING","method":"CASH","count":2}]; sessões: [{"status":"OPEN","close_mode":null,"count":2}]; caixas: 2
-- Ou seja: quase sem dados de caixa no staging; o frontend precisa de estado vazio amigável e os testes devem criar dados próprios.
-- Produção hoje: pdv_registers e staff_profiles com 0 linhas; pdv_cash_sessions/pdv_cash_movements existem (E5) mas sem dados do PDV v2.
--
-- === FUNÇÕES (só leitura/reuso; NÃO alterar) ===
-- public._pdv_approval_guard()  md5=44f9757108594e0c3e64b494e38fc168  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_can_view_cash(uuid,uuid)  md5=6146a7ac5868c9a771cb52d461105434  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public._pdv_cash_expected(uuid)  md5=8bca4f9b670b7ad5125e6baa6ce0acb0  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_cash_lock(text,text)  md5=b43842ce18792bfbfe3a5c78bb8b3eee  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_cash_movements_immutable()  md5=0d1e5aedcbf64c65121ec13d1befea70  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres}
-- public._pdv_cash_session_json(uuid)  md5=82be9ee5452f24994db6a280e7345201  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres}
-- public._pdv_cash_settings(uuid)  md5=0251910cbc857ac2d732a19f23638bf5  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_e17_card(pdv_cash_sessions)  md5=55e3afa9e6911bee964a0cb70a88530d  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_e17_lock()  md5=fa24fcc789ed8271f8f5a3e4859ab83e  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_e17_require(uuid,text)  md5=d31a91384a5faa578016fe45bc3f5059  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public._pdv_is_manager(uuid)  md5=548b2df832b12baa339b2061b775ca1a  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres}
-- public._pdv_operator_name(uuid,uuid)  md5=e003aac862fa1da5c876d2d517e1886b  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres}
-- public._pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres}
-- public._store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=DIFERENTE md5=a86ebfbcb10dad04fa2f8994fe8c058d  crlf_prod=false  acl={postgres=X/postgres}
-- public._store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,service_role=X/postgres}
-- public.e23_channel(uuid,uuid,uuid,text,text)  md5=e7f83b25d08f4e4c0e7339a2d84c0652  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
-- public.get_tenant_financial_summary(uuid,timestamp with time zone,timestamp with time zone)  md5=d3803663c1267ccbfdd8f702bd4f3e72  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.get_tenant_reports_summary(uuid,timestamp with time zone,timestamp with time zone)  md5=cbd792c0319be7b26d5e717d751bc752  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_cash_access(uuid)  md5=fb1931bb2cebc57978d5f2d7913856ec  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_cash_history(uuid,date,date,text,uuid,uuid,integer,timestamp with time zone)  md5=cca6f08b053f1907a680b3cb021c17a1  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_cash_movement(text,text,numeric,text,text,uuid,text)  md5=ad15e3bdbd9242e8bdd86090fdb96dc2  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_cash_session_detail(uuid,uuid)  md5=b4f7e383fb5c218afb44e30e39b9299c  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_close_cash_session(text,jsonb,text,text)  md5=d6d21f1a533c5330fafe5b589de9d374  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_get_cash_settings(uuid)  md5=27682e976557412281abfdb8b2a3026a  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_list_cash_sessions(uuid,text,integer)  md5=80287925863ec5ff3cb2fdc37f89aea0  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_my_cash_session(text)  md5=62ef9d2ee6e0738c6f1c47cc98a85b71  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_my_cash_summary(text)  md5=f5c63c8256e8a53b6665e915af0379f2  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_open_cash_session(text,numeric,uuid)  md5=fa1449b335821357bca66245100439a5  crlf=false  prod=MESMO  crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.pdv_save_cash_settings(uuid,jsonb)  md5=40dcfc89feab6f4b051714f0736d9e8a  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.reconcile_cash_session(uuid,uuid,text,text)  md5=9a5737f553210dc3626c3469fac1fa46  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.report_sales(uuid,timestamp with time zone,timestamp with time zone,jsonb)  md5=74d6cf019b9b9267f227128503757683  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
--
-- === TABELAS public ===
-- pdv_approvals (staging; RLS=true; acl={postgres=arwdDxtm/postgres})
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; session_id uuid; action text NOT NULL; amount numeric(12,2); requested_by uuid NOT NULL; approver_id uuid; approver_username text; result text NOT NULL; token_hash text; expires_at timestamp with time zone; consumed_at timestamp with time zone; consumed_ref uuid; device_id uuid; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_approvals_action_check: CHECK ((action = ANY (ARRAY['WITHDRAWAL'::text, 'CLOSE_DIFFERENCE'::text, 'RETURN'::text]))) | pdv_approvals_approver_username_check: CHECK ((length(approver_username) <= 60)) | pdv_approvals_check: CHECK ((((result = 'GRANTED'::text) = (token_hash IS NOT NULL)) AND ((result = 'GRANTED'::text) = (expires_at IS NOT NULL)))) | pdv_approvals_check1: CHECK (((consumed_at IS NULL) = (consumed_ref IS NULL))) | pdv_approvals_pkey: PRIMARY KEY (id) | pdv_approvals_result_check: CHECK ((result = ANY (ARRAY['GRANTED'::text, 'DENIED'::text, 'BAD_CREDENTIALS'::text, 'LOCKED'::text, 'RATE_LIMITED'::text]))) | pdv_approvals_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_approvals_tenant_id_session_id_fkey: FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id) | pdv_approvals_token_hash_key: UNIQUE (token_hash)
--   índices: CREATE UNIQUE INDEX pdv_approvals_pkey ON public.pdv_approvals USING btree (id) | CREATE INDEX pdv_approvals_recent ON public.pdv_approvals USING btree (tenant_id, created_at DESC) | CREATE INDEX pdv_approvals_session ON public.pdv_approvals USING btree (session_id) | CREATE UNIQUE INDEX pdv_approvals_token_hash_key ON public.pdv_approvals USING btree (token_hash)
--   policies: -
--   triggers: approval_guard,approval_truncate
--   PRODUÇÃO: AUSENTE em produção
-- pdv_cash_movements (staging; RLS=true; acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=ar/postgres})
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; session_id uuid NOT NULL; kind text NOT NULL; method text NOT NULL DEFAULT 'CASH'::text; amount numeric(12,2) NOT NULL; reason text; order_id uuid; return_id uuid; created_by uuid NOT NULL; approved_by uuid; created_at timestamp with time zone NOT NULL DEFAULT now(); client_key uuid
--   constraints: pdv_cash_movements_amount_check: CHECK ((abs(amount) <= (1000000)::numeric)) | pdv_cash_movements_check: CHECK (
CASE kind
    WHEN 'OPENING'::text THEN (amount >= (0)::numeric)
    WHEN 'ADJUSTMENT'::text THEN (amount <> (0)::numeric)
    ELSE (amount > (0)::numeric)
END) | pdv_cash_movements_kind_check: CHECK ((kind = ANY (ARRAY['OPENING'::text, 'SALE'::text, 'SUPPLY'::text, 'WITHDRAWAL'::text, 'REFUND'::text, 'ADJUSTMENT'::text]))) | pdv_cash_movements_method_check: CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT'::text, 'DEBIT'::text, 'VOUCHER'::text, 'OTHER'::text]))) | pdv_cash_movements_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_cash_movements_pkey: PRIMARY KEY (id) | pdv_cash_movements_reason_check: CHECK (((reason IS NULL) OR (length(reason) <= 300))) | pdv_cash_movements_tenant_id_session_id_fkey: FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id) | pdv_cash_return_fk: FOREIGN KEY (return_id) REFERENCES pdv_returns(id) NOT VALID
--   índices: CREATE UNIQUE INDEX pdv_cash_client_key ON public.pdv_cash_movements USING btree (session_id, client_key) WHERE (client_key IS NOT NULL) | CREATE UNIQUE INDEX pdv_cash_movements_one_opening ON public.pdv_cash_movements USING btree (session_id) WHERE (kind = 'OPENING'::text) | CREATE UNIQUE INDEX pdv_cash_movements_pkey ON public.pdv_cash_movements USING btree (id) | CREATE INDEX pdv_cash_movements_session_idx ON public.pdv_cash_movements USING btree (session_id, created_at) | CREATE INDEX pdv_cash_movements_tenant_idx ON public.pdv_cash_movements USING btree (tenant_id, created_at DESC)
--   policies: pdv_cash_movements_read [SELECT authenticated] USING ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean CHECK -
--   triggers: pdv_cash_movements_no_truncate,pdv_cash_movements_no_update
--   PRODUÇÃO: colunas DIFERENTES em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; session_id uuid NOT NULL; kind text NOT NULL; method text NOT NULL DEFAULT 'CASH'::text; amount numeric(12,2) NOT NULL; reason text; order_id uuid; return_id uuid; created_by uuid NOT NULL; approved_by uuid; created_at timestamp with time zone NOT NULL DEFAULT now()
--     constraints DIFERENTES em produção: pdv_cash_movements_amount_check: CHECK ((abs(amount) <= (1000000)::numeric)) | pdv_cash_movements_check: CHECK (
CASE kind
    WHEN 'OPENING'::text THEN (amount >= (0)::numeric)
    WHEN 'ADJUSTMENT'::text THEN (amount <> (0)::numeric)
    ELSE (amount > (0)::numeric)
END) | pdv_cash_movements_kind_check: CHECK ((kind = ANY (ARRAY['OPENING'::text, 'SALE'::text, 'SUPPLY'::text, 'WITHDRAWAL'::text, 'REFUND'::text, 'ADJUSTMENT'::text]))) | pdv_cash_movements_method_check: CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT'::text, 'DEBIT'::text, 'VOUCHER'::text, 'OTHER'::text]))) | pdv_cash_movements_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_cash_movements_pkey: PRIMARY KEY (id) | pdv_cash_movements_reason_check: CHECK (((reason IS NULL) OR (length(reason) <= 300))) | pdv_cash_movements_tenant_id_session_id_fkey: FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
--     índices DIFERENTES em produção: CREATE UNIQUE INDEX pdv_cash_movements_one_opening ON public.pdv_cash_movements USING btree (session_id) WHERE (kind = 'OPENING'::text) | CREATE UNIQUE INDEX pdv_cash_movements_pkey ON public.pdv_cash_movements USING btree (id) | CREATE INDEX pdv_cash_movements_session_idx ON public.pdv_cash_movements USING btree (session_id, created_at) | CREATE INDEX pdv_cash_movements_tenant_idx ON public.pdv_cash_movements USING btree (tenant_id, created_at DESC)
--     policies DIFERENTES em produção: pdv_cash_movements_read [SELECT authenticated] USING (EXISTS ( SELECT 1
   FROM pdv_cash_sessions s
  WHERE ((s.id = pdv_cash_movements.session_id) AND (s.tenant_id = pdv_cash_movements.tenant_id)))) CHECK -
-- pdv_cash_sessions (staging; RLS=true; acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arw/postgres})
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; register_id uuid NOT NULL; device_id uuid; operator_id uuid NOT NULL; status text NOT NULL DEFAULT 'OPEN'::text; opening_float numeric(12,2) NOT NULL; opened_at timestamp with time zone NOT NULL DEFAULT now(); closed_at timestamp with time zone; closed_by uuid; close_mode text; counted jsonb; expected jsonb; difference jsonb; reconciled_by uuid; reconciled_at timestamp with time zone; notes text; reconcile_note text
--   constraints: pdv_cash_sessions_check: CHECK (((status = 'OPEN'::text) = (closed_at IS NULL))) | pdv_cash_sessions_close_mode_check: CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text])))) | pdv_cash_sessions_counted_check: CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text))) | pdv_cash_sessions_device_id_fkey: FOREIGN KEY (device_id) REFERENCES pdv_devices(id) | pdv_cash_sessions_difference_check: CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text))) | pdv_cash_sessions_expected_check: CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text))) | pdv_cash_sessions_notes_check: CHECK (((notes IS NULL) OR (length(notes) <= 1000))) | pdv_cash_sessions_opening_float_check: CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric))) | pdv_cash_sessions_pkey: PRIMARY KEY (id) | pdv_cash_sessions_reconcile_note_check: CHECK ((length(reconcile_note) <= 1000)) | pdv_cash_sessions_status_check: CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text]))) | pdv_cash_sessions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_cash_sessions_tenant_id_id_key: UNIQUE (tenant_id, id) | pdv_cash_sessions_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--   índices: CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions USING btree (tenant_id, operator_id) WHERE (status = 'OPEN'::text) | CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions USING btree (register_id) WHERE (status = 'OPEN'::text) | CREATE UNIQUE INDEX pdv_cash_sessions_pkey ON public.pdv_cash_sessions USING btree (id) | CREATE UNIQUE INDEX pdv_cash_sessions_tenant_id_id_key ON public.pdv_cash_sessions USING btree (tenant_id, id) | CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions USING btree (tenant_id, status, opened_at DESC)
--   policies: pdv_cash_sessions_read [SELECT authenticated] USING ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean CHECK -
--   triggers: pdv_e17_lock
--   PRODUÇÃO: colunas DIFERENTES em produção: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; register_id uuid NOT NULL; device_id uuid; operator_id uuid NOT NULL; status text NOT NULL DEFAULT 'OPEN'::text; opening_float numeric(12,2) NOT NULL; opened_at timestamp with time zone NOT NULL DEFAULT now(); closed_at timestamp with time zone; closed_by uuid; close_mode text; counted jsonb; expected jsonb; difference jsonb; reconciled_by uuid; reconciled_at timestamp with time zone; notes text
--     constraints DIFERENTES em produção: pdv_cash_sessions_check: CHECK (((status = 'OPEN'::text) = (closed_at IS NULL))) | pdv_cash_sessions_close_mode_check: CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text])))) | pdv_cash_sessions_counted_check: CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text))) | pdv_cash_sessions_device_id_fkey: FOREIGN KEY (device_id) REFERENCES pdv_devices(id) | pdv_cash_sessions_difference_check: CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text))) | pdv_cash_sessions_expected_check: CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text))) | pdv_cash_sessions_notes_check: CHECK (((notes IS NULL) OR (length(notes) <= 1000))) | pdv_cash_sessions_opening_float_check: CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric))) | pdv_cash_sessions_pkey: PRIMARY KEY (id) | pdv_cash_sessions_status_check: CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text]))) | pdv_cash_sessions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_cash_sessions_tenant_id_id_key: UNIQUE (tenant_id, id) | pdv_cash_sessions_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--     índices IGUAIS
--     policies DIFERENTES em produção: pdv_cash_sessions_read [SELECT authenticated] USING _pdv_can_view_cash(tenant_id, operator_id) CHECK -
-- pdv_devices (staging; RLS=true; acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres})
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; register_id uuid; kind text NOT NULL; name text NOT NULL; token_hash text NOT NULL; user_agent text; created_by uuid; created_at timestamp with time zone NOT NULL DEFAULT now(); last_seen_at timestamp with time zone; revoked_at timestamp with time zone; revoked_by uuid
--   constraints: pdv_devices_kind_check: CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text]))) | pdv_devices_name_check: CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40))) | pdv_devices_pkey: PRIMARY KEY (id) | pdv_devices_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | pdv_devices_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id) | pdv_devices_token_hash_check: CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text)) | pdv_devices_token_hash_key: UNIQUE (token_hash) | pdv_devices_user_agent_check: CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)))
--   índices: CREATE UNIQUE INDEX pdv_devices_pkey ON public.pdv_devices USING btree (id) | CREATE INDEX pdv_devices_tenant_idx ON public.pdv_devices USING btree (tenant_id, revoked_at) | CREATE UNIQUE INDEX pdv_devices_token_hash_key ON public.pdv_devices USING btree (token_hash)
--   policies: -
--   triggers: -
--   PRODUÇÃO: colunas IGUAIS
--     constraints IGUAIS
--     índices IGUAIS
--     policies IGUAIS
-- pdv_registers (staging; RLS=true; acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres})
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; number integer NOT NULL; name text NOT NULL; active boolean NOT NULL DEFAULT true; scale_enabled boolean NOT NULL DEFAULT false; scale_protocol text NOT NULL DEFAULT 'NONE'::text; scale_baud integer NOT NULL DEFAULT 9600; customer_display_enabled boolean NOT NULL DEFAULT false; printer jsonb NOT NULL DEFAULT '{}'::jsonb; created_by uuid; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_registers_name_check: CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40))) | pdv_registers_number_check: CHECK (((number >= 1) AND (number <= 999))) | pdv_registers_pkey: PRIMARY KEY (id) | pdv_registers_printer_check: CHECK (((jsonb_typeof(printer) = 'object'::text) AND (length((printer)::text) <= 4000))) | pdv_registers_scale_baud_check: CHECK ((scale_baud = ANY (ARRAY[2400, 4800, 9600, 19200]))) | pdv_registers_scale_protocol_check: CHECK ((scale_protocol = ANY (ARRAY['NONE'::text, 'TOLEDO_PRT'::text, 'FILIZOLA'::text, 'ELGIN_DP'::text]))) | pdv_registers_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | pdv_registers_tenant_id_id_key: UNIQUE (tenant_id, id) | pdv_registers_tenant_id_number_key: UNIQUE (tenant_id, number)
--   índices: CREATE UNIQUE INDEX pdv_registers_pkey ON public.pdv_registers USING btree (id) | CREATE UNIQUE INDEX pdv_registers_tenant_id_id_key ON public.pdv_registers USING btree (tenant_id, id) | CREATE UNIQUE INDEX pdv_registers_tenant_id_number_key ON public.pdv_registers USING btree (tenant_id, number)
--   policies: -
--   triggers: -
--   PRODUÇÃO: colunas IGUAIS
--     constraints IGUAIS
--     índices IGUAIS
--     policies IGUAIS
-- pdv_return_items (staging; RLS=true; acl={postgres=arwdDxtm/postgres,authenticated=r/postgres})
--   colunas: return_id uuid NOT NULL; order_item_id uuid NOT NULL; product_id uuid NOT NULL; quantity numeric(14,3) NOT NULL; amount numeric(14,2) NOT NULL; restocked boolean NOT NULL; damaged_reason text
--   constraints: pdv_return_items_amount_check: CHECK ((amount >= (0)::numeric)) | pdv_return_items_check: CHECK ((restocked = (damaged_reason IS NULL))) | pdv_return_items_order_item_id_fkey: FOREIGN KEY (order_item_id) REFERENCES order_items(id) | pdv_return_items_pkey: PRIMARY KEY (return_id, order_item_id) | pdv_return_items_quantity_check: CHECK ((quantity > (0)::numeric)) | pdv_return_items_return_id_fkey: FOREIGN KEY (return_id) REFERENCES pdv_returns(id)
--   índices: CREATE INDEX pdv_return_items_line_idx ON public.pdv_return_items USING btree (order_item_id) | CREATE UNIQUE INDEX pdv_return_items_pkey ON public.pdv_return_items USING btree (return_id, order_item_id)
--   policies: pdv_return_items_read [SELECT authenticated] USING (EXISTS ( SELECT
   FROM pdv_returns r
  WHERE (r.id = pdv_return_items.return_id))) CHECK -
--   triggers: immutable
--   PRODUÇÃO: AUSENTE em produção
-- pdv_returns (staging; RLS=true; acl={postgres=arwdDxtm/postgres,authenticated=r/postgres})
--   colunas: id uuid NOT NULL; tenant_id uuid NOT NULL; order_id uuid NOT NULL; session_id uuid NOT NULL; operator_id uuid NOT NULL; self_authorized boolean NOT NULL; kind text NOT NULL; reason text NOT NULL; total_amount numeric(14,2) NOT NULL; refunds jsonb NOT NULL; approval_id uuid; approved_by uuid NOT NULL; client_key uuid NOT NULL; request jsonb NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_returns_approval_id_fkey: FOREIGN KEY (approval_id) REFERENCES pdv_approvals(id) | pdv_returns_approval_id_key: UNIQUE (approval_id) | pdv_returns_check: CHECK ((((length(reason) >= 3) AND (length(reason) <= 160)) AND (reason ~ '^(Arrependimento|Defeito|Produto errado|Troca|Vencido|Outro: .+)$'::text) AND ((reason = 'Troca'::text) = (kind = 'EXCHANGE'::text)))) | pdv_returns_check1: CHECK (((self_authorized = (approved_by = operator_id)) AND (self_authorized = (approval_id IS NULL)))) | pdv_returns_kind_check: CHECK ((kind = ANY (ARRAY['RETURN'::text, 'EXCHANGE'::text]))) | pdv_returns_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_returns_pkey: PRIMARY KEY (id) | pdv_returns_session_id_fkey: FOREIGN KEY (session_id) REFERENCES pdv_cash_sessions(id) | pdv_returns_tenant_id_client_key_key: UNIQUE (tenant_id, client_key) | pdv_returns_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) | pdv_returns_total_amount_check: CHECK ((total_amount >= (0)::numeric))
--   índices: CREATE UNIQUE INDEX pdv_returns_approval_id_key ON public.pdv_returns USING btree (approval_id) | CREATE INDEX pdv_returns_order_idx ON public.pdv_returns USING btree (order_id) | CREATE UNIQUE INDEX pdv_returns_pkey ON public.pdv_returns USING btree (id) | CREATE INDEX pdv_returns_session_idx ON public.pdv_returns USING btree (session_id, created_at) | CREATE UNIQUE INDEX pdv_returns_tenant_id_client_key_key ON public.pdv_returns USING btree (tenant_id, client_key)
--   policies: pdv_returns_read [SELECT authenticated] USING (((operator_id = auth.uid()) AND private.pdv_own_return_session(tenant_id, session_id)) OR ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean) CHECK -
--   triggers: immutable
--   PRODUÇÃO: AUSENTE em produção
-- pdv_sale_payments (staging; RLS=true; acl={postgres=arwdDxtm/postgres,authenticated=r/postgres})
--   colunas: id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; order_id uuid NOT NULL; cash_session_id uuid NOT NULL; method text NOT NULL; amount numeric(12,2) NOT NULL; received_amount numeric(12,2); change_amount numeric(12,2) NOT NULL DEFAULT 0; reference text; created_by uuid NOT NULL; created_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: pdv_sale_payments_amount_check: CHECK (((amount > (0)::numeric) AND (amount < 'Infinity'::numeric))) | pdv_sale_payments_cash_session_id_fkey: FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id) | pdv_sale_payments_change_amount_check: CHECK (((change_amount >= (0)::numeric) AND (change_amount < 'Infinity'::numeric))) | pdv_sale_payments_check: CHECK (((method = 'CASH'::text) OR ((received_amount IS NULL) AND (change_amount = (0)::numeric)))) | pdv_sale_payments_check1: CHECK (
CASE
    WHEN (received_amount IS NULL) THEN (change_amount = (0)::numeric)
    ELSE (received_amount = (amount + change_amount))
END) | pdv_sale_payments_method_check: CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT_CARD'::text, 'DEBIT_CARD'::text, 'OTHER'::text]))) | pdv_sale_payments_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) | pdv_sale_payments_pkey: PRIMARY KEY (id) | pdv_sale_payments_reference_check: CHECK ((length(reference) <= 120)) | pdv_sale_payments_tenant_id_cash_session_id_fkey: FOREIGN KEY (tenant_id, cash_session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
--   índices: CREATE INDEX pdv_sale_payments_order_idx ON public.pdv_sale_payments USING btree (tenant_id, order_id) | CREATE UNIQUE INDEX pdv_sale_payments_pkey ON public.pdv_sale_payments USING btree (id) | CREATE INDEX pdv_sale_payments_session_idx ON public.pdv_sale_payments USING btree (cash_session_id)
--   policies: pdv_sale_payments_read [SELECT authenticated] USING (EXISTS ( SELECT
   FROM pdv_cash_sessions s
  WHERE ((s.id = pdv_sale_payments.cash_session_id) AND (s.tenant_id = pdv_sale_payments.tenant_id)))) CHECK -
--   triggers: pdv_sale_payments_immutable
--   PRODUÇÃO: AUSENTE em produção
-- staff_profiles (staging; RLS=true; acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres})
--   colunas: tenant_id uuid NOT NULL; user_id uuid NOT NULL; username text NOT NULL; display_name text NOT NULL; role text NOT NULL; phone text; avatar_url text; shift_label text; source text NOT NULL DEFAULT 'STAFF'::text; active boolean NOT NULL DEFAULT true; last_login_at timestamp with time zone; created_by uuid; created_at timestamp with time zone NOT NULL DEFAULT now(); updated_at timestamp with time zone NOT NULL DEFAULT now()
--   constraints: staff_profiles_avatar_url_check: CHECK (((avatar_url IS NULL) OR (length(avatar_url) <= 500))) | staff_profiles_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL | staff_profiles_display_name_check: CHECK (((length(btrim(display_name)) >= 2) AND (length(btrim(display_name)) <= 120))) | staff_profiles_phone_check: CHECK (((phone IS NULL) OR ((length(btrim(phone)) >= 8) AND (length(btrim(phone)) <= 32)))) | staff_profiles_pkey: PRIMARY KEY (tenant_id, user_id) | staff_profiles_role_check: CHECK ((role = ANY (ARRAY['MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'KITCHEN'::text, 'WAITER'::text]))) | staff_profiles_shift_label_check: CHECK (((shift_label IS NULL) OR ((length(btrim(shift_label)) >= 1) AND (length(btrim(shift_label)) <= 40)))) | staff_profiles_source_check: CHECK ((source = ANY (ARRAY['STAFF'::text, 'WAITER'::text]))) | staff_profiles_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE | staff_profiles_tenant_id_username_key: UNIQUE (tenant_id, username) | staff_profiles_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE | staff_profiles_username_check: CHECK ((username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'::text))
--   índices: CREATE UNIQUE INDEX staff_profiles_pkey ON public.staff_profiles USING btree (tenant_id, user_id) | CREATE INDEX staff_profiles_tenant_active_idx ON public.staff_profiles USING btree (tenant_id, active) | CREATE UNIQUE INDEX staff_profiles_tenant_id_username_key ON public.staff_profiles USING btree (tenant_id, username) | CREATE INDEX staff_profiles_user_idx ON public.staff_profiles USING btree (user_id)
--   policies: staff_profiles_read [SELECT authenticated] USING ((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text)) CHECK -
--   triggers: -
--   PRODUÇÃO: colunas IGUAIS
--     constraints IGUAIS
--     índices IGUAIS
--     policies IGUAIS
--
-- === OBJETOS private (views usadas pelo fechamento) ===
-- private.pdv_e6_receipts (TABELA; acl={postgres=arwdDxtm/postgres}; produção: AUSENTE)
--   colunas: order_id uuid, fingerprint text, summary jsonb
-- private.pdv_pix_void (TABELA; acl={postgres=arwdDxtm/postgres}; produção: AUSENTE)
--   colunas: order_id uuid, session_id uuid, actor uuid, reason text, cancelled_at timestamp with time zone, review_at timestamp with time zone
-- private.pdv_return_receipts (VIEW; acl={postgres=arwdDxtm/postgres}; produção: AUSENTE)
--   colunas: session_id uuid, id uuid, receipt jsonb
--   definição:
--    SELECT r.session_id,
--       r.id,
--       jsonb_build_object('id', r.id, 'created_at', r.created_at, 'number', o.order_number, 'operator', _pdv_operator_name(r.tenant_id, r.operator_id), 'approver', _pdv_operator_name(r.tenant_id, r.approved_by), 'reason', r.reason, 'total', r.total_amount, 'refunds', r.refunds, 'items', ( SELECT jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', a.quantity, 'amount', a.amount, 'restocked', a.restocked) ORDER BY i.id) AS jsonb_agg
--              FROM (pdv_return_items a
--                JOIN order_items i ON ((i.id = a.order_item_id)))
--             WHERE (a.return_id = r.id))) AS receipt
--      FROM (pdv_returns r
--        JOIN orders o ON ((o.id = r.order_id)));
-- private.pdv_settled_movements (VIEW; acl={postgres=arwdDxtm/postgres}; produção: AUSENTE)
--   colunas: id uuid, tenant_id uuid, session_id uuid, kind text, method text, amount numeric(12,2), reason text, order_id uuid, return_id uuid, created_by uuid, approved_by uuid, created_at timestamp with time zone, client_key uuid
--   definição:
--    SELECT id,
--       tenant_id,
--       session_id,
--       kind,
--       method,
--       amount,
--       reason,
--       order_id,
--       return_id,
--       created_by,
--       approved_by,
--       created_at,
--       client_key
--      FROM pdv_cash_movements m
--     WHERE (NOT (EXISTS ( SELECT
--              FROM orders o
--             WHERE ((o.id = m.order_id) AND (m.kind = 'SALE'::text) AND (m.method = 'PIX'::text) AND ((o.origin)::text = 'pos'::text) AND ((o.payment_method)::text = 'PIX'::text) AND (((o.status)::text = 'CANCELLED'::text) OR ((o.payment_status)::text = 'PENDING'::text))))));
--
-- === DEFINIÇÕES COMPLETAS (staging, sem \r) ===
-- _pdv_can_view_cash(uuid,uuid)
CREATE OR REPLACE FUNCTION public._pdv_can_view_cash(p_tenant uuid, p_operator uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND (
    (p_operator = auth.uid() AND EXISTS (SELECT 1 FROM public.tenant_users tu
       WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant AND tu.status = 'ACTIVE'))
    OR public._pdv_is_manager(p_tenant));
$function$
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

-- _pdv_is_manager(uuid)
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

-- has_store_permission(uuid,text)
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$
;

-- pdv_cash_history(uuid,date,date,text,uuid,uuid,integer,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.pdv_cash_history(p_tenant uuid, p_from date, p_to date, p_status text DEFAULT NULL::text, p_register uuid DEFAULT NULL::uuid, p_operator uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 50, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 IF p_from IS NULL OR p_to IS NULL OR p_to-p_from NOT BETWEEN 0 AND 91
 OR p_status NOT IN ('OPEN','CLOSED','RECONCILED') OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
 THEN RAISE EXCEPTION 'INVALID_INPUT: Escolha um período de até 92 dias.'; END IF;
 RETURN (WITH scoped AS (
 SELECT s FROM public.pdv_cash_sessions s WHERE tenant_id=p_tenant
 AND opened_at >= p_from::timestamp AT TIME ZONE 'America/Sao_Paulo'
 AND opened_at < (p_to+1)::timestamp AT TIME ZONE 'America/Sao_Paulo'),
 page AS (SELECT s FROM scoped WHERE
 CASE WHEN p_status IS NULL THEN (s).status<>'OPEN' ELSE (s).status=p_status END
 AND (p_register IS NULL OR (s).register_id=p_register)
 AND (p_operator IS NULL OR (s).operator_id=p_operator)
 AND (p_before IS NULL OR (s).opened_at<p_before)
 ORDER BY (s).opened_at DESC FETCH FIRST p_limit ROWS WITH TIES)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(public._pdv_e17_card(s) ORDER BY (s).opened_at DESC,(s).id) FROM page),'[]'),
 'registers',(SELECT jsonb_object_agg(id,name) FROM public.pdv_registers WHERE id IN (SELECT (s).register_id FROM scoped)),
 'operators',(SELECT jsonb_object_agg(id,public._pdv_operator_name(p_tenant,id)) FROM (SELECT DISTINCT (s).operator_id id FROM scoped) u)));
END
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

-- pdv_list_cash_sessions(uuid,text,integer)
CREATE OR REPLACE FUNCTION public.pdv_list_cash_sessions(p_tenant uuid, p_status text DEFAULT 'OPEN'::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT public._pdv_is_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente o dono ou o gerente vê os caixas da loja.' USING ERRCODE = '42501';
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('OPEN','CLOSED','RECONCILED') THEN
    RAISE EXCEPTION 'INVALID_INPUT: situação inválida.' USING ERRCODE = '22023';
  END IF;
  RETURN COALESCE((SELECT jsonb_agg(public._pdv_cash_session_json(x.id) ORDER BY x.opened_at DESC)
    FROM (SELECT s.id, s.opened_at FROM public.pdv_cash_sessions s
          WHERE s.tenant_id = p_tenant AND (p_status IS NULL OR s.status = p_status)
          ORDER BY s.opened_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)) x), '[]'::jsonb);
END $function$
;

-- reconcile_cash_session(uuid,uuid,text,text)
CREATE OR REPLACE FUNCTION public.reconcile_cash_session(p_tenant uuid, p_session uuid, p_note text, p_expected_status text DEFAULT 'CLOSED'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE s public.pdv_cash_sessions;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_reconcile');
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND id=p_session FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: Caixa indisponível.'; END IF;
 IF s.status='OPEN' THEN RAISE EXCEPTION 'CASH_SESSION_OPEN: Aguarde o fechamento do caixa.'; END IF;
 IF s.status='RECONCILED' THEN RAISE EXCEPTION 'ALREADY_RECONCILED: Caixa já conciliado.'; END IF;
 IF s.status<>'CLOSED' OR p_expected_status IS DISTINCT FROM s.status OR length(p_note)>1000
 THEN RAISE EXCEPTION 'INVALID_INPUT: Confira a sessão e a nota.'; END IF;
 IF s.operator_id=auth.uid() AND NOT EXISTS(SELECT FROM public.tenant_users WHERE tenant_id=p_tenant AND user_id=auth.uid() AND role_id='OWNER' AND status='ACTIVE')
 THEN RAISE EXCEPTION 'FORBIDDEN: Peça a outra pessoa para conciliar seu turno.'; END IF;
 p_note:=regexp_replace(coalesce(p_note,''),'^[[:space:]]+|[[:space:]]+$','','g');
 IF length(p_note)<3 AND EXISTS(SELECT FROM jsonb_each(s.difference) WHERE value::numeric<>0)
 THEN RAISE EXCEPTION 'NOTE_REQUIRED: Explique a diferença em pelo menos 3 caracteres.'; END IF;
 UPDATE public.pdv_cash_sessions SET status='RECONCILED',reconciled_by=auth.uid(),reconciled_at=clock_timestamp(),
 reconcile_note=nullif(p_note,'') WHERE id=s.id;
 RETURN jsonb_build_object('status','RECONCILED','id',s.id);
END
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

-- _pdv_e17_lock()
CREATE OR REPLACE FUNCTION public._pdv_e17_lock()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF OLD.status='RECONCILED' THEN RAISE EXCEPTION 'CASH_SESSION_LOCKED: Caixa conciliado e travado.'; END IF;
 RETURN NEW;
END
$function$
;

-- _pdv_e17_require(uuid,text)
CREATE OR REPLACE FUNCTION public._pdv_e17_require(p_tenant uuid, p_permission text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NOT public._store_user_permission(auth.uid(),p_tenant,p_permission) THEN
  RAISE EXCEPTION 'FORBIDDEN: Você não tem acesso a este caixa.';
 END IF;
 IF NOT public._pdv_v2_enabled(p_tenant) THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV desativado.'; END IF;
END
$function$
;
