-- E9 — definições VIVAS do staging (xpplivujnumamospioto), lidas em 2026-12-12 após E6/E7/E8 (E8 sem SQL).
-- Somente leitura/referência. NÃO executar. Fonte da verdade para qualquer patch guardado da E9.
-- Regra CRLF: produção pode ter as MESMAS funções com \r\n. Compare sempre md5(replace(pg_get_functiondef(oid), E'\r','')) (valor md5_norm).
-- Cada função: assinatura | md5 bruto | md5 normalizado (sem \r) | EXECUTE para.
-- Funções que a E9 provavelmente ALTERA: _store_role_defaults (adicionar pdv_manage_design). Todas as demais são só referência (helpers e padrão do Totem).

-- ===== TABLE store_role_permissions — CHECK atual (precisa ganhar 'pdv_manage_design'; hoje NÃO existe na lista)
-- store_role_permissions_permission_check: CHECK (permission = ANY (ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter','pdv_sell','pdv_discount','pdv_price_override']))
-- store_role_permissions_role_check: CHECK (role = ANY (ARRAY['OWNER','MANAGER','CASHIER','OPERATOR','DELIVERY_MANAGER','DRIVER','WAITER','KITCHEN']))
-- store_role_permissions_check: CHECK (role <> 'OWNER' OR enabled)
-- ATENÇÃO: _store_user_permission exige p_perm = ANY(_store_role_defaults('OWNER')); logo toda permissão nova PRECISA entrar nos padrões de OWNER.

-- ===== TABLE store_access_audit (colunas; trilha de PERMISSÕES, não serve para registrar alteração de design)
-- id bigint NOT NULL | tenant_id uuid NOT NULL | actor_id uuid NOT NULL | changed_at timestamptz NOT NULL | kind text NOT NULL | role text | permission text | tool text | enabled boolean NOT NULL
-- policies: entrega1_permissions_read (store_role_permissions, has_store_permission(tenant_id,'manage_team')), entrega1_audit_read (store_access_audit, has_tenant_scoped_role(tenant_id, ARRAY['OWNER']))

-- Funções incluídas neste arquivo: _channel_contrast(text,text), _channel_totem_design(uuid), _pdv_is_manager(uuid), _pdv_require_manager(uuid), _pdv_v2_enabled(uuid), _rate_limit_hit(text,text,uuid,integer,integer), _sha256_hex(text), _store_role_defaults(text), _store_tool_enabled(uuid,text), _store_user_permission(uuid,uuid,text), _tenant_role_of_caller(uuid), _totem_design_default(), _totem_design_valid(jsonb), _totem_design_write_guard(), _totem_require_manager(uuid), get_totem_design(uuid), has_store_permission(uuid,text), has_tenant_scoped_role(uuid,text[]), set_totem_design(uuid,jsonb)
-- Já em docs/pdv/codex/E7_live_definitions_staging.sql: demais _pdv_*, pdv_*, staff_*, pos_sale_v3.

-- ===== FUNCTION _channel_contrast(text,text)
-- md5_raw=6228eadbfeb5ba8ae924c3be2b61c55c md5_norm=6228eadbfeb5ba8ae924c3be2b61c55c execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _channel_totem_design(uuid)
-- md5_raw=0a5c6ff1c22a00b5eac4ee81a341c831 md5_norm=0a5c6ff1c22a00b5eac4ee81a341c831 execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_is_manager(uuid)
-- md5_raw=548b2df832b12baa339b2061b775ca1a md5_norm=548b2df832b12baa339b2061b775ca1a execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_require_manager(uuid)
-- md5_raw=a7a3a0e176b3536de9352b2a6b28280d md5_norm=a7a3a0e176b3536de9352b2a6b28280d execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_v2_enabled(uuid)
-- md5_raw=5eb4689ab87f088a58683aa9203a5e68 md5_norm=5eb4689ab87f088a58683aa9203a5e68 execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _rate_limit_hit(text,text,uuid,integer,integer)
-- md5_raw=8fa760466f555cd9b9f59bcbaac7cf26 md5_norm=8fa760466f555cd9b9f59bcbaac7cf26 execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _sha256_hex(text)
-- md5_raw=e05a4995c2b66c2f254a2f9d63b06e61 md5_norm=e05a4995c2b66c2f254a2f9d63b06e61 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._sha256_hex(p_value text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT CASE WHEN p_value IS NULL THEN NULL ELSE encode(extensions.digest(p_value, 'sha256'), 'hex') END;
$function$
;

-- ===== FUNCTION _store_role_defaults(text)
-- md5_raw=7d4d526f651cbcd050dd55f856c5da3d md5_norm=7d4d526f651cbcd050dd55f856c5da3d execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT CASE p_role
 WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter','pdv_sell','pdv_discount','pdv_price_override']
 WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','pdv_sell','pdv_discount','pdv_price_override']
 WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables','pdv_sell','pdv_discount']
 WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
 WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
 WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
 WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
 WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
$function$
;

-- ===== FUNCTION _store_tool_enabled(uuid,text)
-- md5_raw=5523ace5a909ddd2731a67b463836573 md5_norm=5523ace5a909ddd2731a67b463836573 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._store_tool_enabled(p_tenant uuid, p_tool text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT COALESCE((SELECT s.enabled FROM public.store_tools s WHERE s.tenant_id=p_tenant AND s.tool=p_tool),false);
$function$
;

-- ===== FUNCTION _store_user_permission(uuid,uuid,text)
-- md5_raw=0d7ca007867afe09eed48ac2fcff3429 md5_norm=0d7ca007867afe09eed48ac2fcff3429 execute=service_role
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

-- ===== FUNCTION _tenant_role_of_caller(uuid)
-- md5_raw=6173fc14e5f85d500df411a6c811cbd6 md5_norm=6173fc14e5f85d500df411a6c811cbd6 execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _totem_design_default()
-- md5_raw=9e42d596f40fc30d71364a60930535ad md5_norm=9e42d596f40fc30d71364a60930535ad execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _totem_design_valid(jsonb)
-- md5_raw=53db3c5a8814e4529c07b9c9e2446373 md5_norm=53db3c5a8814e4529c07b9c9e2446373 execute=authenticated,service_role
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

-- ===== FUNCTION _totem_design_write_guard()
-- md5_raw=ef277662577c5bb4bed5b6678d81d856 md5_norm=ef277662577c5bb4bed5b6678d81d856 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._totem_design_write_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF (TG_OP = 'INSERT' AND NEW.totem_design IS NOT NULL)
     OR (TG_OP = 'UPDATE' AND NEW.totem_design IS DISTINCT FROM OLD.totem_design) THEN
    IF NOT public._totem_manager(NEW.tenant_id) THEN
      RAISE EXCEPTION 'FORBIDDEN: somente dono ou gerente altera o design do totem.' USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN NEW;
END $function$
;

-- ===== FUNCTION _totem_require_manager(uuid)
-- md5_raw=969c84cc2ca4f3b7a9ce6d537444da0f md5_norm=969c84cc2ca4f3b7a9ce6d537444da0f execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._totem_require_manager(p_tenant uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT public._totem_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente dono ou gerente gerencia o totem.' USING ERRCODE='42501';
  END IF;
END $function$
;

-- ===== FUNCTION get_totem_design(uuid)
-- md5_raw=f9dd261c244a3e2c033a71ee5416d31c md5_norm=f9dd261c244a3e2c033a71ee5416d31c execute=authenticated
CREATE OR REPLACE FUNCTION public.get_totem_design(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM public._totem_require_manager(p_tenant);
  RETURN public._channel_totem_design(p_tenant);
END $function$
;

-- ===== FUNCTION has_store_permission(uuid,text)
-- md5_raw=03a05644eb43ea278e2d8e56b43894d9 md5_norm=03a05644eb43ea278e2d8e56b43894d9 execute=authenticated
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$
;

-- ===== FUNCTION has_tenant_scoped_role(uuid,text[])
-- md5_raw=15c4e1ca78a5ee394deaaddf4fc8bbd6 md5_norm=15c4e1ca78a5ee394deaaddf4fc8bbd6 execute=authenticated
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

-- ===== FUNCTION set_totem_design(uuid,jsonb)
-- md5_raw=141472f89e5a07af5d395d0e8ea677d4 md5_norm=141472f89e5a07af5d395d0e8ea677d4 execute=authenticated
CREATE OR REPLACE FUNCTION public.set_totem_design(p_tenant uuid, p_cfg jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM public._totem_require_manager(p_tenant);
  
 IF NOT public._totem_design_valid(p_cfg) OR (COALESCE(p_cfg->>'followApp','false')<>'true' AND EXISTS(
  SELECT 1 FROM (VALUES
   ('sidebarCardText','sidebarCardBg'),('sidebarCardActiveText','sidebarCardActiveBg'),
   ('productCardText','productCardBg'),('productPrice','productCardBg'),('addButtonText','addButtonBg'),
   ('orderPanelText','orderPanelBg'),('checkoutButtonText','checkoutButtonBg')
  ) pairs(fg,bg) WHERE public._channel_contrast(p_cfg->'colors'->>fg,p_cfg->'colors'->>bg)<4.5)) THEN

    RAISE EXCEPTION 'INVALID_TOTEM_DESIGN: confira o tema, o raio e as cores em hexadecimal (#RRGGBB).' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.tenant_settings(tenant_id, totem_design, address, phone_whatsapp)
  VALUES (p_tenant, p_cfg, '', '')
  ON CONFLICT (tenant_id) DO UPDATE SET totem_design = EXCLUDED.totem_design;
  RETURN p_cfg;
END $function$
;

