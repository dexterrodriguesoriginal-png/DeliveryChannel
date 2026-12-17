-- E30b (preparo do PDV novo em loja liberada pela plataforma antes de ligar): definições vivas lidas do STAGING (xpplivujnumamospioto) e da PRODUÇÃO (qjmhlbipmwobnuctzpft) em 16/12/2026.
-- PRODUÇÃO está em E28 (main 54e4095, tag pdve628, última migração 20261223000100). E29 (20261224000100), E24 (20261225000100), E30 (20261226000100) e E31 (20261227000100) existem SÓ no staging.
-- Ordem do próximo pacote em produção: E29 -> E24 -> E30 -> E31 -> E30b. A migração da E30b deve ser 20261228000100 e ter como precondição private.pdv_e31_restore E private.pdv_v2_allowlist.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=MESMO = md5 normalizado e ACL iguais; prod=AUSENTE = ainda não existe em produção (chega com E30).
-- CRLF: em PRODUÇÃO _rate_limit_hit(text,text,uuid,integer,integer) e _tenant_role_of_caller(uuid) têm \r no texto vivo (staging não). A E30b só CHAMA essas funções. Toda guarda md5 normaliza com replace(def,E'\r',''); todo rollback restaura o texto ORIGINAL exato salvo antes do patch; PGlite prova LF e CRLF.
-- set_tenant_module: staging = versão já corrigida pela E30 (md5 525107123dd7315992f804c47d908b1d); produção = original (md5 9cc142d9953cd43c060b74b25a4818e5), a E30 corrige no publish. A E30b NÃO altera set_tenant_module.
-- Tabelas: iguais, exceto private.pdv_v2_allowlist (só staging, vem da E30), ACL de service_role em audit_logs/tenant_modules e CHECK de module_key (nota_fiscal só no staging) — irrelevante para a E30b.
--
-- === MAPA DO BLOQUEIO HOJE (quem recusa com PDV_V2_DISABLED antes de o pdv_v2 estar ligado) ===
--   PREPARO (a E30b deve liberar para loja da lista private.pdv_v2_allowlist com módulo pos ligado):
--     _pdv_require_manager(uuid)  -> usado SÓ por pdv_create_pairing_code, pdv_list_devices, pdv_list_registers, pdv_save_register, pdv_set_device_register (caixas e aparelhos).
--     pdv_redeem_pairing_code(text,text,text)  -> anon; testa _pdv_v2_enabled direto (devolve PAIRING_CODE_INVALID sem RAISE, para não desfazer o contador de tentativas).
--     _pdv_e17_require(uuid,text)  -> COMPARTILHADA: preparo (pdv_get_cash_settings, pdv_save_cash_settings, pdv_get_scale_settings, pdv_save_scale_settings) E operação/relatório (pdv_cash_history, pdv_cash_session_detail, pdv_live_registers, reconcile_cash_session). NÃO afrouxar a função compartilhada; trocar a chamada só nas 4 de preparo.
--     _pdv_design_require(uuid,boolean)  -> parâmetro selling: false = painel de aparência (get_pdv_design_admin, save/publish/discard draft, mídia do protetor); true = leitura pelo PDV que vende (get_pdv_design, get_pdv_screensaver). Só o caminho selling=false pode virar preparo.
--   OPERAÇÃO (continua exigindo pdv_v2 ligado): pdv_device_context (anon, boot do /pdv), pdv_open_cash_session, _pdv_cash_lock e todas as RPCs do aparelho, pos_sale_v3, pdv_display_poll, pdv_pix_ready, pdv_cash_access, private.pdv_own_return_session.
--   SEM BLOQUEIO: pdv_revoke_device (só _pdv_is_manager); permissões de operador (list_store_role_permissions/set_store_role_permission) não dependem do pdv_v2 no banco — no FRONT a tela de Equipe, Caixas e aparelhos, Aparência e Regras do caixa estão escondidas por usePdvV2 (src/pages/establishment/TeamPage.tsx, src/components/establishment/pdv/PdvRegistersSection.tsx, src/pdv/appearance/access.ts, CashAdmin).
-- LISTA: private.pdv_v2_allowlist (E30) — só o dono do banco escreve; nenhum papel de API tem USAGE no schema private. Tirar uma loja da lista hoje NÃO desliga o pdv_v2 dela.
-- NUNCA usar _store_tool_enabled(t,'pos'). Fuso do banco: UTC; datas para a tela em America/Sao_Paulo.
--
-- === DADOS REAIS ===
-- staging: {"allowlist":["stg-adega-a"],"pdv_v2":["stg-adega-a"],"registers":2,"devices_active":1,"open_sessions":2,"last_migration":"20261227000100"}
-- produção: {"allowlist":"AUSENTE (E30 não publicada)","pdv_v2":["mercado-teste-dc"],"registers":0,"devices_active":0,"open_sessions":0,"last_migration":"20261223000100"}
--
-- === FUNÇÕES (46) ===
-- _pdv_cash_lock(text,text)  md5=b43842ce18792bfbfe3a5c78bb8b3eee  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_cash_settings(uuid)  md5=0251910cbc857ac2d732a19f23638bf5  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_client_ip_hash()  md5=d7b7c03d1c62767c51cc4228403b0b88  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_design_require(uuid,boolean)  md5=e9c30d19355f4984c1ee8cc9ef79b5bf  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_e17_require(uuid,text)  md5=d31a91384a5faa578016fe45bc3f5059  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_is_manager(uuid)  md5=548b2df832b12baa339b2061b775ca1a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_require_manager(uuid)  md5=a7a3a0e176b3536de9352b2a6b28280d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_token_hash(text)  md5=81dae70bbadb771dc39405a762fa3bd6  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _rate_limit_hit(text,text,uuid,integer,integer)  md5=8fa760466f555cd9b9f59bcbaac7cf26  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres}
-- _store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- _tenant_role_of_caller(uuid)  md5=6173fc14e5f85d500df411a6c811cbd6  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres}
-- delete_pdv_screensaver_media(uuid,uuid)  md5=128215b35bf677f6a7ee000e4eb3b9b3  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- discard_pdv_design_draft(uuid)  md5=4678e2af984b94749419f9b9323e6874  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_design_admin(uuid)  md5=398f6f7cbe501a036f724831347c65e3  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_design(uuid)  md5=613329f3cfb83f57fb88ae2f1d42797f  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_screensaver(uuid)  md5=15f758e6f57a2f8548bac5c3fa348ce1  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- list_pdv_screensaver_media_admin(uuid)  md5=c9fd5740a1abd49383ead77035bdede4  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- list_store_role_permissions(uuid)  md5=0a879e75324765252d4b6f8e12f0fd8d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- log_audit_event(character varying,character varying,text,character varying,text,text,uuid)  md5=2e2a59581b7fcf1d2c08787d96eb4489  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- pdv_cash_access(uuid)  md5=fb1931bb2cebc57978d5f2d7913856ec  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_create_pairing_code(uuid,text,uuid,text)  md5=a3b354de8b267f324dbc1c5c727095fb  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_device_context(text)  md5=671f7e71dd6e99d21e39c81ef7acf7c3  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- pdv_get_cash_settings(uuid)  md5=27682e976557412281abfdb8b2a3026a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_get_scale_settings(uuid)  md5=96b28cb5a40db38e64b597d98b64aa06  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_list_devices(uuid)  md5=9e12ffdb5d213e809b2516c2d24abaeb  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_list_registers(uuid)  md5=60d3beb70be5d2794ad8970da52b4fd6  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_migration_checklist(uuid)  md5=a1f5a3530f314b9b0d36c1384da4e521  crlf=false  prod=AUSENTE  crlf_prod=-  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_open_cash_session(text,numeric,uuid)  md5=fa1449b335821357bca66245100439a5  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_redeem_pairing_code(text,text,text)  md5=a28dc5b7879e6969dc94e6cbd537538a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- pdv_revoke_device(uuid)  md5=e17f303fb011a22845e96917cf7c1733  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_save_cash_settings(uuid,jsonb)  md5=40dcfc89feab6f4b051714f0736d9e8a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean)  md5=47dacc4928c9331a285de67085f94cac  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_save_scale_settings(uuid,jsonb)  md5=8f85dd795ad41311b43320816d6a69ce  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_set_device_register(uuid,uuid)  md5=d401956e5789d520b77ab560c71d6ab6  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_set_v2(uuid,boolean)  md5=a98ad6a09b3501076861c5a064746396  crlf=false  prod=AUSENTE  crlf_prod=-  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- private._pdv_v2_allowlisted(uuid)  md5=8145df2b98b44e2e4c5d936f4c030533  crlf=false  prod=AUSENTE  crlf_prod=-  secdef=true  acl={postgres=X/postgres}
-- publish_pdv_design(uuid,integer)  md5=57c9b56b83e75b8cbb355eef3f0e001f  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- reorder_pdv_screensaver_media(uuid,uuid[])  md5=9bc7d11879252db683386a937b7f4967  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- save_pdv_design_draft(uuid,jsonb)  md5=1d1baf5ba43f3116c68329ed6cfbd645  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- set_store_role_permission(uuid,text,text,boolean)  md5=646e6ddc884b00024496dd920a0aecfc  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- set_tenant_module(uuid,text,boolean,jsonb)  md5=525107123dd7315992f804c47d908b1d  crlf=false  prod=DIFERENTE  md5_prod=9cc142d9953cd43c060b74b25a4818e5  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- upsert_pdv_screensaver_media(uuid,uuid,uuid,integer,boolean,timestamp with time zone,timestamp with time zone,text)  md5=fafb03c2327cc02490c6d2c0368bd22a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
--
-- === TABELAS (staging) ===
-- ----- private.pdv_v2_allowlist  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     tenant_id uuid NOT NULL
--     allowed_at timestamp with time zone NOT NULL DEFAULT now()
--     note text
--   [constraints]
--     pdv_v2_allowlist_pkey: PRIMARY KEY (tenant_id)
--     pdv_v2_allowlist_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   [índices]
--     CREATE UNIQUE INDEX pdv_v2_allowlist_pkey ON private.pdv_v2_allowlist USING btree (tenant_id)
-- ----- public.audit_logs  rls=true  acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,anon=r/postgres,authenticated=r/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     user_id character varying(64) NOT NULL
--     user_name character varying(255) NOT NULL
--     user_role character varying(32) NOT NULL
--     tenant_id uuid
--     tenant_name character varying(255)
--     action character varying(64) NOT NULL
--     resource character varying(64) NOT NULL
--     resource_id character varying(64)
--     details text NOT NULL
--     previous_value text
--     new_value text
--     ip_address character varying(64)
--     is_ceo_support boolean NOT NULL DEFAULT false
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     audit_logs_pkey: PRIMARY KEY (id)
--     audit_logs_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE SET NULL
--   [índices]
--     CREATE UNIQUE INDEX audit_logs_pkey ON public.audit_logs USING btree (id)
--     CREATE INDEX idx_audit_logs_tenant ON public.audit_logs USING btree (tenant_id, created_at DESC)
--     CREATE INDEX idx_audit_logs_user ON public.audit_logs USING btree (user_id)
--   [policies]
--     audit_logs_staff_select SELECT to public using((is_ceo(auth.uid()) OR has_tenant_role(auth.uid(), tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]))) check()
--     online_payment_gate SELECT to authenticated using((((resource)::text <> 'orders'::text) OR (resource_id IS NULL) OR (EXISTS ( SELECT 1
--        FROM orders o
--       WHERE ((o.id)::text = (audit_logs.resource_id)::text))))) check()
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
--
-- === DEFINIÇÕES COMPLETAS (texto vivo do STAGING, exatamente como pg_get_functiondef devolve) ===

