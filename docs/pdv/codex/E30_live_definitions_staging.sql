-- E30 (Corte do PDV antigo para o PDV v2): definições vivas lidas do STAGING (xpplivujnumamospioto) e da PRODUÇÃO (qjmhlbipmwobnuctzpft) em 15/12/2026.
-- PRODUÇÃO está em E28 (main 54e4095, Cloud Run tag pdve628, última migração 20261223000100). E29 (20261224000100) e E24 (20261225000100) existem SÓ no staging (chegam no próximo pacote).
-- Ordem do próximo pacote em produção: E29 -> E24 -> E30. A migração da E30 deve ser 20261226000100 e ter como precondição private.pdv_e24_restore.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=MESMO = md5 normalizado e ACL iguais; prod=DIFERENTE / prod=AUSENTE explicados abaixo.
-- ATENÇÃO CRLF: em PRODUÇÃO _tenant_role_of_caller(uuid) tem \r no texto vivo (staging não). Qualquer guarda por md5 TEM de normalizar com replace(def,E'\r','') e o rollback tem de restaurar o texto ORIGINAL exato (com \r) salvo antes do patch. PGlite deve provar LF e CRLF.
-- ATENÇÃO staging x produção: set_tenant_module(uuid,text,boolean,jsonb) difere SÓ na lista de módulos (staging tem 'nota_fiscal', resto de feat/nota-fiscal aplicado só no staging); get_fiscal_pos_state(uuid) existe SÓ no staging. A E30 NÃO pode depender de get_fiscal_pos_state. A E30 ALTERA set_tenant_module nas DUAS variantes (item abaixo): a guarda md5 aceita o md5 de staging OU o de produção e salva o texto original daquele banco.
--   Tabelas: products/staff_profiles/tenant_modules/tenant_users diferem só na ACL de service_role (staging Dxtm, produção arwdDxtm), no texto do CHECK de products.stock_quantity (cast) e na lista do CHECK tenant_modules_module_key_check (nota_fiscal). Nada disso muda a E30.
-- process_pos_sale_atomic e process_pos_sale_atomic_v2 (PDV antigo / PDVModal) usam SET search_path TO 'public','pg_temp' (legado). Se a E30 aplicar guarda nelas: guarda md5 normalizada, texto original exato em private.pdv_e30_restore, rollback byte-idêntico, PGlite LF/CRLF; NÃO mudar o search_path delas nem o resto do corpo.
-- NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen'). Gating do PDV v2: _pdv_v2_enabled(tenant) = tenant_modules(pos).enabled AND config->'pdv_v2' = true (hoje só mercado-teste-dc em produção; stg-adega-a no staging).
-- ATENÇÃO interruptor / BRECHA: set_tenant_module exige só OWNER e grava p_config inteiro quando não é '{}' -> hoje o próprio dono já consegue ligar/desligar pdv_v2, em staging E em produção (conferido em 15/12/2026, só leitura). Regra do David: o pdv_v2 é liberado pela PLATAFORMA, só para mercado-teste-dc.
--   E30 fecha a brecha: set_tenant_module, quando p_key='pos', preserva exatamente o valor anterior de config->'pdv_v2' (mantém se existia, remove se não existia); o resto fica idêntico. Guarda md5 normalizada (aceita staging 4ed5b9dc02cdce981fdccfd4c0b6e73f OU produção 9cc142d9953cd43c060b74b25a4818e5), texto original exato em private.pdv_e30_restore, rollback byte-idêntico.
--   Outros caminhos de escrita em tenant_modules (conferidos): pdv_save_cash_settings só aceita pdv_blind_close/pdv_show_difference/pdv_withdrawal_limit/pdv_close_diff_limit; configure_dine_in e set_salon_delivery_code_required gravam só dine_in; authenticated tem só SELECT em tenant_modules (RLS só de leitura). Schema private: sem USAGE para anon/authenticated/service_role (staging e produção).
--   Lista da plataforma: private.pdv_v2_allowlist. Seed: mercado-teste-dc 69f2f7eb-560c-409c-8d68-cfcfbcbf83f5 (produção); no staging essa loja NÃO existe, então o staging recebe stg-adega-a 5a000000-0000-4000-8000-00000000000a só quando mercado-teste-dc não existe.
--   Qualquer RPC nova de ativação (pdv_set_v2) exige a lista, preserva as outras chaves da config (como withPdvV2 em src/pdv/flags.ts) e grava auditoria.
-- Fuso do banco: UTC; datas para a tela em America/Sao_Paulo.
--
-- === DADOS REAIS ===
-- staging: {"pos_enabled":2,"pdv_v2":["stg-adega-a"],"old_pos_sales_30d_by_store":null,"v2_sales_30d":0,"registers":2,"devices_active":1,"totem_pending":0,"last_migration":"20261225000100"}
-- produção: {"pos_enabled":38,"pdv_v2":["mercado-teste-dc"],"old_pos_sales_30d_by_store":[{"slug":"perfumaria-maximum","n":1}],"v2_sales_30d":0,"registers":0,"devices_active":0,"totem_pending":0,"last_migration":"20261223000100"}
--   (produção: 38 lojas com o módulo pos ligado, só mercado-teste-dc com pdv_v2, NENHUM caixa (pdv_registers) nem aparelho pareado ainda; o PDV antigo teve só 1 venda nos últimos 30 dias.)
--
-- === FUNÇÕES (42 no staging) ===
-- _pdv_can_view_cash(uuid,uuid)  md5=6146a7ac5868c9a771cb52d461105434  crlf=false  prod=MESMO  md5_prod=6146a7ac5868c9a771cb52d461105434  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- _pdv_cash_settings(uuid)  md5=0251910cbc857ac2d732a19f23638bf5  crlf=false  prod=MESMO  md5_prod=0251910cbc857ac2d732a19f23638bf5  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_design_default()  md5=eb3d4a0a79744d63fb9347807630561a  crlf=false  prod=MESMO  md5_prod=eb3d4a0a79744d63fb9347807630561a  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d  crlf=false  prod=MESMO  md5_prod=e6c7f976171b491ad850f7c77215eb5d  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_e17_require(uuid,text)  md5=d31a91384a5faa578016fe45bc3f5059  crlf=false  prod=MESMO  md5_prod=d31a91384a5faa578016fe45bc3f5059  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_is_manager(uuid)  md5=548b2df832b12baa339b2061b775ca1a  crlf=false  prod=MESMO  md5_prod=548b2df832b12baa339b2061b775ca1a  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_require_manager(uuid)  md5=a7a3a0e176b3536de9352b2a6b28280d  crlf=false  prod=MESMO  md5_prod=a7a3a0e176b3536de9352b2a6b28280d  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_token_hash(text)  md5=81dae70bbadb771dc39405a762fa3bd6  crlf=false  prod=MESMO  md5_prod=81dae70bbadb771dc39405a762fa3bd6  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  crlf=false  prod=MESMO  md5_prod=5eb4689ab87f088a58683aa9203a5e68  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=MESMO  md5_prod=e8da6bd6d2c4490aa578734313f2f8f4  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  md5_prod=0d7ca007867afe09eed48ac2fcff3429  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- _tenant_module_disable_blockers(uuid,text)  md5=a2007135af39a83d70165080727d5d63  crlf=false  prod=MESMO  md5_prod=a2007135af39a83d70165080727d5d63  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _tenant_role_of_caller(uuid)  md5=6173fc14e5f85d500df411a6c811cbd6  crlf=false  prod=MESMO  md5_prod=6173fc14e5f85d500df411a6c811cbd6  crlf_prod=true  secdef=true  acl={postgres=X/postgres}
-- _totem_approve_payment(uuid,uuid)  md5=11a79e4ed7c60210ac9289072caaa545  crlf=false  prod=MESMO  md5_prod=11a79e4ed7c60210ac9289072caaa545  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- assert_tenant_module_enabled(uuid,text)  md5=cfd7de684db52d26cd6a582512637807  crlf=false  prod=MESMO  md5_prod=cfd7de684db52d26cd6a582512637807  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- confirm_manual_totem_payment(uuid,text)  md5=f54cea82f1068ff7f8eb8c0a9632c647  crlf=false  prod=MESMO  md5_prod=f54cea82f1068ff7f8eb8c0a9632c647  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_fiscal_pos_state(uuid)  md5=769dfaf4544408f1841934072c383c9c  crlf=false  prod=AUSENTE  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_design_admin(uuid)  md5=398f6f7cbe501a036f724831347c65e3  crlf=false  prod=MESMO  md5_prod=398f6f7cbe501a036f724831347c65e3  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_design(uuid)  md5=613329f3cfb83f57fb88ae2f1d42797f  crlf=false  prod=MESMO  md5_prod=613329f3cfb83f57fb88ae2f1d42797f  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_public_modules(uuid)  md5=10c4f3fdccab8835c8305798c91e380e  crlf=false  prod=MESMO  md5_prod=10c4f3fdccab8835c8305798c91e380e  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  md5_prod=03a05644eb43ea278e2d8e56b43894d9  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- list_pending_totem_payments(uuid)  md5=c562cc79faa6516ab52ddd8ae6fea59e  crlf=false  prod=MESMO  md5_prod=c562cc79faa6516ab52ddd8ae6fea59e  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- list_store_role_permissions(uuid)  md5=0a879e75324765252d4b6f8e12f0fd8d  crlf=false  prod=MESMO  md5_prod=0a879e75324765252d4b6f8e12f0fd8d  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- log_audit_event(character varying,character varying,text,character varying,text,text,uuid)  md5=2e2a59581b7fcf1d2c08787d96eb4489  crlf=false  prod=MESMO  md5_prod=2e2a59581b7fcf1d2c08787d96eb4489  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- pdv_cash_access(uuid)  md5=fb1931bb2cebc57978d5f2d7913856ec  crlf=false  prod=MESMO  md5_prod=fb1931bb2cebc57978d5f2d7913856ec  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_create_pairing_code(uuid,text,uuid,text)  md5=a3b354de8b267f324dbc1c5c727095fb  crlf=false  prod=MESMO  md5_prod=a3b354de8b267f324dbc1c5c727095fb  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_device_context(text)  md5=671f7e71dd6e99d21e39c81ef7acf7c3  crlf=false  prod=MESMO  md5_prod=671f7e71dd6e99d21e39c81ef7acf7c3  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- pdv_get_cash_settings(uuid)  md5=27682e976557412281abfdb8b2a3026a  crlf=false  prod=MESMO  md5_prod=27682e976557412281abfdb8b2a3026a  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_get_scale_settings(uuid)  md5=96b28cb5a40db38e64b597d98b64aa06  crlf=false  prod=MESMO  md5_prod=96b28cb5a40db38e64b597d98b64aa06  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_list_cash_sessions(uuid,text,integer)  md5=80287925863ec5ff3cb2fdc37f89aea0  crlf=false  prod=MESMO  md5_prod=80287925863ec5ff3cb2fdc37f89aea0  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_list_devices(uuid)  md5=9e12ffdb5d213e809b2516c2d24abaeb  crlf=false  prod=MESMO  md5_prod=9e12ffdb5d213e809b2516c2d24abaeb  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_list_registers(uuid)  md5=60d3beb70be5d2794ad8970da52b4fd6  crlf=false  prod=MESMO  md5_prod=60d3beb70be5d2794ad8970da52b4fd6  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_live_registers(uuid)  md5=18759b287e140f9b8c97062d0270c5cc  crlf=false  prod=MESMO  md5_prod=18759b287e140f9b8c97062d0270c5cc  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_my_cash_session(text)  md5=62ef9d2ee6e0738c6f1c47cc98a85b71  crlf=false  prod=MESMO  md5_prod=62ef9d2ee6e0738c6f1c47cc98a85b71  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_open_cash_session(text,numeric,uuid)  md5=fa1449b335821357bca66245100439a5  crlf=false  prod=MESMO  md5_prod=fa1449b335821357bca66245100439a5  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_redeem_pairing_code(text,text,text)  md5=a28dc5b7879e6969dc94e6cbd537538a  crlf=false  prod=MESMO  md5_prod=a28dc5b7879e6969dc94e6cbd537538a  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)  md5=db3c0fe072ff5ea2ed258ed4225b1dad  crlf=false  prod=MESMO  md5_prod=db3c0fe072ff5ea2ed258ed4225b1dad  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- process_pos_sale_atomic_v2(uuid,jsonb,text,text,text,uuid,text,uuid,text)  md5=56e6d88b9ff7bd135a3450ab88567771  crlf=false  prod=MESMO  md5_prod=56e6d88b9ff7bd135a3450ab88567771  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- process_pos_sale_atomic(uuid,jsonb,text,text,text,uuid,text,uuid,text)  md5=039b03f37f8bed5831b2ca77a131b8e6  crlf=false  prod=MESMO  md5_prod=039b03f37f8bed5831b2ca77a131b8e6  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- set_tenant_module(uuid,text,boolean,jsonb)  md5=4ed5b9dc02cdce981fdccfd4c0b6e73f  crlf=false  prod=DIFERENTE  md5_prod=9cc142d9953cd43c060b74b25a4818e5  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- validate_coupon_pos(uuid,text,jsonb,uuid)  md5=80a5910fae2125fb28cd7b1c6d515a42  crlf=false  prod=MESMO  md5_prod=80a5910fae2125fb28cd7b1c6d515a42  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- validate_coupon(text,text,jsonb)  md5=6ea6e4710d5130ea9fc663c84fdc7647  crlf=false  prod=MESMO  md5_prod=6ea6e4710d5130ea9fc663c84fdc7647  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
--
-- === TABELAS (staging; diferenças de produção listadas no cabeçalho) ===
-- ----- public.pdv_cash_sessions  rls=true  acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arw/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     register_id uuid NOT NULL
--     device_id uuid
--     operator_id uuid NOT NULL
--     status text NOT NULL DEFAULT 'OPEN'::text
--     opening_float numeric(12,2) NOT NULL
--     opened_at timestamp with time zone NOT NULL DEFAULT now()
--     closed_at timestamp with time zone
--     closed_by uuid
--     close_mode text
--     counted jsonb
--     expected jsonb
--     difference jsonb
--     reconciled_by uuid
--     reconciled_at timestamp with time zone
--     notes text
--     reconcile_note text
--   [constraints]
--     pdv_cash_sessions_check: CHECK (((status = 'OPEN'::text) = (closed_at IS NULL)))
--     pdv_cash_sessions_close_mode_check: CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text]))))
--     pdv_cash_sessions_counted_check: CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text)))
--     pdv_cash_sessions_device_id_fkey: FOREIGN KEY (device_id) REFERENCES pdv_devices(id)
--     pdv_cash_sessions_difference_check: CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text)))
--     pdv_cash_sessions_expected_check: CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text)))
--     pdv_cash_sessions_notes_check: CHECK (((notes IS NULL) OR (length(notes) <= 1000)))
--     pdv_cash_sessions_opening_float_check: CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric)))
--     pdv_cash_sessions_pkey: PRIMARY KEY (id)
--     pdv_cash_sessions_reconcile_note_check: CHECK ((length(reconcile_note) <= 1000))
--     pdv_cash_sessions_status_check: CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text])))
--     pdv_cash_sessions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id)
--     pdv_cash_sessions_tenant_id_id_key: UNIQUE (tenant_id, id)
--     pdv_cash_sessions_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--   [índices]
--     CREATE UNIQUE INDEX pdv_cash_sessions_pkey ON public.pdv_cash_sessions USING btree (id)
--     CREATE UNIQUE INDEX pdv_cash_sessions_tenant_id_id_key ON public.pdv_cash_sessions USING btree (tenant_id, id)
--     CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions USING btree (tenant_id, operator_id) WHERE (status = 'OPEN'::text)
--     CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions USING btree (register_id) WHERE (status = 'OPEN'::text)
--     CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions USING btree (tenant_id, status, opened_at DESC)
--   [policies]
--     pdv_cash_sessions_read SELECT to authenticated using(((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean) check()
--   [triggers]
--     CREATE TRIGGER pdv_e17_lock BEFORE UPDATE ON public.pdv_cash_sessions FOR EACH ROW EXECUTE FUNCTION _pdv_e17_lock()
-- ----- public.pdv_devices  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     register_id uuid
--     kind text NOT NULL
--     name text NOT NULL
--     token_hash text NOT NULL
--     user_agent text
--     created_by uuid
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     last_seen_at timestamp with time zone
--     revoked_at timestamp with time zone
--     revoked_by uuid
--   [constraints]
--     pdv_devices_kind_check: CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])))
--     pdv_devices_name_check: CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)))
--     pdv_devices_pkey: PRIMARY KEY (id)
--     pdv_devices_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     pdv_devices_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--     pdv_devices_token_hash_check: CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
--     pdv_devices_token_hash_key: UNIQUE (token_hash)
--     pdv_devices_user_agent_check: CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)))
--   [índices]
--     CREATE UNIQUE INDEX pdv_devices_pkey ON public.pdv_devices USING btree (id)
--     CREATE UNIQUE INDEX pdv_devices_token_hash_key ON public.pdv_devices USING btree (token_hash)
--     CREATE INDEX pdv_devices_tenant_idx ON public.pdv_devices USING btree (tenant_id, revoked_at)
-- ----- public.pdv_pairing_codes  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     code_hash text NOT NULL
--     kind text NOT NULL
--     register_id uuid
--     device_name text
--     created_by uuid NOT NULL
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     expires_at timestamp with time zone NOT NULL
--     used_at timestamp with time zone
--     used_by_device uuid
--   [constraints]
--     pdv_pairing_codes_code_hash_check: CHECK ((code_hash ~ '^[0-9a-f]{64}$'::text))
--     pdv_pairing_codes_code_hash_key: UNIQUE (code_hash)
--     pdv_pairing_codes_device_name_check: CHECK (((device_name IS NULL) OR ((length(btrim(device_name)) >= 1) AND (length(btrim(device_name)) <= 40))))
--     pdv_pairing_codes_kind_check: CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])))
--     pdv_pairing_codes_pkey: PRIMARY KEY (id)
--     pdv_pairing_codes_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     pdv_pairing_codes_tenant_id_register_id_fkey: FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--     pdv_pairing_codes_used_by_device_fkey: FOREIGN KEY (used_by_device) REFERENCES pdv_devices(id)
--   [índices]
--     CREATE UNIQUE INDEX pdv_pairing_codes_pkey ON public.pdv_pairing_codes USING btree (id)
--     CREATE UNIQUE INDEX pdv_pairing_codes_code_hash_key ON public.pdv_pairing_codes USING btree (code_hash)
--     CREATE INDEX pdv_pairing_codes_tenant_idx ON public.pdv_pairing_codes USING btree (tenant_id, expires_at) WHERE (used_at IS NULL)
-- ----- public.pdv_product_barcode_keys  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     code text NOT NULL
--   [constraints]
--     pdv_product_barcode_keys_pkey: PRIMARY KEY (tenant_id, code)
--   [índices]
--     CREATE UNIQUE INDEX pdv_product_barcode_keys_pkey ON public.pdv_product_barcode_keys USING btree (tenant_id, code)
-- ----- public.pdv_registers  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     number integer NOT NULL
--     name text NOT NULL
--     active boolean NOT NULL DEFAULT true
--     scale_enabled boolean NOT NULL DEFAULT false
--     scale_protocol text NOT NULL DEFAULT 'NONE'::text
--     scale_baud integer NOT NULL DEFAULT 9600
--     customer_display_enabled boolean NOT NULL DEFAULT false
--     printer jsonb NOT NULL DEFAULT '{}'::jsonb
--     created_by uuid
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     pdv_registers_name_check: CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)))
--     pdv_registers_number_check: CHECK (((number >= 1) AND (number <= 999)))
--     pdv_registers_pkey: PRIMARY KEY (id)
--     pdv_registers_printer_check: CHECK (((jsonb_typeof(printer) = 'object'::text) AND (length((printer)::text) <= 4000)))
--     pdv_registers_scale_baud_check: CHECK ((scale_baud = ANY (ARRAY[2400, 4800, 9600, 19200])))
--     pdv_registers_scale_protocol_check: CHECK ((scale_protocol = ANY (ARRAY['NONE'::text, 'TOLEDO_PRT'::text, 'FILIZOLA'::text, 'ELGIN_DP'::text])))
--     pdv_registers_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     pdv_registers_tenant_id_id_key: UNIQUE (tenant_id, id)
--     pdv_registers_tenant_id_number_key: UNIQUE (tenant_id, number)
--   [índices]
--     CREATE UNIQUE INDEX pdv_registers_pkey ON public.pdv_registers USING btree (id)
--     CREATE UNIQUE INDEX pdv_registers_tenant_id_number_key ON public.pdv_registers USING btree (tenant_id, number)
--     CREATE UNIQUE INDEX pdv_registers_tenant_id_id_key ON public.pdv_registers USING btree (tenant_id, id)
-- ----- public.pdv_scale_settings  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     enabled boolean NOT NULL DEFAULT false
--     prefix text NOT NULL DEFAULT '2'::text
--     plu_digits smallint NOT NULL DEFAULT 5
--     value_kind text NOT NULL DEFAULT 'WEIGHT'::text
--     value_digits smallint NOT NULL DEFAULT 6
--     updated_by uuid
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     pdv_scale_settings_check: CHECK (((((length(prefix) + plu_digits) + value_digits) + 1) = 13))
--     pdv_scale_settings_pkey: PRIMARY KEY (tenant_id)
--     pdv_scale_settings_plu_digits_check: CHECK (((plu_digits >= 4) AND (plu_digits <= 6)))
--     pdv_scale_settings_prefix_check: CHECK ((prefix ~ '^2[0-9]?$'::text))
--     pdv_scale_settings_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     pdv_scale_settings_value_digits_check: CHECK (((value_digits >= 5) AND (value_digits <= 7)))
--     pdv_scale_settings_value_kind_check: CHECK ((value_kind = ANY (ARRAY['WEIGHT'::text, 'PRICE'::text])))
--   [índices]
--     CREATE UNIQUE INDEX pdv_scale_settings_pkey ON public.pdv_scale_settings USING btree (tenant_id)
-- ----- public.products  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=arwd/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     category_id uuid
--     name character varying(255) NOT NULL
--     description text
--     image_url text NOT NULL
--     price numeric(10,2) NOT NULL
--     promotional_price numeric(10,2)
--     cost_price numeric(10,2)
--     sku character varying(64)
--     unit character varying(16) NOT NULL DEFAULT 'un'::character varying
--     stock_quantity numeric(14,3) NOT NULL DEFAULT 0
--     min_stock_alert integer DEFAULT 5
--     is_active boolean NOT NULL DEFAULT true
--     is_featured boolean NOT NULL DEFAULT false
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--     is_demo boolean NOT NULL DEFAULT false
--     stock_unit character varying(2) NOT NULL DEFAULT 'un'::character varying
--     min_stock numeric(14,3) NOT NULL DEFAULT 5
--     safety_stock numeric(14,3) NOT NULL DEFAULT 0
--     track_lots boolean NOT NULL DEFAULT false
--     stock_is_resale boolean NOT NULL DEFAULT false
--     carousel_only boolean NOT NULL DEFAULT false
--     sold_by_weight boolean NOT NULL DEFAULT false
--     scale_plu text
--     barcode text
--   [constraints]
--     products_barcode_check: CHECK (((barcode <> ''::text) AND (barcode = btrim(barcode))))
--     products_category_id_fkey: FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL
--     products_cost_price_check: CHECK ((cost_price >= (0)::numeric))
--     products_min_stock_check: CHECK ((min_stock >= (0)::numeric))
--     products_pdv_plu_check: CHECK (((scale_plu IS NULL) OR sold_by_weight))
--     products_pdv_unit_check: CHECK ((((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying])::text[])) OR ((NOT sold_by_weight) AND (scale_plu IS NULL) AND (barcode IS NULL))))
--     products_pdv_weight_check: CHECK (((NOT sold_by_weight) OR ((unit)::text = ANY ((ARRAY['kg'::character varying, 'g'::character varying])::text[]))))
--     products_pkey: PRIMARY KEY (id)
--     products_price_check: CHECK ((price >= (0)::numeric))
--     products_promotional_price_check: CHECK ((promotional_price >= (0)::numeric))
--     products_safety_stock_check: CHECK ((safety_stock >= (0)::numeric))
--     products_scale_plu_check: CHECK ((scale_plu ~ '^[0-9]{4,6}$'::text))
--     products_stock_quantity_check: CHECK (((stock_quantity)::numeric >= (0)::numeric))
--     products_stock_unit_check: CHECK (((stock_unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[])))
--     products_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     products_tenant_id_id_key: UNIQUE (tenant_id, id)
--     products_tenant_id_id_stock_key: UNIQUE (tenant_id, id)
--   [índices]
--     CREATE UNIQUE INDEX products_pkey ON public.products USING btree (id)
--     CREATE INDEX idx_products_tenant ON public.products USING btree (tenant_id, is_active)
--     CREATE INDEX idx_products_category ON public.products USING btree (category_id)
--     CREATE INDEX idx_products_demo ON public.products USING btree (tenant_id, is_demo)
--     CREATE UNIQUE INDEX products_tenant_id_id_key ON public.products USING btree (tenant_id, id)
--     CREATE UNIQUE INDEX products_tenant_id_id_uidx ON public.products USING btree (tenant_id, id)
--     CREATE UNIQUE INDEX products_tenant_scale_plu_key ON public.products USING btree (tenant_id, scale_plu) WHERE (scale_plu IS NOT NULL)
--     CREATE UNIQUE INDEX products_tenant_id_id_stock_key ON public.products USING btree (tenant_id, id)
--   [policies]
--     carousel_product_anon ALL to anon using((NOT carousel_only)) check()
--     carousel_product_manager ALL to authenticated using(((NOT carousel_only) OR is_tenant_owner_or_manager(tenant_id))) check(((NOT carousel_only) OR is_tenant_owner_or_manager(tenant_id)))
--     entrega1_catalog_delete DELETE to authenticated using(has_store_permission(tenant_id, 'manage_catalog'::text)) check()
--     entrega1_catalog_insert INSERT to authenticated using() check(has_store_permission(tenant_id, 'manage_catalog'::text))
--     entrega1_products_permission UPDATE to authenticated using((has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text))) check((has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)))
--     entrega1_products_write UPDATE to authenticated using((has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text))) check((has_store_permission(tenant_id, 'manage_catalog'::text) OR has_store_permission(tenant_id, 'manage_inventory'::text)))
--     products_admin_manage ALL to public using((is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]))) check()
--     products_staff_select SELECT to public using((is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text]))) check()
--     products_waiter_select SELECT to authenticated using(has_tenant_scoped_role(tenant_id, ARRAY['WAITER'::text])) check()
--   [triggers]
--     CREATE TRIGGER pdv_product_cost_insert AFTER INSERT ON public.products FOR EACH ROW WHEN ((new.cost_price IS NOT NULL)) EXECUTE FUNCTION _pdv_record_product_cost()
--     CREATE TRIGGER pdv_product_cost_update AFTER UPDATE ON public.products FOR EACH ROW WHEN ((old.cost_price IS DISTINCT FROM new.cost_price)) EXECUTE FUNCTION _pdv_record_product_cost()
--     CREATE TRIGGER pdv_product_main_barcode_key AFTER INSERT OR DELETE OR UPDATE OF barcode, tenant_id ON public.products FOR EACH ROW EXECUTE FUNCTION _pdv_sync_barcode_key('barcode')
--     CREATE TRIGGER stock_product_defaults BEFORE INSERT OR UPDATE OF unit, min_stock_alert ON public.products FOR EACH ROW EXECUTE FUNCTION _stock_product_defaults()
--     CREATE TRIGGER stock_product_opening_balance AFTER INSERT ON public.products FOR EACH ROW EXECUTE FUNCTION _demo_pack_product_opening_balance()
-- ----- public.staff_profiles  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     user_id uuid NOT NULL
--     username text NOT NULL
--     display_name text NOT NULL
--     role text NOT NULL
--     phone text
--     avatar_url text
--     shift_label text
--     source text NOT NULL DEFAULT 'STAFF'::text
--     active boolean NOT NULL DEFAULT true
--     last_login_at timestamp with time zone
--     created_by uuid
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     staff_profiles_avatar_url_check: CHECK (((avatar_url IS NULL) OR (length(avatar_url) <= 500)))
--     staff_profiles_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
--     staff_profiles_display_name_check: CHECK (((length(btrim(display_name)) >= 2) AND (length(btrim(display_name)) <= 120)))
--     staff_profiles_phone_check: CHECK (((phone IS NULL) OR ((length(btrim(phone)) >= 8) AND (length(btrim(phone)) <= 32))))
--     staff_profiles_pkey: PRIMARY KEY (tenant_id, user_id)
--     staff_profiles_role_check: CHECK ((role = ANY (ARRAY['MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'KITCHEN'::text, 'WAITER'::text])))
--     staff_profiles_shift_label_check: CHECK (((shift_label IS NULL) OR ((length(btrim(shift_label)) >= 1) AND (length(btrim(shift_label)) <= 40))))
--     staff_profiles_source_check: CHECK ((source = ANY (ARRAY['STAFF'::text, 'WAITER'::text])))
--     staff_profiles_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     staff_profiles_tenant_id_username_key: UNIQUE (tenant_id, username)
--     staff_profiles_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
--     staff_profiles_username_check: CHECK ((username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'::text))
--   [índices]
--     CREATE UNIQUE INDEX staff_profiles_pkey ON public.staff_profiles USING btree (tenant_id, user_id)
--     CREATE UNIQUE INDEX staff_profiles_tenant_id_username_key ON public.staff_profiles USING btree (tenant_id, username)
--     CREATE INDEX staff_profiles_tenant_active_idx ON public.staff_profiles USING btree (tenant_id, active)
--     CREATE INDEX staff_profiles_user_idx ON public.staff_profiles USING btree (user_id)
--   [policies]
--     staff_profiles_read SELECT to authenticated using(((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text))) check()
-- ----- public.store_role_permissions  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     role text NOT NULL
--     permission text NOT NULL
--     enabled boolean NOT NULL
--   [constraints]
--     store_role_permissions_check: CHECK (((role <> 'OWNER'::text) OR enabled))
--     store_role_permissions_permission_check: CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text, 'pdv_reconcile'::text, 'pdv_return'::text])))
--     store_role_permissions_pkey: PRIMARY KEY (tenant_id, role, permission)
--     store_role_permissions_role_check: CHECK ((role = ANY (ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text, 'WAITER'::text, 'KITCHEN'::text])))
--     store_role_permissions_role_fkey: FOREIGN KEY (role) REFERENCES roles(id)
--     store_role_permissions_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   [índices]
--     CREATE UNIQUE INDEX store_role_permissions_pkey ON public.store_role_permissions USING btree (tenant_id, role, permission)
--   [policies]
--     entrega1_permissions_read SELECT to authenticated using(has_store_permission(tenant_id, 'manage_team'::text)) check()
-- ----- public.tenant_modules  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     module_key text NOT NULL
--     enabled boolean NOT NULL DEFAULT false
--     config jsonb NOT NULL DEFAULT '{}'::jsonb
--     updated_by uuid
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     tenant_modules_module_key_check: CHECK ((module_key = ANY (ARRAY['addons'::text, 'barcode'::text, 'counter'::text, 'credit_tab'::text, 'delivery'::text, 'dine_in'::text, 'kds'::text, 'loyalty'::text, 'nota_fiscal'::text, 'pickup'::text, 'pos'::text, 'printing'::text, 'quotes'::text, 'reserve_exchange'::text, 'scheduling'::text, 'service_fee'::text, 'store_presentation'::text, 'street_vendor'::text, 'substitution'::text, 'totem'::text, 'variants'::text, 'weight'::text])))
--     tenant_modules_pkey: PRIMARY KEY (tenant_id, module_key)
--     tenant_modules_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     tenant_modules_updated_by_fkey: FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
--   [índices]
--     CREATE UNIQUE INDEX tenant_modules_pkey ON public.tenant_modules USING btree (tenant_id, module_key)
--     CREATE INDEX idx_tenant_modules_enabled ON public.tenant_modules USING btree (tenant_id, module_key) WHERE enabled
--   [policies]
--     tenant_modules_select_members SELECT to authenticated using(is_tenant_module_member(tenant_id)) check()
--   [triggers]
--     CREATE TRIGGER salon_delivery_code_setting_guard BEFORE INSERT OR UPDATE OF config ON public.tenant_modules FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_setting_guard()
-- ----- public.tenant_pdv_design  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     published jsonb NOT NULL
--     draft jsonb
--     version integer NOT NULL DEFAULT 1
--     updated_by uuid
--     updated_at timestamp with time zone
--     published_by uuid
--     published_at timestamp with time zone
--   [constraints]
--     tenant_pdv_design_draft_check: CHECK ((octet_length((draft)::text) <= 16384))
--     tenant_pdv_design_pkey: PRIMARY KEY (tenant_id)
--     tenant_pdv_design_published_check: CHECK ((octet_length((published)::text) <= 16384))
--     tenant_pdv_design_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     tenant_pdv_design_version_check: CHECK ((version > 0))
--   [índices]
--     CREATE UNIQUE INDEX tenant_pdv_design_pkey ON public.tenant_pdv_design USING btree (tenant_id)
-- ----- public.tenant_users  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     user_id uuid NOT NULL
--     tenant_id uuid
--     role_id character varying(32) NOT NULL
--     status character varying(32) NOT NULL DEFAULT 'ACTIVE'::character varying
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     tenant_users_pkey: PRIMARY KEY (id)
--     tenant_users_role_id_fkey: FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE RESTRICT
--     tenant_users_status_check: CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'INVITED'::character varying, 'PENDING'::character varying, 'INACTIVE'::character varying])::text[])))
--     tenant_users_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     tenant_users_user_id_fkey: FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
--     tenant_users_user_id_tenant_id_key: UNIQUE (user_id, tenant_id)
--   [índices]
--     CREATE UNIQUE INDEX tenant_users_pkey ON public.tenant_users USING btree (id)
--     CREATE UNIQUE INDEX tenant_users_user_id_tenant_id_key ON public.tenant_users USING btree (user_id, tenant_id)
--     CREATE INDEX idx_tenant_users_user ON public.tenant_users USING btree (user_id)
--     CREATE INDEX idx_tenant_users_tenant ON public.tenant_users USING btree (tenant_id)
--     CREATE UNIQUE INDEX uq_tenant_users_global_user ON public.tenant_users USING btree (user_id) WHERE (tenant_id IS NULL)
--   [policies]
--     entrega1_members_read SELECT to authenticated using(((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text))) check()
--     tenant_users_select_scope SELECT to public using(((user_id = auth.uid()) OR is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]))) check()
--   [triggers]
--     CREATE TRIGGER garcom_v3_membership_revoked AFTER UPDATE OF role_id, status ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION _garcom_v3_membership_revoked()
--     CREATE TRIGGER trg_driver_locations_clear_link AFTER DELETE OR UPDATE OF status, role_id, tenant_id, user_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_driver_locations_clear_on_link()
--     CREATE TRIGGER trg_tenant_users_no_driver_staff BEFORE INSERT OR UPDATE OF user_id, tenant_id, role_id ON public.tenant_users FOR EACH ROW EXECUTE FUNCTION trg_tenant_users_no_driver_staff()
-- ----- public.totem_devices  rls=true  acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     totem_user_id uuid
--     activated_by uuid
--     activation_kind text NOT NULL
--     label text NOT NULL
--     token_hash text NOT NULL
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     last_seen_at timestamp with time zone
--     revoked_at timestamp with time zone
--   [constraints]
--     totem_devices_activation_kind_check: CHECK ((activation_kind = ANY (ARRAY['TOTEM_USER'::text, 'STAFF'::text])))
--     totem_devices_kind_user: CHECK ((((activation_kind = 'TOTEM_USER'::text) AND (totem_user_id IS NOT NULL)) OR ((activation_kind = 'STAFF'::text) AND (activated_by IS NOT NULL))))
--     totem_devices_label_len: CHECK (((char_length(label) >= 1) AND (char_length(label) <= 40)))
--     totem_devices_pkey: PRIMARY KEY (id)
--     totem_devices_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     totem_devices_token_hash_hex: CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
--     totem_devices_totem_user_id_fkey: FOREIGN KEY (totem_user_id) REFERENCES totem_users(id) ON DELETE SET NULL
--   [índices]
--     CREATE UNIQUE INDEX totem_devices_pkey ON public.totem_devices USING btree (id)
--     CREATE UNIQUE INDEX totem_devices_token_hash ON public.totem_devices USING btree (token_hash)
--     CREATE UNIQUE INDEX totem_devices_one_active_user ON public.totem_devices USING btree (totem_user_id) WHERE ((revoked_at IS NULL) AND (totem_user_id IS NOT NULL))
--     CREATE INDEX totem_devices_tenant ON public.totem_devices USING btree (tenant_id, revoked_at)
-- ----- public.totem_payment_attempts  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     order_id uuid NOT NULL
--     device_id uuid NOT NULL
--     provider text NOT NULL
--     status text NOT NULL DEFAULT 'awaiting'::text
--     amount numeric(10,2) NOT NULL
--     expires_at timestamp with time zone NOT NULL
--     approved_at timestamp with time zone
--     approved_by uuid
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     totem_payment_attempts_amount_check: CHECK ((amount >= (0)::numeric))
--     totem_payment_attempts_device_id_fkey: FOREIGN KEY (device_id) REFERENCES totem_devices(id)
--     totem_payment_attempts_order_id_fkey: FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
--     totem_payment_attempts_order_id_key: UNIQUE (order_id)
--     totem_payment_attempts_pkey: PRIMARY KEY (id)
--     totem_payment_attempts_provider_check: CHECK ((provider = ANY (ARRAY['manual'::text, 'mercadopago_point'::text, 'pagbank'::text, 'infinitepay'::text])))
--     totem_payment_attempts_status_check: CHECK ((status = ANY (ARRAY['awaiting'::text, 'approved'::text, 'expired'::text, 'cancelled'::text, 'declined'::text])))
--     totem_payment_attempts_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   [índices]
--     CREATE UNIQUE INDEX totem_payment_attempts_pkey ON public.totem_payment_attempts USING btree (id)
--     CREATE UNIQUE INDEX totem_payment_attempts_order_id_key ON public.totem_payment_attempts USING btree (order_id)
--     CREATE INDEX ix_totem_attempts_tenant_status ON public.totem_payment_attempts USING btree (tenant_id, status, expires_at)
--
-- === DEFINIÇÕES COMPLETAS (texto vivo do STAGING, exatamente como pg_get_functiondef devolve) ===

