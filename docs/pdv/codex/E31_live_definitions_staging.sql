-- E31 (10 modelos de frente de caixa): definições vivas lidas do STAGING (xpplivujnumamospioto) e da PRODUÇÃO (qjmhlbipmwobnuctzpft) em 16/12/2026.
-- PRODUÇÃO está em E28 (main 54e4095, tag pdve628, última migração 20261223000100). E29 (20261224000100), E24 (20261225000100) e E30 (20261226000100) existem SÓ no staging.
-- Ordem do próximo pacote em produção: E29 -> E24 -> E30 -> E31. A migração da E31 deve ser 20261227000100 e ter como precondição private.pdv_e30_restore.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. prod=MESMO = md5 normalizado e ACL iguais.
-- Resultado da comparação: as 24 funções abaixo são IGUAIS em staging e produção (md5 normalizado e ACL). CRLF: em PRODUÇÃO _rate_limit_hit(text,text,uuid,integer,integer) tem \r no texto vivo (staging não); a E31 só CHAMA essa função, não a altera.
--   Qualquer guarda por md5 normaliza com replace(def,E'\r','') e o rollback restaura o texto ORIGINAL exato salvo antes do patch. As funções de design que a E31 pode alterar (_pdv_design_valid, _pdv_design_merge, pdv_display_poll) NÃO têm CR em nenhum dos dois bancos, mas o PGlite deve provar LF e CRLF mesmo assim.
--   Tabelas: iguais, exceto tenant_modules (ACL de service_role e CHECK de module_key com 'nota_fiscal' só no staging) — irrelevante para a E31.
-- PONTOS VIVOS QUE A E31 PRECISA RESOLVER:
--   1) _pdv_design_valid só aceita doc - 'overrides' = {"schema_version":1,"model_id":"classico"} e valida contraste sobre _pdv_design_default() (cores do Clássico) + overrides. Com 10 modelos, o contraste tem de ser checado sobre a base DO MODELO escolhido + overrides.
--   2) _pdv_design_merge aceita family só em inherit/system-ui/Arial/Inter/Roboto: não há serifada (Boutique) nem monoespaçada (Teclado). Os demais enums (shell, catalog, categories, total, fkeys, tile, motion, mode...) já cobrem os 10 modelos do plano 8.5.
--   3) pdv_display_poll devolve model_id 'classico' fixo e só colors/brand/screensaver dos overrides: a tela do cliente ignora o modelo publicado.
--   4) get_pdv_design / get_pdv_design_admin / save_pdv_design_draft devolvem e gravam {"schema_version":1,"model_id":"classico","overrides":{}} como padrão; publish/save chamam _pdv_design_valid.
--   5) _pdv_design_require exige _pdv_v2_enabled e a permissão pdv_manage_design (ou pdv_sell para ler). NUNCA usar _store_tool_enabled(t,'pos').
-- Frontend vivo: src/pdv/design/models/{index.ts,classico.ts,classico.json}, types.ts (model_id: 'classico'), resolve.ts, validate.ts, contrast.ts, cssVars.ts; src/pdv/appearance/* (editor, prévia).
-- Fuso do banco: UTC; datas para a tela em America/Sao_Paulo.
--
-- === DADOS REAIS ===
-- staging: {"design_rows":0,"published_models":null,"drafts":0,"display_devices":0,"pdv_v2":["stg-adega-a"],"perm_pdv_manage_design_overrides":0,"last_migration":"20261226000100"}
-- produção: {"design_rows":0,"published_models":null,"drafts":0,"display_devices":0,"pdv_v2":["mercado-teste-dc"],"perm_pdv_manage_design_overrides":0,"last_migration":"20261223000100"}
--   (nenhuma loja tem design gravado em nenhum dos dois bancos: não há dado a migrar; todas usam o Clássico padrão.)
--
-- === FUNÇÕES (24) ===
-- _channel_contrast(text,text)  md5=6228eadbfeb5ba8ae924c3be2b61c55c  crlf=false  prod=MESMO  crlf_prod=false  secdef=false  acl={postgres=X/postgres}
-- _channel_totem_design(uuid)  md5=0a5c6ff1c22a00b5eac4ee81a341c831  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_design_default()  md5=eb3d4a0a79744d63fb9347807630561a  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_design_merge(jsonb,jsonb,text)  md5=5a77989afefd279eff59a03d246edd6c  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_design_require(uuid,boolean)  md5=e9c30d19355f4984c1ee8cc9ef79b5bf  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_design_valid(jsonb)  md5=da82e5132f823a926ecd5f0f4d88cc68  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_token_hash(text)  md5=81dae70bbadb771dc39405a762fa3bd6  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _rate_limit_hit(text,text,uuid,integer,integer)  md5=8fa760466f555cd9b9f59bcbaac7cf26  crlf=false  prod=MESMO  crlf_prod=true  secdef=true  acl={postgres=X/postgres}
-- _store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres}
-- _store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,service_role=X/postgres}
-- _totem_design_default()  md5=9e42d596f40fc30d71364a60930535ad  crlf=false  prod=MESMO  crlf_prod=false  secdef=false  acl={postgres=X/postgres}
-- _totem_design_valid(jsonb)  md5=53db3c5a8814e4529c07b9c9e2446373  crlf=false  prod=MESMO  crlf_prod=false  secdef=false  acl={postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- discard_pdv_design_draft(uuid)  md5=4678e2af984b94749419f9b9323e6874  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_design_admin(uuid)  md5=398f6f7cbe501a036f724831347c65e3  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_design(uuid)  md5=613329f3cfb83f57fb88ae2f1d42797f  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- get_pdv_screensaver(uuid)  md5=15f758e6f57a2f8548bac5c3fa348ce1  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- list_pdv_screensaver_media_admin(uuid)  md5=c9fd5740a1abd49383ead77035bdede4  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- pdv_device_context(text)  md5=671f7e71dd6e99d21e39c81ef7acf7c3  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- pdv_display_poll(text,bigint)  md5=ec62f49f29ec571682bbe6111ee3f169  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- publish_pdv_design(uuid,integer)  md5=57c9b56b83e75b8cbb355eef3f0e001f  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
-- save_pdv_design_draft(uuid,jsonb)  md5=1d1baf5ba43f3116c68329ed6cfbd645  crlf=false  prod=MESMO  crlf_prod=false  secdef=true  acl={postgres=X/postgres,authenticated=X/postgres}
--
-- === TABELAS (staging) ===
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
-- ----- public.pdv_display_state  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     register_id uuid NOT NULL
--     tenant_id uuid NOT NULL
--     seq bigint NOT NULL
--     state jsonb NOT NULL
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     pdv_display_state_pkey: PRIMARY KEY (register_id)
--     pdv_display_state_register_id_fkey: FOREIGN KEY (register_id) REFERENCES pdv_registers(id) ON DELETE CASCADE
--     pdv_display_state_state_check: CHECK ((octet_length((state)::text) <= 16384))
--   [índices]
--     CREATE UNIQUE INDEX pdv_display_state_pkey ON public.pdv_display_state USING btree (register_id)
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
-- ----- public.pdv_screensaver_media  rls=true  acl={postgres=arwdDxtm/postgres}
--   [colunas]
--     id uuid NOT NULL DEFAULT gen_random_uuid()
--     tenant_id uuid NOT NULL
--     asset_id uuid NOT NULL
--     position integer NOT NULL
--     media_type text NOT NULL
--     duration_seconds integer
--     active boolean NOT NULL DEFAULT true
--     starts_at timestamp with time zone
--     ends_at timestamp with time zone
--     title text
--     created_by uuid
--     created_at timestamp with time zone NOT NULL DEFAULT now()
--     updated_at timestamp with time zone NOT NULL DEFAULT now()
--   [constraints]
--     pdv_screensaver_media_check: CHECK ((((media_type = 'IMAGE'::text) AND (duration_seconds IS NOT NULL) AND ((duration_seconds >= 3) AND (duration_seconds <= 30))) OR ((media_type = 'VIDEO'::text) AND (duration_seconds IS NULL))))
--     pdv_screensaver_media_check1: CHECK ((ends_at > starts_at))
--     pdv_screensaver_media_media_type_check: CHECK ((media_type = ANY (ARRAY['IMAGE'::text, 'VIDEO'::text])))
--     pdv_screensaver_media_pkey: PRIMARY KEY (id)
--     pdv_screensaver_media_position_check: CHECK ((("position" >= 0) AND ("position" <= 9)))
--     pdv_screensaver_media_tenant_id_asset_id_fkey: FOREIGN KEY (tenant_id, asset_id) REFERENCES marketing_media_assets(tenant_id, id) ON DELETE CASCADE
--     pdv_screensaver_media_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--     pdv_screensaver_media_tenant_id_position_key: UNIQUE (tenant_id, "position") DEFERRABLE INITIALLY DEFERRED
--     pdv_screensaver_media_title_check: CHECK ((length(title) <= 60))
--   [índices]
--     CREATE UNIQUE INDEX pdv_screensaver_media_pkey ON public.pdv_screensaver_media USING btree (id)
--     CREATE UNIQUE INDEX pdv_screensaver_media_tenant_id_position_key ON public.pdv_screensaver_media USING btree (tenant_id, "position")
--   [triggers]
--     CREATE TRIGGER screensaver_reference BEFORE INSERT OR UPDATE OF asset_id ON public.pdv_screensaver_media FOR EACH ROW EXECUTE FUNCTION _media_reference_check('asset_id')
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

-- >>>>> _channel_contrast(text,text)  md5=6228eadbfeb5ba8ae924c3be2b61c55c
CREATE OR REPLACE FUNCTION public._channel_contrast(fg text, bg text)
 RETURNS numeric
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
DECLARE color text; lum numeric[] := '{}'; value numeric; total numeric; i integer;
BEGIN
 IF fg IS NULL OR bg IS NULL OR fg !~ '^#[0-9a-fA-F]{6}$' OR bg !~ '^#[0-9a-fA-F]{6}$' THEN RETURN 0; END IF;
 FOREACH color IN ARRAY ARRAY[fg,bg] LOOP
  total:=0;
  FOR i IN 0..2 LOOP
   value:=(('x'||substr(color,2+i*2,2))::bit(8)::integer)/255.0;
   value:=CASE WHEN value<=0.04045 THEN value/12.92 ELSE power((value+0.055)/1.055,2.4) END;
   total:=total+value*(ARRAY[0.2126,0.7152,0.0722])[i+1];
  END LOOP;
  lum:=array_append(lum,total);
 END LOOP;
 RETURN (greatest(lum[1],lum[2])+0.05)/(least(lum[1],lum[2])+0.05);
END $function$
;

-- >>>>> _channel_totem_design(uuid)  md5=0a5c6ff1c22a00b5eac4ee81a341c831
CREATE OR REPLACE FUNCTION public._channel_totem_design(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT COALESCE(s.totem_design,public._totem_design_default()) ||
 jsonb_build_object('followApp',COALESCE((s.totem_design->>'followApp')::boolean,t.channel_theme_default,false))
 FROM public.tenants t LEFT JOIN public.tenant_settings s ON s.tenant_id=t.id WHERE t.id=p_tenant;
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

-- >>>>> _pdv_design_merge(jsonb,jsonb,text)  md5=5a77989afefd279eff59a03d246edd6c
CREATE OR REPLACE FUNCTION public._pdv_design_merge(base jsonb, patch jsonb, parent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 k text; v jsonb; s text; n numeric; options jsonb;
 enums constant jsonb := $enum${
 "shell": [
  "TOP_TABS",
  "SIDE_RAIL",
  "BOTTOM_BAR",
  "THREE_COLUMN",
  "STAGE"
 ],
 "order_side": [
  "RIGHT",
  "LEFT"
 ],
 "catalog": [
  "GRID",
  "LIST",
  "PHOTO_WALL",
  "BIG_TOUCH"
 ],
 "categories": [
  "TABS_TOP",
  "RAIL_LEFT",
  "CHIPS",
  "NONE"
 ],
 "total": [
  "ORDER_FOOTER",
  "HEADER_BAND",
  "HERO",
  "FLOATING"
 ],
 "fkeys": [
  "COLUMN",
  "BAR",
  "MENU"
 ],
 "rest_panel": [
  "LOGO",
  "PRODUCTS"
 ],
 "density": [
  "COMFORT",
  "COMPACT"
 ],
 "tile": [
  "CARD",
  "FLAT",
  "OUTLINE",
  "PHOTO_FULL"
 ],
 "family": [
  "inherit",
  "system-ui",
  "Arial",
  "Inter",
  "Roboto"
 ],
 "numeric": [
  "TABULAR",
  "MONO"
 ],
 "mode": [
  "DARK",
  "LIGHT"
 ],
 "motion": [
  "NONE",
  "SUBTLE",
  "LIVELY"
 ],
 "content": [
  "LOGO",
  "IMAGES",
  "VIDEO",
  "OFF"
 ],
 "timeout_seconds": [
  0,
  15,
  30,
  60
 ],
 "after_sale_seconds": [
  5
 ],
 "sound": [
  "MUTED",
  "ON"
 ],
 "logoMotion": [
  "FLOAT",
  "NONE"
 ]
}$enum$;
BEGIN
 IF jsonb_typeof(patch) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
 FOR k,v IN SELECT * FROM jsonb_each(patch) LOOP
  IF NOT base ? k THEN RETURN NULL; END IF;
  s := v #>> '{}';
  options := enums -> (CASE WHEN parent='logo' AND k='motion' THEN 'logoMotion' ELSE k END);
  IF jsonb_typeof(base->k)='object' THEN
   v := public._pdv_design_merge(base->k,v,k);
   IF v IS NULL THEN RETURN NULL; END IF;
  ELSIF options IS NOT NULL THEN
   IF NOT EXISTS(SELECT FROM jsonb_array_elements(options) x WHERE x=v) THEN RETURN NULL; END IF;
  ELSIF parent='brand' AND k IN ('logo','logo_dark') THEN
   IF v <> 'null' AND (jsonb_typeof(v)<>'string' OR length(s)>500 OR s !~ '^https://[^[:space:]/]+(/[^[:space:]]*)?$') THEN RETURN NULL; END IF;
  ELSIF k='slide_id' THEN
   IF v <> 'null' AND s !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN RETURN NULL; END IF;
  ELSIF jsonb_typeof(base->k)<>jsonb_typeof(v) THEN RETURN NULL;
  ELSIF parent='colors' AND s !~ '^#[0-9a-fA-F]{6}$' THEN RETURN NULL;
  ELSIF parent='brand' AND length(s)> (CASE k WHEN 'name' THEN 60 ELSE 80 END) THEN RETURN NULL;
  ELSIF jsonb_typeof(v)='number' THEN
   n := s::numeric;
   IF (k NOT IN ('scale','total_size') AND trunc(n)<>n) OR NOT (
    CASE k WHEN 'grid_columns' THEN n BETWEEN 3 AND 6 WHEN 'radius' THEN n BETWEEN 0 AND 32
     WHEN 'elevation' THEN n BETWEEN 0 AND 3 WHEN 'scale' THEN n BETWEEN 0.875 AND 1.5
     WHEN 'total_size' THEN n BETWEEN 2 AND 8 WHEN 'volume' THEN n BETWEEN 0 AND 100
     WHEN 'image_seconds' THEN n BETWEEN 1 AND 60 ELSE false END
   ) THEN RETURN NULL; END IF;
  END IF;
  base := jsonb_set(base,ARRAY[k],v);
 END LOOP;
 RETURN base;
END
$function$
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

-- >>>>> _pdv_design_valid(jsonb)  md5=da82e5132f823a926ecd5f0f4d88cc68
CREATE OR REPLACE FUNCTION public._pdv_design_valid(doc jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE c jsonb;
BEGIN
 IF jsonb_typeof(doc) IS DISTINCT FROM 'object' OR octet_length(doc::text)>16384 THEN RETURN false; END IF;
 IF doc - 'overrides' <> '{"schema_version":1,"model_id":"classico"}'::jsonb THEN RETURN false; END IF;
 c := public._pdv_design_merge(public._pdv_design_default(),doc->'overrides','')->'colors';
 RETURN c IS NOT NULL AND NOT EXISTS (
 SELECT FROM (VALUES ('background','text'),('panel','text'),('primary','primaryText'),
 ('danger','dangerText'),('accent','accentText'),('card','cardText'),('card','price')) pairs(a,b)
 WHERE public._channel_contrast(c->>a,c->>b)<4.5);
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

-- >>>>> _totem_design_default()  md5=9e42d596f40fc30d71364a60930535ad
CREATE OR REPLACE FUNCTION public._totem_design_default()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT '{
    "preset":"noturno",
    "bannerRadius":16,
    "colors":{
      "pageBg":"#0B0F14",
      "sidebarBg":"#111827",
      "sidebarCardBg":"#1F2937",
      "sidebarCardText":"#E5E7EB",
      "sidebarCardActiveBg":"#176444",
      "sidebarCardActiveText":"#FFFFFF",
      "productCardBg":"#111827",
      "productCardText":"#F9FAFB",
      "productPrice":"#6EE7B7",
      "addButtonBg":"#176444",
      "addButtonText":"#FFFFFF",
      "orderPanelBg":"#111827",
      "orderPanelText":"#F9FAFB",
      "checkoutButtonBg":"#176444",
      "checkoutButtonText":"#FFFFFF"
    }
  }'::jsonb;
$function$
;

-- >>>>> _totem_design_valid(jsonb)  md5=53db3c5a8814e4529c07b9c9e2446373
CREATE OR REPLACE FUNCTION public._totem_design_valid(p_cfg jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
DECLARE
  k text;
  c jsonb;
BEGIN
  IF p_cfg IS NULL OR jsonb_typeof(p_cfg) <> 'object' OR pg_catalog.length(p_cfg::text) > 8000 THEN
    RETURN false;
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_object_keys(p_cfg) AS keys(key)
    WHERE key <> ALL (ARRAY['preset','bannerRadius','colors','followApp','templateId','fontFamily'])
  ) THEN RETURN false; END IF;
  IF jsonb_typeof(p_cfg->'preset') IS DISTINCT FROM 'string'
     OR char_length(p_cfg->>'preset') NOT BETWEEN 1 AND 32
     OR (p_cfg->>'preset') !~ '^[a-z0-9_-]+$' THEN
    RETURN false;
  END IF;
  IF jsonb_typeof(p_cfg->'bannerRadius') IS DISTINCT FROM 'number'
     OR (p_cfg->>'bannerRadius') !~ '^[0-9]{1,2}$'
     OR (p_cfg->>'bannerRadius')::int > 48 THEN
    RETURN false;
  END IF;
  c := p_cfg->'colors';
  IF jsonb_typeof(c) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_object_keys(c) AS keys(key)
    WHERE key <> ALL (ARRAY[
      'pageBg','sidebarBg','sidebarCardBg','sidebarCardText','sidebarCardActiveBg','sidebarCardActiveText',
      'productCardBg','productCardText','productPrice','addButtonBg','addButtonText',
      'orderPanelBg','orderPanelText','checkoutButtonBg','checkoutButtonText'
    ])
  ) THEN RETURN false; END IF;
  IF (
    SELECT count(*) FROM jsonb_object_keys(c)
  ) <> 15 THEN RETURN false; END IF;
  FOR k IN SELECT jsonb_object_keys(c) LOOP
    IF jsonb_typeof(c->k) IS DISTINCT FROM 'string' OR (c->>k) !~ '^#[0-9A-Fa-f]{6}$' THEN
      RETURN false;
    END IF;
  END LOOP;
  
  IF p_cfg ? 'followApp' AND jsonb_typeof(p_cfg->'followApp') IS DISTINCT FROM 'boolean' THEN RETURN false; END IF;
  IF p_cfg ? 'templateId' AND (jsonb_typeof(p_cfg->'templateId') IS DISTINCT FROM 'string' OR (p_cfg->>'templateId') !~ '^[a-z0-9_-]{1,100}$') THEN RETURN false; END IF;
  
   IF p_cfg ? 'fontFamily' AND (jsonb_typeof(p_cfg->'fontFamily') IS DISTINCT FROM 'string' OR (p_cfg->>'fontFamily') <> ALL(ARRAY['Inter','Poppins','Montserrat','Roboto','Playfair Display','Outfit','Plus Jakarta Sans'])) THEN RETURN false; END IF;
   RETURN true;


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

-- >>>>> pdv_display_poll(text,bigint)  md5=ec62f49f29ec571682bbe6111ee3f169
CREATE OR REPLACE FUNCTION public.pdv_display_poll(p_device_token text, p_since bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices:=public._pdv_device_by_token(p_device_token);
 r public.pdv_display_state; result jsonb; media jsonb; overrides jsonb;
BEGIN
 IF d.id IS NULL OR d.kind<>'CUSTOMER_DISPLAY' THEN RAISE EXCEPTION 'DEVICE_NOT_PAIRED'; END IF;
 IF NOT public._pdv_v2_enabled(d.tenant_id) THEN RAISE EXCEPTION 'PDV_V2_DISABLED'; END IF;
 IF NOT EXISTS(SELECT FROM public.pdv_registers WHERE id=d.register_id AND tenant_id=d.tenant_id AND active AND customer_display_enabled)
 THEN RAISE EXCEPTION 'DISPLAY_DISABLED'; END IF;
 IF NOT public._rate_limit_hit('pdv_display_poll',d.id::text,d.tenant_id,120,60) THEN RETURN '{"error":"RATE_LIMITED"}'; END IF;
 UPDATE public.pdv_devices SET last_seen_at=now() WHERE id=d.id AND (last_seen_at IS NULL OR last_seen_at<now()-interval '60 seconds');
 SELECT * INTO r FROM public.pdv_display_state WHERE register_id=d.register_id AND tenant_id=d.tenant_id;
 IF r.seq IS NULL OR r.updated_at<now()-interval '3 minutes' THEN
  r.seq:=0; r.state:='{"mode":"IDLE"}';
 END IF;
 result:=jsonb_build_object('seq',r.seq);
 IF p_since IS DISTINCT FROM r.seq THEN result:=result||jsonb_build_object('state',r.state); END IF;
 IF p_since IS NULL THEN
 SELECT published->'overrides' INTO overrides FROM public.tenant_pdv_design WHERE tenant_id=d.tenant_id;
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
 'id',m.id,'media_type',m.media_type,'url','/storage/v1/object/public/marketing-public/'||a.public_path,
 'duration_seconds',m.duration_seconds,'position',m.position,'width_px',a.width_px,'height_px',a.height_px,
 'video_seconds',a.duration_seconds,'ends_at',m.ends_at) ORDER BY m.position),'[]'::jsonb))
 INTO media FROM public.pdv_screensaver_media m JOIN public.marketing_media_assets a
 ON (a.tenant_id,a.id)=(m.tenant_id,m.asset_id) WHERE m.tenant_id=d.tenant_id
 AND m.active AND (m.starts_at IS NULL OR m.starts_at<=now()) AND (m.ends_at IS NULL OR m.ends_at>now())
 AND a.status='PUBLISHED' AND a.kind='CREATIVE' AND a.public_path IS NOT NULL;
 result:=result||media||jsonb_build_object('design',jsonb_build_object('schema_version',1,'model_id','classico',
 'overrides',jsonb_strip_nulls(jsonb_build_object('colors',overrides->'colors','brand',overrides->'brand','screensaver',overrides->'screensaver'))));
 END IF;
 RETURN result;
END $function$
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

-- FIM (24 funções; 7 tabelas).