-- >>>>> _pdv_cash_lock(text,text)  md5=b43842ce18792bfbfe3a5c78bb8b3eee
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

-- >>>>> _pdv_client_ip_hash()  md5=d7b7c03d1c62767c51cc4228403b0b88
CREATE OR REPLACE FUNCTION public._pdv_client_ip_hash()
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE h jsonb := COALESCE(NULLIF(current_setting('request.headers', true), '')::jsonb, '{}'::jsonb); ip text;
BEGIN
  ip := COALESCE(NULLIF(btrim(h->>'cf-connecting-ip'), ''), NULLIF(btrim(h->>'x-real-ip'), ''),
                 NULLIF(btrim(reverse(split_part(reverse(COALESCE(h->>'x-forwarded-for', '')), ',', 1))), ''), 'unknown');
  RETURN public._sha256_hex('pdv-ip:' || ip);
END $function$
;

-- >>>>> _pdv_design_require(uuid,boolean)  md5=e9c30d19355f4984c1ee8cc9ef79b5bf
CREATE OR REPLACE FUNCTION public._pdv_design_require(t uuid, selling boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED: Entre para continuar.'; END IF;
 IF public._pdv_v2_enabled(t) IS NOT TRUE THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV indisponível nesta loja.'; END IF;
 IF (public.has_store_permission(t,'pdv_manage_design') OR (selling AND public.has_store_permission(t,'pdv_sell'))) IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN: Você não tem permissão para acessar a aparência deste PDV.'; END IF;
END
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

-- >>>>> _rate_limit_hit(text,text,uuid,integer,integer)  md5=8fa760466f555cd9b9f59bcbaac7cf26
CREATE OR REPLACE FUNCTION public._rate_limit_hit(p_scope text, p_subject text, p_tenant uuid, p_limit integer, p_window_s integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_window TIMESTAMPTZ;
    v_hits INT;
BEGIN
    IF p_subject IS NULL OR p_subject = '' THEN
        RETURN true;
    END IF;
    v_window := to_timestamp(floor(extract(epoch FROM now()) / GREATEST(p_window_s, 1)) * GREATEST(p_window_s, 1));
    INSERT INTO public.security_rate_limits (scope, subject_key, tenant_id, window_start, hits)
    VALUES (p_scope, p_subject, p_tenant, v_window, 1)
    ON CONFLICT (scope, subject_key, window_start) DO UPDATE SET hits = public.security_rate_limits.hits + 1
    RETURNING hits INTO v_hits;
    -- limpeza oportunista (retenção de 24 h)
    IF random() < 0.01 THEN
        DELETE FROM public.security_rate_limits WHERE window_start < now() - interval '24 hours';
    END IF;
    RETURN v_hits <= p_limit;
END;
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

-- >>>>> delete_pdv_screensaver_media(uuid,uuid)  md5=128215b35bf677f6a7ee000e4eb3b9b3
CREATE OR REPLACE FUNCTION public.delete_pdv_screensaver_media(p_tenant uuid, p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 PERFORM 1 FROM public.tenants WHERE id=p_tenant FOR UPDATE;
 DELETE FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant AND id=p_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Item não encontrado.'; END IF;
 WITH ranked AS (
 SELECT id,row_number() OVER(ORDER BY position)-1 AS pos FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant)
 UPDATE public.pdv_screensaver_media m SET position=r.pos,updated_at=now()
 FROM ranked r WHERE m.id=r.id AND m.position<>r.pos;
 RETURN public.list_pdv_screensaver_media_admin(p_tenant);
END $function$
;

-- >>>>> discard_pdv_design_draft(uuid)  md5=4678e2af984b94749419f9b9323e6874
CREATE OR REPLACE FUNCTION public.discard_pdv_design_draft(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 UPDATE public.tenant_pdv_design SET draft=NULL,updated_by=auth.uid(),updated_at=now() WHERE tenant_id=p_tenant;
 RETURN public.get_pdv_design_admin(p_tenant);
END
$function$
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

-- >>>>> get_pdv_screensaver(uuid)  md5=15f758e6f57a2f8548bac5c3fa348ce1
CREATE OR REPLACE FUNCTION public.get_pdv_screensaver(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,true);
 RETURN (SELECT jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
 'id',m.id,'media_type',m.media_type,'url','/storage/v1/object/public/marketing-public/'||a.public_path,
 'duration_seconds',m.duration_seconds,'position',m.position,'width_px',a.width_px,'height_px',a.height_px,
 'video_seconds',a.duration_seconds,'ends_at',m.ends_at) ORDER BY m.position),'[]'::jsonb))
 FROM public.pdv_screensaver_media m JOIN public.marketing_media_assets a
 ON (a.tenant_id,a.id)=(m.tenant_id,m.asset_id) WHERE m.tenant_id=p_tenant
 AND m.active AND (m.starts_at IS NULL OR m.starts_at<=now()) AND (m.ends_at IS NULL OR m.ends_at>now())
 AND a.status='PUBLISHED' AND a.kind='CREATIVE' AND a.public_path IS NOT NULL);