-- >>>>> _pdv_can_view_cash(uuid,uuid)  md5=6146a7ac5868c9a771cb52d461105434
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

-- >>>>> _pdv_cash_settings(uuid)  md5=0251910cbc857ac2d732a19f23638bf5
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

-- >>>>> _pdv_design_default()  md5=eb3d4a0a79744d63fb9347807630561a
CREATE OR REPLACE FUNCTION public._pdv_design_default()
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN RETURN $model${
  "layout": {
    "shell": "TOP_TABS",
    "order_side": "RIGHT",
    "catalog": "GRID",
    "categories": "TABS_TOP",
    "total": "ORDER_FOOTER",
    "fkeys": "BAR",
    "rest_panel": "LOGO",
    "density": "COMFORT",
    "grid_columns": 4
  },
  "shape": { "radius": 24, "tile": "CARD", "elevation": 1, "borders": true },
  "type": { "family": "inherit", "scale": 1, "total_size": 4.6, "numeric": "TABULAR" },
  "colors": {
    "mode": "DARK",
    "background": "#030916",
    "panel": "#0e1b30",
    "text": "#ffffff",
    "muted": "#c2cede",
    "primary": "#baf0dc",
    "primaryText": "#050e20",
    "danger": "#462d19",
    "dangerText": "#ffe0ac",
    "accent": "#34d399",
    "accentText": "#050e20",
    "card": "#ffffff",
    "cardText": "#102034",
    "price": "#036044",
    "status": "#cad6eb",
    "success": "#6ee7b7"
  },
  "motion": "SUBTLE",
  "brand": { "logo": null, "logo_dark": null, "name": "", "tagline": "" },
  "screensaver": {
    "content": "LOGO",
    "timeout_seconds": 30,
    "after_sale_seconds": 5,
    "sound": "MUTED",
    "volume": 50,
    "logo": { "show_name": true, "show_tagline": true, "motion": "FLOAT" },
    "images": { "image_seconds": 6, "shuffle": false, "show_logo_corner": true },
    "video": { "slide_id": null }
  }
}$model$::jsonb; END
$function$
;

-- >>>>> _pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d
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

-- >>>>> _pdv_e17_require(uuid,text)  md5=d31a91384a5faa578016fe45bc3f5059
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

-- >>>>> _pdv_is_manager(uuid)  md5=548b2df832b12baa339b2061b775ca1a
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

-- >>>>> _pdv_require_manager(uuid)  md5=a7a3a0e176b3536de9352b2a6b28280d
CREATE OR REPLACE FUNCTION public._pdv_require_manager(p_tenant uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT public._pdv_is_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente o dono ou o gerente gerencia caixas e aparelhos.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(p_tenant) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
END $function$
;

-- >>>>> _pdv_token_hash(text)  md5=81dae70bbadb771dc39405a762fa3bd6
CREATE OR REPLACE FUNCTION public._pdv_token_hash(p_token text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN p_token IS NOT NULL AND p_token ~ '^[0-9a-f]{64}$' THEN public._sha256_hex('pdv-device:' || p_token) END;
$function$
;

-- >>>>> _pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68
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

-- >>>>> _store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4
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

-- >>>>> _store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429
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

-- >>>>> _tenant_module_disable_blockers(uuid,text)  md5=a2007135af39a83d70165080727d5d63
CREATE OR REPLACE FUNCTION public._tenant_module_disable_blockers(p_tenant uuid, p_key text)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN p_key = 'dine_in' THEN COALESCE((
    SELECT array_agg(dt.label || ' (' || tb.status || ')' ORDER BY tb.opened_at)
    FROM public.dining_tabs tb
    JOIN public.dining_tables dt ON dt.id = tb.table_id AND dt.tenant_id = tb.tenant_id
    WHERE tb.tenant_id = p_tenant AND tb.status IN ('OPEN', 'BILL_REQUESTED', 'WAITER_AUTHORIZED', 'AWAITING_PAYMENT')
  ), ARRAY[]::text[]) ELSE ARRAY[]::text[] END
$function$
;

-- >>>>> _tenant_role_of_caller(uuid)  md5=6173fc14e5f85d500df411a6c811cbd6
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

-- >>>>> _totem_approve_payment(uuid,uuid)  md5=11a79e4ed7c60210ac9289072caaa545
CREATE OR REPLACE FUNCTION public._totem_approve_payment(p_order uuid, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE o public.orders%ROWTYPE; a public.totem_payment_attempts%ROWTYPE; v_code text;
BEGIN
 SELECT * INTO o FROM public.orders WHERE id=p_order FOR UPDATE;
 SELECT * INTO a FROM public.totem_payment_attempts WHERE order_id=p_order FOR UPDATE;
 IF o.id IS NULL OR a.id IS NULL OR o.tenant_id<>a.tenant_id OR o.totem_device_id<>a.device_id THEN
  RAISE EXCEPTION 'TOTEM_ORDER_NOT_FOUND' USING ERRCODE='42501';
 END IF;
 IF a.status='approved' AND o.payment_status='PAID' THEN
  SELECT pickup_code INTO v_code FROM public.pickup_arrivals WHERE order_id=p_order;
  RETURN jsonb_build_object('ok',true,'orderId',p_order,'pickupCode',v_code,'idempotent',true);
 END IF;
 IF a.status<>'awaiting' OR a.expires_at<=now() OR o.status='CANCELLED' OR o.payment_status<>'PENDING' THEN
  RAISE EXCEPTION 'TOTEM_PAYMENT_EXPIRED_OR_CANCELLED' USING ERRCODE='42501';
 END IF;
 PERFORM set_config('dc.totem_approve_order',p_order::text,true);
 UPDATE public.orders SET payment_status='PAID',status='CONFIRMED',awaiting_online_payment=false,updated_at=now() WHERE id=p_order;
 PERFORM set_config('dc.totem_approve_order','',true);
 UPDATE public.totem_payment_attempts SET status='approved',approved_at=now(),approved_by=p_actor,updated_at=now() WHERE id=a.id;
 SELECT pickup_code INTO v_code FROM public.pickup_arrivals WHERE order_id=p_order;
 IF v_code IS NULL THEN RAISE EXCEPTION 'TOTEM_PICKUP_CODE_MISSING'; END IF;
 INSERT INTO public.order_status_history(order_id,status,note,changed_by)
 VALUES(p_order,'CONFIRMED','Pagamento presencial aprovado','totem-payment');
 RETURN jsonb_build_object('ok',true,'orderId',p_order,'pickupCode',v_code,'idempotent',false);
END $function$
;

-- >>>>> assert_tenant_module_enabled(uuid,text)  md5=cfd7de684db52d26cd6a582512637807
CREATE OR REPLACE FUNCTION public.assert_tenant_module_enabled(p_tenant uuid, p_key text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  -- A tenant with no module rows yet (e.g. created after this migration and the
  -- preset call failed) keeps the legacy behavior: delivery, pickup, pos, printing on.
  IF NOT EXISTS (SELECT 1 FROM public.tenant_modules tm WHERE tm.tenant_id = p_tenant) THEN
    IF p_key IN ('delivery', 'pickup', 'pos', 'printing') THEN
      RETURN;
    END IF;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant AND tm.module_key = p_key AND tm.enabled
  ) THEN
    RAISE EXCEPTION 'MODULE_DISABLED: Este recurso está desativado para este estabelecimento.';
  END IF;
END;
$function$
;

-- >>>>> confirm_manual_totem_payment(uuid,text)  md5=f54cea82f1068ff7f8eb8c0a9632c647
CREATE OR REPLACE FUNCTION public.confirm_manual_totem_payment(p_order_id uuid, p_terminal text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tenant uuid;v_role text;v_result jsonb;v_provider text;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 SELECT tenant_id,provider INTO v_tenant,v_provider FROM public.totem_payment_attempts WHERE order_id=p_order_id;
 IF v_tenant IS NULL OR v_provider<>'manual' THEN RAISE EXCEPTION 'TOTEM_ORDER_NOT_FOUND' USING ERRCODE='42501'; END IF;
 v_role:=public._tenant_role_of_caller(v_tenant);
 IF v_role NOT IN ('OWNER','MANAGER','CASHIER') OR v_role IS NULL THEN
  RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501';
 END IF;
 v_result:=public._totem_approve_payment(p_order_id,auth.uid());
 IF NOT (v_result->>'idempotent')::boolean THEN
 PERFORM public.log_audit_event('TOTEM_MANUAL_PAYMENT','orders',
   'Confirmação presencial no PDV' || CASE WHEN nullif(btrim(coalesce(p_terminal,'')),'') IS NOT NULL THEN ' - terminal: ' || left(public._sha256_hex(p_terminal),16) ELSE '' END,p_order_id::text,'PENDING','PAID',v_tenant);
 END IF;
 RETURN v_result;
END $function$
;

-- >>>>> get_fiscal_pos_state(uuid)  md5=769dfaf4544408f1841934072c383c9c
CREATE OR REPLACE FUNCTION public.get_fiscal_pos_state(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_role text; s public.tenant_fiscal_settings; v_module boolean;
BEGIN
 v_role := public._fiscal_role(p_tenant);
 IF auth.uid() IS NULL OR v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','CASHIER') THEN
  RAISE EXCEPTION 'FISCAL_FORBIDDEN' USING ERRCODE = '42501';
 END IF;
 SELECT EXISTS (SELECT 1 FROM public.tenant_modules m WHERE m.tenant_id = p_tenant AND m.module_key = 'nota_fiscal' AND m.enabled) INTO v_module;
 SELECT * INTO s FROM public.tenant_fiscal_settings WHERE tenant_id = p_tenant;
 RETURN jsonb_build_object(
  'module_enabled', v_module,
  'live', v_module AND COALESCE(s.live_enabled, false),
  'environment', COALESCE(s.environment, 'homologacao'),
  'ask_cpf', COALESCE(s.ask_cpf, 'always'),
  'auto_emit', COALESCE(s.auto_emit, true),
  'queued', (SELECT count(*) FROM public.order_fiscal_documents d WHERE d.tenant_id = p_tenant AND d.status = 'queued'));
END $function$
;

-- >>>>> get_pdv_design_admin(uuid)  md5=398f6f7cbe501a036f724831347c65e3
CREATE OR REPLACE FUNCTION public.get_pdv_design_admin(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant;
 RETURN jsonb_build_object('version',coalesce(r.version,0),'draft',r.draft,'published',coalesce(r.published,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb));
END
$function$
;

-- >>>>> get_pdv_design(uuid)  md5=613329f3cfb83f57fb88ae2f1d42797f
CREATE OR REPLACE FUNCTION public.get_pdv_design(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,true);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant;
 RETURN jsonb_build_object('version',coalesce(r.version,0),'design',coalesce(r.published,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb));
END
$function$
;

-- >>>>> get_public_modules(uuid)  md5=10c4f3fdccab8835c8305798c91e380e
CREATE OR REPLACE FUNCTION public.get_public_modules(p_tenant_id uuid)
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT tm.module_key
  FROM public.tenant_modules tm
  JOIN public.tenants t ON t.id = tm.tenant_id
  WHERE tm.tenant_id = p_tenant_id
    AND tm.enabled
    AND t.status = 'ACTIVE'
  UNION
  SELECT legacy.module_key
  FROM unnest(ARRAY['delivery', 'pickup', 'pos', 'printing']::text[]) AS legacy(module_key)
  WHERE NOT EXISTS (SELECT 1 FROM public.tenant_modules tm2 WHERE tm2.tenant_id = p_tenant_id)
  ORDER BY 1;
$function$
;

-- >>>>> has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$
;

-- >>>>> list_pending_totem_payments(uuid)  md5=c562cc79faa6516ab52ddd8ae6fea59e
CREATE OR REPLACE FUNCTION public.list_pending_totem_payments(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_role text;v_result jsonb;
BEGIN
 v_role:=public._tenant_role_of_caller(p_tenant);
 IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','OPERATOR','CASHIER') THEN
  RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('orderId',o.id,'total',o.total_amount,
  'createdAt',a.created_at,'expiresAt',a.expires_at,'status',a.status,
  'autoPrintStore',coalesce((SELECT s.auto_print_store FROM public.totem_payment_settings s WHERE s.tenant_id=p_tenant),false))
  ORDER BY a.created_at DESC),'[]'::jsonb) INTO v_result
 FROM public.totem_payment_attempts a JOIN public.orders o ON o.id=a.order_id AND o.tenant_id=a.tenant_id
 WHERE a.tenant_id=p_tenant AND a.provider='manual' AND a.status='awaiting'
 AND a.expires_at>now() AND o.payment_status='PENDING' AND o.status='PENDING';
 RETURN v_result;
END $function$
;

-- >>>>> list_store_role_permissions(uuid)  md5=0a879e75324765252d4b6f8e12f0fd8d
CREATE OR REPLACE FUNCTION public.list_store_role_permissions(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NOT public.has_store_permission(p_tenant,'manage_team') THEN RAISE EXCEPTION 'FORBIDDEN: sem acesso à equipe.' USING ERRCODE='42501'; END IF;
 RETURN (SELECT jsonb_agg(jsonb_build_object('role',r,'permission',p,'enabled',r='OWNER' OR (p NOT IN('view_finances','manage_subscription') AND (r<>'KITCHEN' OR p='manage_kitchen') AND (r<>'WAITER' OR p IN('waiter','manage_tables')) AND (r<>'DRIVER' OR p IN('view_assigned_orders','deliver_orders')) AND COALESCE(s.enabled,p=ANY(public._store_role_defaults(r))))) ORDER BY r,p)
 FROM unnest(ARRAY['OWNER','MANAGER','CASHIER','KITCHEN','WAITER','OPERATOR','DELIVERY_MANAGER','DRIVER']) r
 CROSS JOIN unnest(public._store_role_defaults('OWNER')) p
 LEFT JOIN public.store_role_permissions s ON s.tenant_id=p_tenant AND s.role=r AND s.permission=p);
END; $function$
;

-- >>>>> log_audit_event(character varying,character varying,text,character varying,text,text,uuid)  md5=2e2a59581b7fcf1d2c08787d96eb4489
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

-- >>>>> pdv_cash_access(uuid)  md5=fb1931bb2cebc57978d5f2d7913856ec
CREATE OR REPLACE FUNCTION public.pdv_cash_access(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
SELECT jsonb_build_object(
 'view',public._pdv_v2_enabled(p_tenant) AND public._store_user_permission(auth.uid(),p_tenant,'pdv_view_other_registers'),
 'reconcile',public._pdv_v2_enabled(p_tenant) AND public._store_user_permission(auth.uid(),p_tenant,'pdv_reconcile'))
$function$
;

-- >>>>> pdv_create_pairing_code(uuid,text,uuid,text)  md5=a3b354de8b267f324dbc1c5c727095fb
CREATE OR REPLACE FUNCTION public.pdv_create_pairing_code(p_tenant uuid, p_kind text, p_register uuid DEFAULT NULL::uuid, p_device_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_code text; v_exp timestamptz := now() + interval '10 minutes'; v_name text := NULLIF(btrim(COALESCE(p_device_name, '')), '');
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  IF COALESCE(p_kind, '') NOT IN ('POS','CUSTOMER_DISPLAY') THEN
    RAISE EXCEPTION 'INVALID_INPUT: tipo de aparelho inválido.' USING ERRCODE = '22023';
  END IF;
  IF v_name IS NOT NULL AND length(v_name) > 40 THEN
    RAISE EXCEPTION 'INVALID_INPUT: nome do aparelho com até 40 caracteres.' USING ERRCODE = '22023';
  END IF;
  IF p_register IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pdv_registers WHERE id = p_register AND tenant_id = p_tenant AND active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public._rate_limit_hit('pdv_code', auth.uid()::text, p_tenant, 20, 600) THEN
    RAISE EXCEPTION 'RATE_LIMITED: muitos códigos gerados; aguarde alguns minutos.' USING ERRCODE = 'P0429';
  END IF;
  IF (SELECT count(*) FROM public.pdv_pairing_codes WHERE tenant_id = p_tenant AND used_at IS NULL AND expires_at > now()) >= 5 THEN
    RAISE EXCEPTION 'TOO_MANY_CODES: já existem 5 códigos válidos; use um deles ou aguarde expirar.' USING ERRCODE = 'P0429';
  END IF;
  LOOP
    v_code := public._pdv_new_code();
    BEGIN
      INSERT INTO public.pdv_pairing_codes(tenant_id, code_hash, kind, register_id, device_name, created_by, expires_at)
      VALUES (p_tenant, public._sha256_hex('pdv-code:' || v_code), p_kind, p_register, v_name, auth.uid(), v_exp);
      EXIT;
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
  END LOOP;
  RETURN jsonb_build_object('code', v_code, 'expires_at', v_exp, 'kind', p_kind);
END $function$
;

-- >>>>> pdv_device_context(text)  md5=671f7e71dd6e99d21e39c81ef7acf7c3
CREATE OR REPLACE FUNCTION public.pdv_device_context(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices; v_t record; v_r record;
BEGIN
  d := public._pdv_device_by_token(p_token);
  IF d.id IS NULL THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(d.tenant_id) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
  UPDATE public.pdv_devices SET last_seen_at = now() WHERE id = d.id AND (last_seen_at IS NULL OR last_seen_at < now() - interval '60 seconds');
  SELECT t.id, t.name, t.slug, th.logo_url INTO v_t
  FROM public.tenants t LEFT JOIN public.tenant_themes th ON th.tenant_id = t.id WHERE t.id = d.tenant_id;
  SELECT id, number, name, scale_enabled, scale_protocol, scale_baud, customer_display_enabled INTO v_r
  FROM public.pdv_registers WHERE id = d.register_id AND active;
  RETURN jsonb_build_object('device_id', d.id, 'kind', d.kind, 'device_name', d.name,
    'tenant_id', v_t.id, 'store_name', v_t.name, 'slug', v_t.slug, 'logo_url', v_t.logo_url,
    'register', CASE WHEN v_r.id IS NULL THEN NULL ELSE jsonb_build_object('id', v_r.id, 'number', v_r.number, 'name', v_r.name,
      'scale_enabled', v_r.scale_enabled, 'scale_protocol', v_r.scale_protocol, 'scale_baud', v_r.scale_baud,
      'customer_display_enabled', v_r.customer_display_enabled) END);
END $function$
;

-- >>>>> pdv_get_cash_settings(uuid)  md5=27682e976557412281abfdb8b2a3026a
CREATE OR REPLACE FUNCTION public.pdv_get_cash_settings(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 RETURN public._pdv_cash_settings(p_tenant);
END
$function$
;

-- >>>>> pdv_get_scale_settings(uuid)  md5=96b28cb5a40db38e64b597d98b64aa06
CREATE OR REPLACE FUNCTION public.pdv_get_scale_settings(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 t uuid;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 t := p_tenant;
 RETURN coalesce((SELECT to_jsonb(s) FROM public.pdv_scale_settings s WHERE tenant_id=t),
   jsonb_build_object('enabled',false,'prefix','2','plu_digits',5,'value_kind','WEIGHT','value_digits',6));
END $function$
;

-- >>>>> pdv_list_cash_sessions(uuid,text,integer)  md5=80287925863ec5ff3cb2fdc37f89aea0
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

-- >>>>> pdv_list_devices(uuid)  md5=9e12ffdb5d213e809b2516c2d24abaeb
CREATE OR REPLACE FUNCTION public.pdv_list_devices(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  RETURN jsonb_build_object(
    'devices', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', d.id, 'kind', d.kind, 'name', d.name, 'register_id', d.register_id,
        'register_name', r.name, 'register_number', r.number, 'created_at', d.created_at,
        'last_seen_at', d.last_seen_at, 'revoked_at', d.revoked_at)
      ORDER BY (d.revoked_at IS NULL) DESC, d.created_at DESC)
      FROM public.pdv_devices d LEFT JOIN public.pdv_registers r ON r.id = d.register_id
      WHERE d.tenant_id = p_tenant), '[]'::jsonb),
    'pending_codes', (SELECT count(*) FROM public.pdv_pairing_codes c WHERE c.tenant_id = p_tenant AND c.used_at IS NULL AND c.expires_at > now()));
END $function$
;

-- >>>>> pdv_list_registers(uuid)  md5=60d3beb70be5d2794ad8970da52b4fd6
CREATE OR REPLACE FUNCTION public.pdv_list_registers(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'id', r.id, 'number', r.number, 'name', r.name, 'active', r.active,
      'scale_enabled', r.scale_enabled, 'scale_protocol', r.scale_protocol, 'scale_baud', r.scale_baud,
      'customer_display_enabled', r.customer_display_enabled, 'created_at', r.created_at,
      'devices', (SELECT count(*) FROM public.pdv_devices d WHERE d.register_id = r.id AND d.revoked_at IS NULL))
    ORDER BY r.active DESC, r.number)
    FROM public.pdv_registers r WHERE r.tenant_id = p_tenant), '[]'::jsonb);
END $function$
;

-- >>>>> pdv_live_registers(uuid)  md5=18759b287e140f9b8c97062d0270c5cc
CREATE OR REPLACE FUNCTION public.pdv_live_registers(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 RETURN (SELECT coalesce(jsonb_agg(public._pdv_e17_card(s) ORDER BY opened_at),'[]')
 FROM public.pdv_cash_sessions s WHERE tenant_id=p_tenant AND status='OPEN');
END
$function$
;

-- >>>>> pdv_my_cash_session(text)  md5=62ef9d2ee6e0738c6f1c47cc98a85b71
CREATE OR REPLACE FUNCTION public.pdv_my_cash_session(p_device_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices; v_uid uuid := auth.uid(); v_id uuid; v_busy uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED: entre com seu usuário.' USING ERRCODE = '28000'; END IF;
  d := public._pdv_device_by_token(p_device_token);
  IF d.id IS NULL OR d.kind <> 'POS' THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = v_uid AND tu.tenant_id = d.tenant_id AND tu.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'FORBIDDEN: seu usuário não faz parte desta loja.' USING ERRCODE = '42501';
  END IF;
  SELECT s.id INTO v_id FROM public.pdv_cash_sessions s WHERE s.tenant_id = d.tenant_id AND s.operator_id = v_uid AND s.status = 'OPEN';
  IF d.register_id IS NOT NULL THEN
    SELECT s.operator_id INTO v_busy FROM public.pdv_cash_sessions s WHERE s.register_id = d.register_id AND s.status = 'OPEN' AND s.operator_id <> v_uid;
  END IF;
  RETURN jsonb_build_object(
    'session', CASE WHEN v_id IS NULL THEN NULL ELSE public._pdv_cash_session_json(v_id) END,
    'can_open', public._store_user_permission(v_uid, d.tenant_id, 'manage_cashier'),
    'register_busy_by', CASE WHEN v_busy IS NULL THEN NULL ELSE public._pdv_operator_name(d.tenant_id, v_busy) END,
    -- Aparelho sem caixa fixo: caixas ativos para escolher (só número, nome e se está ocupado).
    'registers', CASE WHEN d.register_id IS NOT NULL THEN NULL ELSE COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', r.id, 'number', r.number, 'name', r.name,
        'busy', EXISTS (SELECT 1 FROM public.pdv_cash_sessions s WHERE s.register_id = r.id AND s.status = 'OPEN')) ORDER BY r.number)
      FROM public.pdv_registers r WHERE r.tenant_id = d.tenant_id AND r.active), '[]'::jsonb) END);
END $function$
;

-- >>>>> pdv_open_cash_session(text,numeric,uuid)  md5=fa1449b335821357bca66245100439a5
CREATE OR REPLACE FUNCTION public.pdv_open_cash_session(p_device_token text, p_opening_float numeric, p_register uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  d public.pdv_devices; v_uid uuid := auth.uid(); v_reg uuid; v_float numeric(12,2); v_id uuid; v_other record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED: entre com seu usuário para abrir o caixa.' USING ERRCODE = '28000'; END IF;
  d := public._pdv_device_by_token(p_device_token);
  IF d.id IS NULL OR d.kind <> 'POS' THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(d.tenant_id) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
  IF NOT public._store_user_permission(v_uid, d.tenant_id, 'manage_cashier')
     OR EXISTS (SELECT 1 FROM public.staff_profiles sp WHERE sp.tenant_id = d.tenant_id AND sp.user_id = v_uid AND NOT sp.active) THEN
    RAISE EXCEPTION 'FORBIDDEN: seu usuário não pode abrir caixa nesta loja.' USING ERRCODE = '42501';
  END IF;
  IF d.register_id IS NOT NULL AND p_register IS NOT NULL AND p_register <> d.register_id THEN
    RAISE EXCEPTION 'REGISTER_MISMATCH: este aparelho está ligado a outro caixa.' USING ERRCODE = '22023';
  END IF;
  v_reg := COALESCE(d.register_id, p_register);
  IF v_reg IS NULL THEN RAISE EXCEPTION 'REGISTER_REQUIRED: escolha o caixa.' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pdv_registers r WHERE r.id = v_reg AND r.tenant_id = d.tenant_id AND r.active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  IF p_opening_float IS NULL OR p_opening_float < 0 OR p_opening_float > 100000 OR p_opening_float <> round(p_opening_float, 2) THEN
    RAISE EXCEPTION 'INVALID_INPUT: fundo de troco entre R$ 0,00 e R$ 100.000,00.' USING ERRCODE = '22023';
  END IF;
  v_float := p_opening_float;
  -- Mensagens claras antes da garantia final (índices únicos parciais, que também cobrem a corrida).
  SELECT s.id, r.number, r.name INTO v_other FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id = s.register_id
  WHERE s.tenant_id = d.tenant_id AND s.operator_id = v_uid AND s.status = 'OPEN';
  IF v_other.id IS NOT NULL THEN
    RAISE EXCEPTION 'CASH_SESSION_ALREADY_OPEN: você já tem o caixa % (%) aberto. Feche-o antes de abrir outro.', v_other.number, v_other.name USING ERRCODE = 'P0409';
  END IF;
  SELECT s.id, s.operator_id INTO v_other FROM public.pdv_cash_sessions s WHERE s.register_id = v_reg AND s.status = 'OPEN';
  IF v_other.id IS NOT NULL THEN
    RAISE EXCEPTION 'REGISTER_BUSY: este caixa já está aberto por %.', public._pdv_operator_name(d.tenant_id, v_other.operator_id) USING ERRCODE = 'P0409';
  END IF;
  BEGIN
    INSERT INTO public.pdv_cash_sessions(tenant_id, register_id, device_id, operator_id, opening_float)
    VALUES (d.tenant_id, v_reg, d.id, v_uid, v_float) RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'CASH_SESSION_ALREADY_OPEN: já existe um caixa aberto para você ou para este caixa.' USING ERRCODE = 'P0409';
  END;
  INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, method, amount, reason, created_by)
  VALUES (d.tenant_id, v_id, 'OPENING', 'CASH', v_float, 'Fundo de troco', v_uid);
  UPDATE public.pdv_devices SET last_seen_at = now() WHERE id = d.id;
  RETURN public._pdv_cash_session_json(v_id);
END $function$
;

-- >>>>> pdv_redeem_pairing_code(text,text,text)  md5=a28dc5b7879e6969dc94e6cbd537538a
CREATE OR REPLACE FUNCTION public.pdv_redeem_pairing_code(p_code text, p_device_name text DEFAULT NULL::text, p_user_agent text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_code text := upper(regexp_replace(COALESCE(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  v_c public.pdv_pairing_codes; v_token text; v_dev uuid; v_t record;
BEGIN
  -- Sem RAISE daqui em diante nos caminhos de erro: o RAISE desfaria o contador de tentativas.
  IF NOT public._rate_limit_hit('pdv_redeem', public._pdv_client_ip_hash(), NULL, 10, 600) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED', 'message', 'Muitas tentativas. Aguarde alguns minutos e tente de novo.');
  END IF;
  IF length(v_code) <> 8 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAIRING_CODE_INVALID', 'message', 'Código inválido ou expirado. Gere um novo no painel.');
  END IF;
  SELECT * INTO v_c FROM public.pdv_pairing_codes WHERE code_hash = public._sha256_hex('pdv-code:' || v_code) FOR UPDATE;
  IF NOT FOUND OR v_c.used_at IS NOT NULL OR v_c.expires_at <= now() OR NOT public._pdv_v2_enabled(v_c.tenant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAIRING_CODE_INVALID', 'message', 'Código inválido ou expirado. Gere um novo no painel.');
  END IF;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO public.pdv_devices(tenant_id, register_id, kind, name, token_hash, user_agent, created_by, last_seen_at)
  VALUES (v_c.tenant_id,
          CASE WHEN EXISTS (SELECT 1 FROM public.pdv_registers r WHERE r.id = v_c.register_id AND r.active) THEN v_c.register_id END,
          v_c.kind,
          left(COALESCE(NULLIF(btrim(p_device_name), ''), v_c.device_name, CASE v_c.kind WHEN 'POS' THEN 'PDV' ELSE 'Tela do cliente' END), 40),
          public._pdv_token_hash(v_token), left(p_user_agent, 200), v_c.created_by, now())
  RETURNING id INTO v_dev;
  UPDATE public.pdv_pairing_codes SET used_at = now(), used_by_device = v_dev WHERE id = v_c.id;
  SELECT id, name, slug INTO v_t FROM public.tenants WHERE id = v_c.tenant_id;
  RETURN jsonb_build_object('ok', true, 'device_token', v_token, 'device_id', v_dev, 'kind', v_c.kind,
                            'tenant_id', v_t.id, 'store_name', v_t.name, 'slug', v_t.slug);
END $function$
;

-- >>>>> pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)  md5=db3c0fe072ff5ea2ed258ed4225b1dad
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

-- >>>>> process_pos_sale_atomic_v2(uuid,jsonb,text,text,text,uuid,text,uuid,text)  md5=56e6d88b9ff7bd135a3450ab88567771
CREATE OR REPLACE FUNCTION public.process_pos_sale_atomic_v2(p_tenant_id uuid, p_items jsonb, p_payment_method text, p_customer_name text DEFAULT NULL::text, p_customer_phone text DEFAULT NULL::text, p_customer_id uuid DEFAULT NULL::uuid, p_coupon_code text DEFAULT NULL::text, p_idempotency_key uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    RETURN public.process_pos_sale_atomic(
      p_tenant_id, p_items, p_payment_method, p_customer_name, p_customer_phone,
      p_customer_id, p_coupon_code, p_idempotency_key, p_notes
    );
END;
$function$
;

-- >>>>> process_pos_sale_atomic(uuid,jsonb,text,text,text,uuid,text,uuid,text)  md5=039b03f37f8bed5831b2ca77a131b8e6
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
;

-- >>>>> set_tenant_module(uuid,text,boolean,jsonb)  md5=4ed5b9dc02cdce981fdccfd4c0b6e73f
CREATE OR REPLACE FUNCTION public.set_tenant_module(p_tenant uuid, p_key text, p_enabled boolean, p_config jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_role text;
  v_previous_enabled boolean;
  v_previous_config jsonb;
  v_blockers text[];
  v_config jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Faça login para alterar os módulos.';
  END IF;

  SELECT tu.role_id INTO v_role
  FROM public.tenant_users tu
  WHERE tu.tenant_id = p_tenant
    AND tu.user_id = auth.uid()
    AND tu.status = 'ACTIVE';

  IF v_role IS DISTINCT FROM 'OWNER' THEN
    RAISE EXCEPTION 'MODULE_OWNER_REQUIRED: Apenas o proprietário pode alterar os módulos.';
  END IF;

  IF p_enabled IS NULL THEN
    RAISE EXCEPTION 'MODULE_INVALID: Informe se o módulo deve ficar ativado ou desativado.';
  END IF;

  IF p_key IS NULL OR p_key NOT IN (
    'delivery', 'pickup', 'addons', 'kds', 'dine_in', 'counter', 'service_fee',
    'printing', 'weight', 'barcode', 'substitution', 'variants', 'reserve_exchange',
    'scheduling', 'quotes', 'street_vendor', 'pos', 'loyalty', 'credit_tab', 'store_presentation', 'totem', 'nota_fiscal'
  ) THEN
    RAISE EXCEPTION 'MODULE_INVALID: Módulo inválido.';
  END IF;

  IF p_enabled AND p_key = 'service_fee' AND NOT EXISTS (
    SELECT 1 FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant AND tm.module_key IN ('dine_in', 'counter') AND tm.enabled
  ) THEN
    RAISE EXCEPTION 'MODULE_DEPENDENCY: Taxa de serviço precisa de Mesa ou Balcão.';
  END IF;

  IF p_enabled AND p_key = 'kds' AND NOT EXISTS (
    SELECT 1 FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant AND tm.module_key IN ('pickup', 'counter') AND tm.enabled
  ) THEN
    RAISE EXCEPTION 'MODULE_DEPENDENCY: Chamar no TV precisa de Retirada ou Balcão.';
  END IF;

  IF NOT p_enabled THEN
    v_blockers := public._tenant_module_disable_blockers(p_tenant, p_key);
    IF COALESCE(pg_catalog.cardinality(v_blockers), 0) > 0 THEN
      RAISE EXCEPTION 'MODULE_HAS_OPEN_ITEMS: Feche primeiro: %', pg_catalog.array_to_string(v_blockers, ', ');
    END IF;
  END IF;

  SELECT tm.enabled, tm.config
  INTO v_previous_enabled, v_previous_config
  FROM public.tenant_modules tm
  WHERE tm.tenant_id = p_tenant AND tm.module_key = p_key;

  v_config := CASE
    WHEN p_config IS NULL OR (p_config = '{}'::jsonb AND COALESCE(v_previous_config, '{}'::jsonb) <> '{}'::jsonb)
      THEN COALESCE(v_previous_config, '{}'::jsonb)
    ELSE p_config
  END;

  INSERT INTO public.tenant_modules (tenant_id, module_key, enabled, config, updated_by, updated_at)
  VALUES (p_tenant, p_key, p_enabled, v_config, auth.uid(), pg_catalog.now())
  ON CONFLICT (tenant_id, module_key) DO UPDATE
    SET enabled = EXCLUDED.enabled,
        config = EXCLUDED.config,
        updated_by = EXCLUDED.updated_by,
        updated_at = EXCLUDED.updated_at
    WHERE public.tenant_modules.enabled IS DISTINCT FROM EXCLUDED.enabled
       OR public.tenant_modules.config IS DISTINCT FROM EXCLUDED.config;

  IF v_previous_enabled IS DISTINCT FROM p_enabled OR v_previous_config IS DISTINCT FROM v_config THEN
    PERFORM public.log_audit_event(
      'TENANT_MODULE_UPDATED',
      'tenant_modules',
      pg_catalog.format('Módulo %s %s.', p_key, CASE WHEN p_enabled THEN 'ativado' ELSE 'desativado' END),
      p_key,
      pg_catalog.jsonb_build_object('enabled', COALESCE(v_previous_enabled, false), 'config', COALESCE(v_previous_config, '{}'::jsonb))::text,
      pg_catalog.jsonb_build_object('enabled', p_enabled, 'config', v_config)::text,
      p_tenant
    );
  END IF;
END;
$function$
;

-- >>>>> validate_coupon_pos(uuid,text,jsonb,uuid)  md5=80a5910fae2125fb28cd7b1c6d515a42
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
    SELECT COALESCE(CASE WHEN bool_or(r_quantity <> trunc(r_quantity)) FILTER (WHERE NOT r_is_promotional)
                         THEN sum(round(r_unit_price * r_quantity, 2)) FILTER (WHERE NOT r_is_promotional)
                         ELSE sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional) END, 0) INTO v_base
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
;

-- >>>>> validate_coupon(text,text,jsonb)  md5=6ea6e4710d5130ea9fc663c84fdc7647
CREATE OR REPLACE FUNCTION public.validate_coupon(p_tenant_slug text, p_code text, p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE reason text; message text; result jsonb; nested boolean:=coalesce(current_setting('dc.antibot_nested',true),'')='yes';
BEGIN
 IF NOT nested THEN
   reason:=private.antibot_guard('validate_coupon',coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'email',auth.uid()::text),'f');
   IF reason IS NOT NULL THEN
     message:=CASE WHEN reason='RATE_LIMITED' THEN 'Muitas tentativas em pouco tempo. Aguarde alguns minutos e tente novamente.' ELSE 'Não foi possível verificar a segurança. Tente novamente.' END;
     PERFORM set_config('response.status',CASE WHEN reason='RATE_LIMITED' THEN '429' ELSE '403' END,true);
     PERFORM set_config('response.headers',jsonb_build_array(jsonb_build_object('x-antibot-error-base64',translate(encode(convert_to(jsonb_build_object('code',reason,'message',message)::text,'UTF8'),'base64'),E'\n\r','')),jsonb_build_object('Access-Control-Expose-Headers','x-antibot-error-base64'))::text,true);
     RETURN jsonb_build_object('code',reason,'message',message);
   END IF;
 END IF;
 BEGIN
   PERFORM set_config('dc.antibot_nested','yes',true);
   result:=private.antibot_validate_coupon(p_tenant_slug, p_code, p_items);
   PERFORM set_config('dc.antibot_nested',CASE WHEN nested THEN 'yes' ELSE '' END,true);
   RETURN result;
 EXCEPTION WHEN OTHERS THEN
   IF nested THEN RAISE; END IF;
   reason:=SQLSTATE; message:=SQLERRM;
   PERFORM set_config('response.status','400',true);
   PERFORM set_config('response.headers',jsonb_build_array(jsonb_build_object('x-antibot-error-base64',translate(encode(convert_to(jsonb_build_object('code',reason,'message',message)::text,'UTF8'),'base64'),E'\n\r','')),jsonb_build_object('Access-Control-Expose-Headers','x-antibot-error-base64'))::text,true);
   RETURN jsonb_build_object('code',reason,'message',message);
 END;
END
$function$
;

-- >>>>> PRODUÇÃO: set_tenant_module(uuid,text,boolean,jsonb)  md5=9cc142d9953cd43c060b74b25a4818e5  (difere do staging só na lista de módulos)
CREATE OR REPLACE FUNCTION public.set_tenant_module(p_tenant uuid, p_key text, p_enabled boolean, p_config jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_role text;
  v_previous_enabled boolean;
  v_previous_config jsonb;
  v_blockers text[];
  v_config jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Faça login para alterar os módulos.';
  END IF;

  SELECT tu.role_id INTO v_role
  FROM public.tenant_users tu
  WHERE tu.tenant_id = p_tenant
    AND tu.user_id = auth.uid()
    AND tu.status = 'ACTIVE';

  IF v_role IS DISTINCT FROM 'OWNER' THEN
    RAISE EXCEPTION 'MODULE_OWNER_REQUIRED: Apenas o proprietário pode alterar os módulos.';
  END IF;

  IF p_enabled IS NULL THEN
    RAISE EXCEPTION 'MODULE_INVALID: Informe se o módulo deve ficar ativado ou desativado.';
  END IF;

  IF p_key IS NULL OR p_key NOT IN (
    'delivery', 'pickup', 'addons', 'kds', 'dine_in', 'counter', 'service_fee',
    'printing', 'weight', 'barcode', 'substitution', 'variants', 'reserve_exchange',
    'scheduling', 'quotes', 'street_vendor', 'pos', 'loyalty', 'credit_tab', 'store_presentation', 'totem'
  ) THEN
    RAISE EXCEPTION 'MODULE_INVALID: Módulo inválido.';
  END IF;

  IF p_enabled AND p_key = 'service_fee' AND NOT EXISTS (
    SELECT 1 FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant AND tm.module_key IN ('dine_in', 'counter') AND tm.enabled
  ) THEN
    RAISE EXCEPTION 'MODULE_DEPENDENCY: Taxa de serviço precisa de Mesa ou Balcão.';
  END IF;

  IF p_enabled AND p_key = 'kds' AND NOT EXISTS (
    SELECT 1 FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant AND tm.module_key IN ('pickup', 'counter') AND tm.enabled
  ) THEN
    RAISE EXCEPTION 'MODULE_DEPENDENCY: Chamar no TV precisa de Retirada ou Balcão.';
  END IF;

  IF NOT p_enabled THEN
    v_blockers := public._tenant_module_disable_blockers(p_tenant, p_key);
    IF COALESCE(pg_catalog.cardinality(v_blockers), 0) > 0 THEN
      RAISE EXCEPTION 'MODULE_HAS_OPEN_ITEMS: Feche primeiro: %', pg_catalog.array_to_string(v_blockers, ', ');
    END IF;
  END IF;

  SELECT tm.enabled, tm.config
  INTO v_previous_enabled, v_previous_config
  FROM public.tenant_modules tm
  WHERE tm.tenant_id = p_tenant AND tm.module_key = p_key;

  v_config := CASE
    WHEN p_config IS NULL OR (p_config = '{}'::jsonb AND COALESCE(v_previous_config, '{}'::jsonb) <> '{}'::jsonb)
      THEN COALESCE(v_previous_config, '{}'::jsonb)
    ELSE p_config
  END;

  INSERT INTO public.tenant_modules (tenant_id, module_key, enabled, config, updated_by, updated_at)
  VALUES (p_tenant, p_key, p_enabled, v_config, auth.uid(), pg_catalog.now())
  ON CONFLICT (tenant_id, module_key) DO UPDATE
    SET enabled = EXCLUDED.enabled,
        config = EXCLUDED.config,
        updated_by = EXCLUDED.updated_by,
        updated_at = EXCLUDED.updated_at
    WHERE public.tenant_modules.enabled IS DISTINCT FROM EXCLUDED.enabled
       OR public.tenant_modules.config IS DISTINCT FROM EXCLUDED.config;

  IF v_previous_enabled IS DISTINCT FROM p_enabled OR v_previous_config IS DISTINCT FROM v_config THEN
    PERFORM public.log_audit_event(
      'TENANT_MODULE_UPDATED',
      'tenant_modules',
      pg_catalog.format('Módulo %s %s.', p_key, CASE WHEN p_enabled THEN 'ativado' ELSE 'desativado' END),
      p_key,
      pg_catalog.jsonb_build_object('enabled', COALESCE(v_previous_enabled, false), 'config', COALESCE(v_previous_config, '{}'::jsonb))::text,
      pg_catalog.jsonb_build_object('enabled', p_enabled, 'config', v_config)::text,
      p_tenant
    );
  END IF;
END;
$function$
;

-- FIM (42 funções do staging + 1 variante de produção; 14 tabelas).