END $function$
;

-- >>>>> has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$
;

-- >>>>> list_pdv_screensaver_media_admin(uuid)  md5=c9fd5740a1abd49383ead77035bdede4
CREATE OR REPLACE FUNCTION public.list_pdv_screensaver_media_admin(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 RETURN (SELECT jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(m)||
 jsonb_build_object('asset_status',a.status,'public_path',a.public_path) ORDER BY m.position),'[]'::jsonb))
 FROM public.pdv_screensaver_media m JOIN public.marketing_media_assets a
 ON (a.tenant_id,a.id)=(m.tenant_id,m.asset_id) WHERE m.tenant_id=p_tenant);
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

-- >>>>> pdv_migration_checklist(uuid)  md5=a1f5a3530f314b9b0d36c1384da4e521
CREATE OR REPLACE FUNCTION public.pdv_migration_checklist(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 reg boolean; device boolean; sellers int; used boolean; rules boolean; opened boolean;
 total int; priced int; coded int; weight boolean; design boolean; scale boolean;
 pending int; legacy int; fiscal boolean; items jsonb;
BEGIN
 IF coalesce(public._tenant_role_of_caller(p_tenant),'') NOT IN ('OWNER','MANAGER') THEN
  RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501';
 END IF;
 reg := EXISTS(SELECT FROM public.pdv_registers WHERE tenant_id=p_tenant AND active);
 device := EXISTS(SELECT FROM public.pdv_devices d JOIN public.pdv_registers r
  ON r.tenant_id=d.tenant_id AND r.id=d.register_id AND r.active
  WHERE d.tenant_id=p_tenant AND d.kind='POS' AND d.revoked_at IS NULL);
 SELECT count(*),coalesce(bool_or(EXISTS(SELECT FROM public.pdv_cash_sessions s
   WHERE s.tenant_id=p_tenant AND s.operator_id=u.user_id)),false)
 INTO sellers,used FROM public.tenant_users u WHERE u.tenant_id=p_tenant AND u.status='ACTIVE'
 AND public._store_user_permission(u.user_id,p_tenant,'pdv_sell')
 AND NOT EXISTS(SELECT FROM public.staff_profiles sp WHERE sp.tenant_id=p_tenant AND sp.user_id=u.user_id AND NOT sp.active);
 opened := EXISTS(SELECT FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND status='OPEN');
 rules := EXISTS(SELECT FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos'
  AND jsonb_typeof(config->'pdv_blind_close')='boolean' AND jsonb_typeof(config->'pdv_show_difference')='boolean'
  AND jsonb_typeof(config->'pdv_withdrawal_limit')='number' AND jsonb_typeof(config->'pdv_close_diff_limit')='number');
 SELECT count(*),count(*) FILTER(WHERE price>0),
  count(*) FILTER(WHERE nullif(trim(barcode),'') IS NOT NULL OR nullif(trim(scale_plu),'') IS NOT NULL),
  bool_or(sold_by_weight) INTO total,priced,coded,weight FROM public.products WHERE tenant_id=p_tenant AND is_active;
 design := EXISTS(SELECT FROM public.tenant_pdv_design WHERE tenant_id=p_tenant AND published_at IS NOT NULL);
 scale := EXISTS(SELECT FROM public.pdv_scale_settings WHERE tenant_id=p_tenant AND enabled)
  OR EXISTS(SELECT FROM public.pdv_registers WHERE tenant_id=p_tenant AND active AND scale_enabled);
 SELECT count(*) INTO pending FROM public.totem_payment_attempts a JOIN public.orders o ON o.tenant_id=a.tenant_id AND o.id=a.order_id
 WHERE a.tenant_id=p_tenant AND a.provider='manual' AND a.status='awaiting' AND a.expires_at>now()
 AND o.payment_status='PENDING' AND o.status='PENDING';
 SELECT count(*) INTO legacy FROM public.orders WHERE tenant_id=p_tenant AND origin='pos'
 AND cash_session_id IS NULL AND created_at>=now()-interval '30 days';
 fiscal := EXISTS(SELECT FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='nota_fiscal' AND enabled);

 SELECT jsonb_agg(jsonb_build_object('id',id,'required',n<=4,'label',label,
  'status',CASE WHEN ok THEN 'ok' WHEN n<=4 THEN 'pendente' ELSE 'atenção' END) ORDER BY n)
 INTO items FROM (VALUES
 (1,'register',reg,'Caixa ativo'),
 (2,'device',device,'Aparelho pareado e vinculado ao caixa'),
 (3,'operators',sellers>0,format('%s operadores com permissão de venda · %s',sellers,
  CASE WHEN used THEN 'já abriram caixa' ELSE 'sem abertura anterior' END)),
 (4,'rules',rules,'Regras salvas · sangria, diferenças e fechamento cego'),
 (5,'products',total>0 AND priced=total AND coded=total,
  format('%s produtos ativos · %s com preço (%s%%) · %s com barras ou PLU (%s%%)',total,priced,
   coalesce(round(100.0*priced/nullif(total,0)),0),coded,coalesce(round(100.0*coded/nullif(total,0)),0))),
 (6,'design',design,'Aparência publicada'),
 (7,'scale',scale,'Balança configurada'),
 (8,'totem',pending=0,format('%s pagamentos do totem pendentes',pending)),
 (9,'legacy',legacy=0,format('%s vendas sem sessão nos últimos 30 dias',legacy)),
 (10,'fiscal',NOT fiscal,'Nota fiscal no PDV novo chega na E25')
 ) AS steps(n,id,ok,label) WHERE n<>7 OR weight;
 RETURN jsonb_build_object('ready',reg AND device AND sellers>0 AND rules,'items',items,'open',opened,
  'enabled',public._pdv_v2_enabled(p_tenant),'allowlisted',private._pdv_v2_allowlisted(p_tenant));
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

-- >>>>> pdv_revoke_device(uuid)  md5=e17f303fb011a22845e96917cf7c1733
CREATE OR REPLACE FUNCTION public.pdv_revoke_device(p_device uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tenant uuid;
BEGIN
  SELECT tenant_id INTO v_tenant FROM public.pdv_devices WHERE id = p_device;
  IF v_tenant IS NULL OR NOT public._pdv_is_manager(v_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: aparelho não encontrado ou sem permissão.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.pdv_devices SET revoked_at = COALESCE(revoked_at, now()), revoked_by = COALESCE(revoked_by, auth.uid()) WHERE id = p_device;
END $function$
;

-- >>>>> pdv_save_cash_settings(uuid,jsonb)  md5=40dcfc89feab6f4b051714f0736d9e8a
CREATE OR REPLACE FUNCTION public.pdv_save_cash_settings(p_tenant uuid, p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE k text; v jsonb;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_reconcile');
 IF jsonb_typeof(p_settings)='object' THEN
  FOR k,v IN SELECT * FROM jsonb_each(p_settings) LOOP
   IF k IN ('pdv_blind_close','pdv_show_difference') AND jsonb_typeof(v)='boolean' THEN CONTINUE; END IF;
   IF k IN ('pdv_withdrawal_limit','pdv_close_diff_limit') AND jsonb_typeof(v)='number' THEN
    IF v::numeric BETWEEN 0 AND 100000 AND round(v::numeric,2)=v::numeric THEN CONTINUE; END IF;
   END IF;
   RAISE EXCEPTION 'INVALID_INPUT: Confira os valores das regras.';
  END LOOP;
  UPDATE public.tenant_modules SET config=config||p_settings WHERE tenant_id=p_tenant AND module_key='pos';
  RETURN public._pdv_cash_settings(p_tenant);
 END IF;
 RAISE EXCEPTION 'INVALID_INPUT: Informe as regras do caixa.';
END
$function$
;

-- >>>>> pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean)  md5=47dacc4928c9331a285de67085f94cac
CREATE OR REPLACE FUNCTION public.pdv_save_register(p_tenant uuid, p_id uuid, p_number integer, p_name text, p_active boolean DEFAULT true, p_scale_enabled boolean DEFAULT false, p_scale_protocol text DEFAULT 'NONE'::text, p_scale_baud integer DEFAULT 9600, p_customer_display_enabled boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_id uuid; v_name text := btrim(COALESCE(p_name, ''));
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  IF p_number IS NULL OR p_number NOT BETWEEN 1 AND 999 THEN
    RAISE EXCEPTION 'INVALID_INPUT: o número do caixa vai de 1 a 999.' USING ERRCODE = '22023';
  END IF;
  IF length(v_name) NOT BETWEEN 1 AND 40 THEN
    RAISE EXCEPTION 'INVALID_INPUT: dê um nome ao caixa (até 40 caracteres).' USING ERRCODE = '22023';
  END IF;
  IF COALESCE(p_scale_protocol, 'NONE') NOT IN ('NONE','TOLEDO_PRT','FILIZOLA','ELGIN_DP')
     OR COALESCE(p_scale_baud, 9600) NOT IN (2400,4800,9600,19200) THEN
    RAISE EXCEPTION 'INVALID_INPUT: configuração de balança inválida.' USING ERRCODE = '22023';
  END IF;
  BEGIN
    IF p_id IS NULL THEN
      IF (SELECT count(*) FROM public.pdv_registers WHERE tenant_id = p_tenant) >= 50 THEN
        RAISE EXCEPTION 'INVALID_INPUT: limite de 50 caixas por loja.' USING ERRCODE = '22023';
      END IF;
      INSERT INTO public.pdv_registers(tenant_id, number, name, active, scale_enabled, scale_protocol, scale_baud, customer_display_enabled, created_by)
      VALUES (p_tenant, p_number, v_name, COALESCE(p_active, true), COALESCE(p_scale_enabled, false),
              COALESCE(p_scale_protocol, 'NONE'), COALESCE(p_scale_baud, 9600), COALESCE(p_customer_display_enabled, false), auth.uid())
      RETURNING id INTO v_id;
    ELSE
      UPDATE public.pdv_registers SET number = p_number, name = v_name, active = COALESCE(p_active, active),
        scale_enabled = COALESCE(p_scale_enabled, scale_enabled), scale_protocol = COALESCE(p_scale_protocol, scale_protocol),
        scale_baud = COALESCE(p_scale_baud, scale_baud),
        customer_display_enabled = COALESCE(p_customer_display_enabled, customer_display_enabled), updated_at = now()
      WHERE id = p_id AND tenant_id = p_tenant
      RETURNING id INTO v_id;
      IF v_id IS NULL THEN RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado nesta loja.' USING ERRCODE = 'P0002'; END IF;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'REGISTER_NUMBER_TAKEN: já existe um caixa com o número %.', p_number USING ERRCODE = 'P0409';
  END;
  RETURN v_id;
END $function$
;

-- >>>>> pdv_save_scale_settings(uuid,jsonb)  md5=8f85dd795ad41311b43320816d6a69ce
CREATE OR REPLACE FUNCTION public.pdv_save_scale_settings(p_tenant uuid, p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 t uuid;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_reconcile');
 t := p_tenant;
 IF jsonb_typeof(p_settings) IS DISTINCT FROM 'object' THEN
   RAISE EXCEPTION 'INVALID_INPUT: Confira o formato da etiqueta.';
 END IF;
 IF p_settings - ARRAY['enabled','prefix','plu_digits','value_kind','value_digits'] <> '{}'::jsonb
 OR jsonb_typeof(p_settings->'enabled') IS DISTINCT FROM 'boolean'
 OR jsonb_typeof(p_settings->'prefix') IS DISTINCT FROM 'string'
 OR p_settings->>'prefix' !~ '^2[0-9]?$'
 OR (p_settings->'plu_digits' IN ('4'::jsonb,'5'::jsonb,'6'::jsonb)) IS NOT TRUE
 OR (p_settings->'value_digits' IN ('5'::jsonb,'6'::jsonb,'7'::jsonb)) IS NOT TRUE
 OR (p_settings->>'value_kind' IN ('WEIGHT','PRICE')) IS NOT TRUE
 THEN RAISE EXCEPTION 'INVALID_INPUT: Confira o formato da etiqueta.'; END IF;
 INSERT INTO public.pdv_scale_settings(tenant_id,enabled,prefix,plu_digits,value_kind,value_digits,updated_by)
 VALUES(t,(p_settings->>'enabled')::boolean,p_settings->>'prefix',(p_settings->>'plu_digits')::numeric,
        p_settings->>'value_kind',(p_settings->>'value_digits')::numeric,auth.uid())
 ON CONFLICT (tenant_id) DO UPDATE SET enabled=excluded.enabled,prefix=excluded.prefix,
 plu_digits=excluded.plu_digits,value_kind=excluded.value_kind,value_digits=excluded.value_digits,
 updated_by=excluded.updated_by,updated_at=now();
 RETURN coalesce((SELECT to_jsonb(s) FROM public.pdv_scale_settings s WHERE tenant_id=t),
   jsonb_build_object('enabled',false,'prefix','2','plu_digits',5,'value_kind','WEIGHT','value_digits',6));
EXCEPTION WHEN check_violation THEN RAISE EXCEPTION 'INVALID_INPUT: Confira o formato da etiqueta.';
END $function$
;

-- >>>>> pdv_set_device_register(uuid,uuid)  md5=d401956e5789d520b77ab560c71d6ab6
CREATE OR REPLACE FUNCTION public.pdv_set_device_register(p_device uuid, p_register uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tenant uuid;
BEGIN
  SELECT tenant_id INTO v_tenant FROM public.pdv_devices WHERE id = p_device AND revoked_at IS NULL;
  IF v_tenant IS NULL OR NOT public._pdv_is_manager(v_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: aparelho não encontrado ou sem permissão.' USING ERRCODE = '42501';
  END IF;
  PERFORM public._pdv_require_manager(v_tenant);
  IF p_register IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pdv_registers WHERE id = p_register AND tenant_id = v_tenant AND active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  UPDATE public.pdv_devices SET register_id = p_register WHERE id = p_device;
END $function$
;

-- >>>>> pdv_set_v2(uuid,boolean)  md5=a98ad6a09b3501076861c5a064746396
CREATE OR REPLACE FUNCTION public.pdv_set_v2(p_tenant uuid, p_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE cfg jsonb; next_cfg jsonb; pos boolean;
BEGIN
 IF public._tenant_role_of_caller(p_tenant) IS DISTINCT FROM 'OWNER' THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_enabled IS NULL THEN RAISE EXCEPTION 'INVALID_INPUT'; END IF;
 SELECT enabled,config INTO pos,cfg FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos' FOR UPDATE;
 IF p_enabled THEN
  IF NOT private._pdv_v2_allowlisted(p_tenant) THEN
   RAISE EXCEPTION 'PDV_V2_NOT_RELEASED: o PDV novo ainda não foi liberado para sua loja.';
  END IF;
  IF pos IS NOT TRUE OR NOT (public.pdv_migration_checklist(p_tenant)->>'ready')::boolean THEN
   RAISE EXCEPTION 'PDV_NOT_READY';
  END IF;
 ELSIF EXISTS(SELECT FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND status='OPEN') THEN
  RAISE EXCEPTION 'CASH_SESSION_OPEN';
 END IF;
 next_cfg := CASE WHEN jsonb_typeof(cfg)='object' THEN cfg ELSE '{}'::jsonb END;
 next_cfg := CASE WHEN p_enabled THEN next_cfg||'{"pdv_v2":true}'::jsonb ELSE next_cfg-'pdv_v2' END;
 IF pos IS NOT NULL AND next_cfg IS DISTINCT FROM cfg THEN
  UPDATE public.tenant_modules SET config=next_cfg,updated_by=auth.uid(),updated_at=now()
   WHERE tenant_id=p_tenant AND module_key='pos';
  PERFORM public.log_audit_event('PDV_V2_CHANGED','tenant_modules','Alteração do PDV novo','pos',
   (cfg->'pdv_v2')::text,p_enabled::text,p_tenant);
 END IF;
 RETURN public.pdv_migration_checklist(p_tenant);
END $function$
;

-- >>>>> private._pdv_v2_allowlisted(uuid)  md5=8145df2b98b44e2e4c5d936f4c030533
CREATE OR REPLACE FUNCTION private._pdv_v2_allowlisted(uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT FROM private.pdv_v2_allowlist WHERE tenant_id=$1)
$function$
;

-- >>>>> publish_pdv_design(uuid,integer)  md5=57c9b56b83e75b8cbb355eef3f0e001f
CREATE OR REPLACE FUNCTION public.publish_pdv_design(p_tenant uuid, p_expected_version integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant FOR UPDATE;
 IF r.draft IS NULL THEN RAISE EXCEPTION 'NO_DRAFT: Não há rascunho para publicar.'; END IF;
 IF p_expected_version <> r.version THEN RAISE EXCEPTION 'VERSION_CONFLICT: A aparência mudou. Recarregue antes de publicar.'; END IF;
 IF NOT public._pdv_design_valid(r.draft) THEN RAISE EXCEPTION 'INVALID_INPUT: Revise o rascunho.'; END IF;
 UPDATE public.tenant_pdv_design SET published=draft,draft=NULL,version=version+1,
 published_by=auth.uid(),published_at=now(),updated_by=auth.uid(),updated_at=now() WHERE tenant_id=p_tenant;
 RETURN public.get_pdv_design_admin(p_tenant);
END
$function$
;

-- >>>>> reorder_pdv_screensaver_media(uuid,uuid[])  md5=9bc7d11879252db683386a937b7f4967
CREATE OR REPLACE FUNCTION public.reorder_pdv_screensaver_media(p_tenant uuid, p_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 PERFORM 1 FROM public.tenants WHERE id=p_tenant FOR UPDATE;
 IF p_ids IS NULL OR cardinality(p_ids)<>(SELECT count(*) FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant)
 OR cardinality(p_ids)<>(SELECT count(*) FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant AND id=ANY(p_ids))
 THEN RAISE EXCEPTION 'INVALID_INPUT: Envie todos os itens da loja uma única vez.'; END IF;
 UPDATE public.pdv_screensaver_media m SET position=r.pos-1,updated_at=now()
 FROM unnest(p_ids) WITH ORDINALITY r(id,pos) WHERE m.tenant_id=p_tenant AND m.id=r.id;
 RETURN public.list_pdv_screensaver_media_admin(p_tenant);
END $function$
;

-- >>>>> save_pdv_design_draft(uuid,jsonb)  md5=1d1baf5ba43f3116c68329ed6cfbd645
CREATE OR REPLACE FUNCTION public.save_pdv_design_draft(p_tenant uuid, p_doc jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 IF NOT public._rate_limit_hit('pdv_design',auth.uid()::text,p_tenant,60,60) THEN
  RAISE EXCEPTION 'RATE_LIMITED: Aguarde um minuto antes de salvar novamente.';
 END IF;
 IF NOT public._pdv_design_valid(p_doc) THEN RAISE EXCEPTION 'INVALID_INPUT: Confira os campos e o contraste da aparência.'; END IF;
 INSERT INTO public.tenant_pdv_design(tenant_id,published,draft,updated_by,updated_at)
 VALUES(p_tenant,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb,p_doc,auth.uid(),now())
 ON CONFLICT(tenant_id) DO UPDATE SET draft=p_doc,updated_by=auth.uid(),updated_at=now();
 RETURN public.get_pdv_design_admin(p_tenant);
END
$function$
;

-- >>>>> set_store_role_permission(uuid,text,text,boolean)  md5=646e6ddc884b00024496dd920a0aecfc
CREATE OR REPLACE FUNCTION public.set_store_role_permission(p_tenant uuid, p_role text, p_permission text, p_enabled boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NOT public.has_tenant_scoped_role(p_tenant,ARRAY['OWNER']) THEN RAISE EXCEPTION 'FORBIDDEN: somente o dono altera permissões.' USING ERRCODE='42501'; END IF;
 IF p_role NOT IN('MANAGER','CASHIER','KITCHEN','WAITER','OPERATOR','DELIVERY_MANAGER','DRIVER') OR p_enabled IS NULL OR NOT(p_permission=ANY(public._store_role_defaults('OWNER')))
 OR (p_enabled AND (p_permission IN('view_finances','manage_subscription') OR (p_role='KITCHEN' AND p_permission<>'manage_kitchen') OR (p_role='WAITER' AND p_permission NOT IN('waiter','manage_tables')) OR (p_role='DRIVER' AND p_permission NOT IN('view_assigned_orders','deliver_orders')))) THEN RAISE EXCEPTION 'INVALID_INPUT: permissão reservada ou papel inválido.' USING ERRCODE='22023'; END IF;
 INSERT INTO public.store_role_permissions VALUES(p_tenant,p_role,p_permission,p_enabled) ON CONFLICT(tenant_id,role,permission) DO UPDATE SET enabled=EXCLUDED.enabled;
 INSERT INTO public.store_access_audit(tenant_id,actor_id,kind,role,permission,enabled) VALUES(p_tenant,auth.uid(),'PERMISSION',p_role,p_permission,p_enabled);
END; $function$
;

-- >>>>> set_tenant_module(uuid,text,boolean,jsonb)  md5=525107123dd7315992f804c47d908b1d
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

  IF p_key = 'pos' THEN
    PERFORM 1 FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos' FOR UPDATE;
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

  IF p_key = 'pos' THEN
    IF v_previous_config -> 'pdv_v2' IS NOT NULL THEN
      IF jsonb_typeof(v_config) <> 'object' THEN v_config := '{}'::jsonb; END IF;
      v_config := jsonb_set(v_config, '{pdv_v2}', v_previous_config -> 'pdv_v2');
    ELSIF jsonb_typeof(v_config) = 'object' THEN
      v_config := v_config - 'pdv_v2';
    END IF;
  END IF;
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

-- >>>>> upsert_pdv_screensaver_media(uuid,uuid,uuid,integer,boolean,timestamp with time zone,timestamp with time zone,text)  md5=fafb03c2327cc02490c6d2c0368bd22a
CREATE OR REPLACE FUNCTION public.upsert_pdv_screensaver_media(p_tenant uuid, p_id uuid, p_asset uuid, p_duration_seconds integer, p_active boolean, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_title text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.marketing_media_assets; n int;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 PERFORM 1 FROM public.tenants WHERE id=p_tenant FOR UPDATE;

 IF NOT public._rate_limit_hit('pdv_screensaver',public._sha256_hex(auth.uid()::text),p_tenant,60,60)
 THEN RAISE EXCEPTION 'RATE_LIMITED: Aguarde antes de tentar novamente.'; END IF;
 IF p_id IS NOT NULL AND NOT EXISTS(SELECT FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant AND id=p_id)
 THEN RAISE EXCEPTION 'NOT_FOUND: Item não encontrado.'; END IF;
 SELECT * INTO a FROM public.marketing_media_assets WHERE tenant_id=p_tenant AND id=p_asset
 AND kind='CREATIVE' AND status='PUBLISHED' AND public_path IS NOT NULL FOR SHARE;
 IF NOT FOUND OR a.size_bytes IS NULL OR p_active IS NULL OR length(p_title)>60 OR p_ends_at<=p_starts_at
 OR (a.media_type='VIDEO' AND (a.duration_seconds IS NULL OR a.duration_seconds>60 OR a.size_bytes>31457280))
 OR (a.media_type='IMAGE' AND (a.size_bytes>5242880 OR p_duration_seconds IS NULL OR p_duration_seconds NOT BETWEEN 3 AND 30))
 THEN RAISE EXCEPTION 'INVALID_INPUT: Confira a publicação, o tamanho, a duração e a validade da mídia.'; END IF;
 IF a.media_type='VIDEO' THEN p_duration_seconds:=NULL; END IF;
 IF p_id IS NULL THEN
 SELECT count(*) INTO n FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant;
 IF n>=10 THEN RAISE EXCEPTION 'LIMIT_REACHED: A loja já tem dez itens.'; END IF;
 -- Uma exclusão em cascata do N3 pode deixar lacunas.
 WITH ranked AS (
 SELECT id,row_number() OVER(ORDER BY position)-1 AS pos FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant)
 UPDATE public.pdv_screensaver_media m SET position=r.pos,updated_at=now()
 FROM ranked r WHERE m.id=r.id AND m.position<>r.pos;
 INSERT INTO public.pdv_screensaver_media(tenant_id,asset_id,position,media_type,duration_seconds,active,starts_at,ends_at,title,created_by)
 VALUES(p_tenant,p_asset,n,a.media_type,p_duration_seconds,p_active,p_starts_at,p_ends_at,p_title,auth.uid());
 ELSE
 UPDATE public.pdv_screensaver_media SET asset_id=p_asset,media_type=a.media_type,duration_seconds=p_duration_seconds,
 active=p_active,starts_at=p_starts_at,ends_at=p_ends_at,title=p_title,updated_at=now()
 WHERE tenant_id=p_tenant AND id=p_id;
 END IF;
 RETURN public.list_pdv_screensaver_media_admin(p_tenant);
END $function$
;

-- >>>>> PRODUÇÃO (original, antes da E30): set_tenant_module(uuid,text,boolean,jsonb)  md5=9cc142d9953cd43c060b74b25a4818e5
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

-- FIM (46 funções do staging + 1 variante de produção; 10 tabelas).
