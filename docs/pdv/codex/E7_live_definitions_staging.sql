-- E7 — definições VIVAS do staging (xpplivujnumamospioto), lidas em 2026-12-12 após E6 (pos_sale_v3) aplicada.
-- Somente leitura/referência. NÃO executar. Fonte da verdade para qualquer patch guardado da E7.
-- Regra CRLF: produção pode ter as MESMAS funções com \r\n. Compare sempre md5(replace(pg_get_functiondef(oid), E'\r','')) (valor md5_norm).
-- Cada função: assinatura | md5 bruto | md5 normalizado (sem \r) | EXECUTE para.

-- ===== FUNCTION _auth_provision_ticket_consume(uuid,text,jsonb)
-- md5_raw=032e9fd4afe77c89d3f9fca6ec7e2d09 md5_norm=032e9fd4afe77c89d3f9fca6ec7e2d09 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._auth_provision_ticket_consume(p_user uuid, p_email text, p_meta jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_raw text := coalesce(p_meta->>'provision_ticket', ''); v_hit uuid;
BEGIN
  IF p_user IS NULL OR v_raw !~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN RETURN false; END IF;
  UPDATE public.auth_provision_tickets k SET used_at = now(), used_by = p_user
   WHERE k.id = v_raw::uuid AND k.used_at IS NULL AND k.expires_at > now()
     AND k.email = lower(btrim(coalesce(p_email, '')))
     AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = k.tenant_id)
  RETURNING k.id INTO v_hit;
  RETURN v_hit IS NOT NULL;
END $function$
;

-- ===== FUNCTION _pdv_can_view_cash(uuid,uuid)
-- md5_raw=6146a7ac5868c9a771cb52d461105434 md5_norm=6146a7ac5868c9a771cb52d461105434 execute=authenticated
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

-- ===== FUNCTION _pdv_cash_session_json(uuid)
-- md5_raw=82be9ee5452f24994db6a280e7345201 md5_norm=82be9ee5452f24994db6a280e7345201 execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_client_ip_hash()
-- md5_raw=d7b7c03d1c62767c51cc4228403b0b88 md5_norm=d7b7c03d1c62767c51cc4228403b0b88 execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_device_by_token(text)
-- md5_raw=e6c7f976171b491ad850f7c77215eb5d md5_norm=e6c7f976171b491ad850f7c77215eb5d execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_new_code()
-- md5_raw=ccf2773a9cc71abbec31396a02e24516 md5_norm=ccf2773a9cc71abbec31396a02e24516 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._pdv_new_code()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ'; b bytea := extensions.gen_random_bytes(8); r text := ''; i int;
BEGIN
  FOR i IN 0..7 LOOP r := r || substr(a, (get_byte(b, i) % length(a)) + 1, 1); END LOOP;
  RETURN r;
END $function$
;

-- ===== FUNCTION _pdv_operator_name(uuid,uuid)
-- md5_raw=e003aac862fa1da5c876d2d517e1886b md5_norm=e003aac862fa1da5c876d2d517e1886b execute=(nenhum de anon/authenticated/service_role)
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

-- ===== FUNCTION _pdv_token_hash(text)
-- md5_raw=81dae70bbadb771dc39405a762fa3bd6 md5_norm=81dae70bbadb771dc39405a762fa3bd6 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._pdv_token_hash(p_token text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN p_token IS NOT NULL AND p_token ~ '^[0-9a-f]{64}$' THEN public._sha256_hex('pdv-device:' || p_token) END;
$function$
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

-- ===== FUNCTION _staff_pin_is_acceptable(text)
-- md5_raw=38c9bd1b88adcc2e3e4e84a8204e89c7 md5_norm=38c9bd1b88adcc2e3e4e84a8204e89c7 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._staff_pin_is_acceptable(p_pin text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT p_pin ~ '^[0-9]{4,6}$'
     AND p_pin !~ '^(.)\1+$'
     AND position(p_pin IN '0123456789') = 0
     AND position(p_pin IN '9876543210') = 0;
$function$
;

-- ===== FUNCTION _staff_synthetic_email(uuid,text)
-- md5_raw=2cb395a35c32ba5ed172310df8b2ca9b md5_norm=2cb395a35c32ba5ed172310df8b2ca9b execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._staff_synthetic_email(p_tenant uuid, p_username text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT lower(btrim(p_username)) || '.' || t.slug || '@staff.deliverychannel.local'
  FROM public.tenants t WHERE t.id = p_tenant;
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

-- ===== FUNCTION auth_provision_ticket_issue(uuid,text,text,uuid)
-- md5_raw=b580abdce98447e1fa8a7c3fdfafcbc2 md5_norm=b580abdce98447e1fa8a7c3fdfafcbc2 execute=service_role
CREATE OR REPLACE FUNCTION public.auth_provision_ticket_issue(p_tenant uuid, p_kind text, p_email text, p_actor uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_slug text; v_email text := lower(btrim(coalesce(p_email, ''))); v_suffix text; v_local text; v_id uuid;
BEGIN
  IF p_kind NOT IN ('STAFF','WAITER') OR p_tenant IS NULL OR p_actor IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: tíquete inválido.' USING ERRCODE = '22023';
  END IF;
  SELECT t.slug INTO v_slug FROM public.tenants t WHERE t.id = p_tenant;
  IF v_slug IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: loja não encontrada.' USING ERRCODE = 'P0002'; END IF;
  IF NOT public._store_user_permission(p_actor, p_tenant, 'manage_team') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para gerenciar a equipe.' USING ERRCODE = '42501';
  END IF;
  v_suffix := '.' || lower(v_slug) || '@' || CASE p_kind WHEN 'STAFF' THEN 'staff' ELSE 'garcom' END || '.deliverychannel.local';
  IF length(v_email) <= length(v_suffix) OR right(v_email, length(v_suffix)) <> v_suffix THEN
    RAISE EXCEPTION 'IDENTITY_CONFLICT: e-mail não pertence a esta loja.' USING ERRCODE = '22023';
  END IF;
  v_local := left(v_email, length(v_email) - length(v_suffix));
  IF v_local !~ '^[a-z0-9][a-z0-9._-]{2,31}$' THEN
    RAISE EXCEPTION 'INVALID_INPUT: usuário inválido.' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM public.auth_provision_tickets k
       WHERE k.tenant_id = p_tenant AND k.used_at IS NULL AND k.expires_at > now()) >= 20 THEN
    RAISE EXCEPTION 'RATE_LIMITED: muitos cadastros em andamento. Tente em instantes.' USING ERRCODE = '54000';
  END IF;
  INSERT INTO public.auth_provision_tickets(tenant_id, kind, email, created_by)
  VALUES (p_tenant, p_kind, v_email, p_actor) RETURNING id INTO v_id;
  RETURN v_id;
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

-- ===== FUNCTION kitchen_unlock(text)
-- md5_raw=d03976c248ccdf2f584640a43c51d7e9 md5_norm=d03976c248ccdf2f584640a43c51d7e9 execute=authenticated
CREATE OR REPLACE FUNCTION public.kitchen_unlock(p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.kitchen_devices; v_hash text; v_until timestamptz := now() + interval '12 hours';
BEGIN
    d := public._kitchen_device_of_caller();
    IF d.id IS NULL THEN RAISE EXCEPTION 'KITCHEN_DEVICE_REVOKED: este aparelho foi desconectado pela loja.' USING ERRCODE = '42501'; END IF;
    IF NOT public._rate_limit_hit('kitchen_pin', d.id::text, d.tenant_id, 5, 300) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas tentativas; aguarde 5 minutos.';
    END IF;
    SELECT pin_hash INTO v_hash FROM public.kitchen_settings WHERE tenant_id = d.tenant_id;
    IF v_hash IS NOT NULL AND extensions.crypt(COALESCE(p_pin, ''), v_hash) <> v_hash THEN
        RAISE EXCEPTION 'PIN_INVALID: PIN incorreto.';
    END IF;
    UPDATE public.kitchen_devices SET unlocked_until = v_until WHERE id = d.id;
    RETURN jsonb_build_object('unlocked_until', v_until);
END;
$function$
;

-- ===== FUNCTION pdv_create_pairing_code(uuid,text,uuid,text)
-- md5_raw=a3b354de8b267f324dbc1c5c727095fb md5_norm=a3b354de8b267f324dbc1c5c727095fb execute=authenticated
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

-- ===== FUNCTION pdv_device_context(text)
-- md5_raw=671f7e71dd6e99d21e39c81ef7acf7c3 md5_norm=671f7e71dd6e99d21e39c81ef7acf7c3 execute=anon,authenticated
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

-- ===== FUNCTION pdv_list_cash_sessions(uuid,text,integer)
-- md5_raw=80287925863ec5ff3cb2fdc37f89aea0 md5_norm=80287925863ec5ff3cb2fdc37f89aea0 execute=authenticated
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

-- ===== FUNCTION pdv_list_devices(uuid)
-- md5_raw=9e12ffdb5d213e809b2516c2d24abaeb md5_norm=9e12ffdb5d213e809b2516c2d24abaeb execute=authenticated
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

-- ===== FUNCTION pdv_list_registers(uuid)
-- md5_raw=60d3beb70be5d2794ad8970da52b4fd6 md5_norm=60d3beb70be5d2794ad8970da52b4fd6 execute=authenticated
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

-- ===== FUNCTION pdv_my_cash_session(text)
-- md5_raw=62ef9d2ee6e0738c6f1c47cc98a85b71 md5_norm=62ef9d2ee6e0738c6f1c47cc98a85b71 execute=authenticated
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

-- ===== FUNCTION pdv_open_cash_session(text,numeric,uuid)
-- md5_raw=fa1449b335821357bca66245100439a5 md5_norm=fa1449b335821357bca66245100439a5 execute=authenticated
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

-- ===== FUNCTION pdv_redeem_pairing_code(text,text,text)
-- md5_raw=a28dc5b7879e6969dc94e6cbd537538a md5_norm=a28dc5b7879e6969dc94e6cbd537538a execute=anon,authenticated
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

-- ===== FUNCTION pdv_revoke_device(uuid)
-- md5_raw=e17f303fb011a22845e96917cf7c1733 md5_norm=e17f303fb011a22845e96917cf7c1733 execute=authenticated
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

-- ===== FUNCTION pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean)
-- md5_raw=47dacc4928c9331a285de67085f94cac md5_norm=47dacc4928c9331a285de67085f94cac execute=authenticated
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

-- ===== FUNCTION pdv_set_device_register(uuid,uuid)
-- md5_raw=d401956e5789d520b77ab560c71d6ab6 md5_norm=d401956e5789d520b77ab560c71d6ab6 execute=authenticated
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

-- ===== FUNCTION pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)
-- md5_raw=2ad622d8e99c97c013b66456b480ae55 md5_norm=2ad622d8e99c97c013b66456b480ae55 execute=authenticated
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

-- ===== FUNCTION staff_assert_member(uuid,uuid)
-- md5_raw=9ec5b159145064b83a331a666ca7325b md5_norm=9ec5b159145064b83a331a666ca7325b execute=service_role
CREATE OR REPLACE FUNCTION public.staff_assert_member(p_tenant uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.role_id = sp.role
    JOIN public.tenants t ON t.id = sp.tenant_id AND t.status = 'ACTIVE'
    JOIN auth.users a ON a.id = sp.user_id
    WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.source = 'STAFF'
      AND lower(a.email) = sp.username || '.' || t.slug || '@staff.deliverychannel.local'
      AND a.raw_app_meta_data->>'staff_tenant_id' = p_tenant::text
      AND NOT EXISTS (SELECT 1 FROM public.tenant_users o WHERE o.user_id = p_user AND o.tenant_id IS DISTINCT FROM p_tenant));
$function$
;

-- ===== FUNCTION staff_can_manage(uuid,uuid,uuid)
-- md5_raw=e9c1e41350797dde9cb73e5f2c1607f3 md5_norm=e9c1e41350797dde9cb73e5f2c1607f3 execute=service_role
CREATE OR REPLACE FUNCTION public.staff_can_manage(p_tenant uuid, p_user uuid, p_actor uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT COALESCE((SELECT public._staff_actor_can_manage_role(p_actor, p_tenant, sp.role)
                   FROM public.staff_profiles sp
                   WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.source = 'STAFF'), false);
$function$
;

-- ===== FUNCTION staff_clear_pin(uuid,uuid)
-- md5_raw=27c0f2f82e06b61baed541f304d7acef md5_norm=27c0f2f82e06b61baed541f304d7acef execute=authenticated
CREATE OR REPLACE FUNCTION public.staff_clear_pin(p_tenant uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_role text; v_actor uuid := auth.uid();
BEGIN
  SELECT sp.role INTO v_role FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user;
  IF v_actor IS NULL OR v_role IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: funcionário não encontrado.' USING ERRCODE = 'P0002'; END IF;
  IF v_actor <> p_user AND NOT (
       (v_role = 'WAITER' AND public._store_user_permission(v_actor, p_tenant, 'manage_team'))
       OR public._staff_actor_can_manage_role(v_actor, p_tenant, v_role)) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para remover este PIN.' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.staff_pins WHERE tenant_id = p_tenant AND user_id = p_user;
END $function$
;

-- ===== FUNCTION staff_list(uuid)
-- md5_raw=474e3d30ab78fb8fa67c79aea64f46aa md5_norm=474e3d30ab78fb8fa67c79aea64f46aa execute=authenticated
CREATE OR REPLACE FUNCTION public.staff_list(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT public.has_store_permission(p_tenant, 'manage_team') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para ver a equipe.' USING ERRCODE = '42501';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'user_id', sp.user_id, 'username', sp.username,
      'display_name', COALESCE(NULLIF(btrim(u.name), ''), sp.display_name),
      'role', sp.role, 'phone', sp.phone, 'avatar_url', sp.avatar_url, 'shift_label', sp.shift_label,
      'source', sp.source,
      'active', sp.active AND COALESCE(tu.status = 'ACTIVE', false),
      'has_pin', EXISTS (SELECT 1 FROM public.staff_pins p WHERE p.tenant_id = sp.tenant_id AND p.user_id = sp.user_id),
      'last_login_at', sp.last_login_at, 'created_at', sp.created_at)
      ORDER BY (sp.active AND COALESCE(tu.status = 'ACTIVE', false)) DESC, lower(COALESCE(NULLIF(btrim(u.name), ''), sp.display_name)))
    FROM public.staff_profiles sp
    LEFT JOIN public.users u ON u.id = sp.user_id
    LEFT JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id
    WHERE sp.tenant_id = p_tenant), '[]'::jsonb);
END $function$
;

-- ===== FUNCTION staff_login_check(text,text,text)
-- md5_raw=5a4aab4e55e18d8ce94bd05617069afb md5_norm=5a4aab4e55e18d8ce94bd05617069afb execute=service_role
CREATE OR REPLACE FUNCTION public.staff_login_check(p_slug text, p_username text, p_ip_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_slug text := lower(btrim(COALESCE(p_slug,'')));
  v_user text := lower(btrim(COALESCE(p_username,'')));
  v_tenant uuid; v_subject text; v_row record;
BEGIN
  SELECT t.id INTO v_tenant FROM public.tenants t WHERE t.slug = v_slug AND t.status = 'ACTIVE';
  v_subject := public._sha256_hex(v_slug || '|' || v_user);
  IF NOT public._rate_limit_hit('staff_login_ip', public._sha256_hex(v_subject || '|' || COALESCE(p_ip_hash,'-')), v_tenant, 5, 60)
     OR NOT public._rate_limit_hit('staff_login_user', v_subject, v_tenant, 20, 600) THEN
    RETURN jsonb_build_object('allowed', false, 'reason', 'RATE_LIMITED');
  END IF;
  SELECT sp.user_id, sp.tenant_id, a.email INTO v_row
    FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
    JOIN auth.users a ON a.id = sp.user_id
   WHERE sp.tenant_id = v_tenant AND sp.username = v_user AND sp.active;
  IF v_row.user_id IS NULL THEN RETURN jsonb_build_object('allowed', false); END IF;
  RETURN jsonb_build_object('allowed', true, 'tenant_id', v_row.tenant_id, 'user_id', v_row.user_id, 'email', lower(v_row.email));
END $function$
;

-- ===== FUNCTION staff_mark_login(uuid,uuid)
-- md5_raw=588d3e42145728f0f1ebf474acdd1071 md5_norm=588d3e42145728f0f1ebf474acdd1071 execute=service_role
CREATE OR REPLACE FUNCTION public.staff_mark_login(p_tenant uuid, p_user uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  UPDATE public.staff_profiles SET last_login_at = now() WHERE tenant_id = p_tenant AND user_id = p_user;
$function$
;

-- ===== FUNCTION staff_reusable_identity(uuid,text)
-- md5_raw=ab7be6d892a70bed4e33a4f1ef58c3b6 md5_norm=ab7be6d892a70bed4e33a4f1ef58c3b6 execute=service_role
CREATE OR REPLACE FUNCTION public.staff_reusable_identity(p_tenant uuid, p_username text)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_user uuid; v_email text;
BEGIN
  IF lower(btrim(COALESCE(p_username,''))) !~ '^[a-z0-9][a-z0-9._-]{2,31}$' THEN RETURN NULL; END IF;
  v_email := public._staff_synthetic_email(p_tenant, p_username);
  IF v_email IS NULL THEN RETURN NULL; END IF;
  SELECT a.id INTO v_user FROM auth.users a
   WHERE lower(a.email) = v_email AND a.raw_app_meta_data->>'staff_tenant_id' = p_tenant::text
     AND NOT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = a.id AND tu.tenant_id IS DISTINCT FROM p_tenant)
     AND NOT EXISTS (SELECT 1 FROM public.staff_profiles sp WHERE sp.user_id = a.id);
  RETURN v_user;
END $function$
;

-- ===== FUNCTION staff_set_pin(uuid,uuid,text)
-- md5_raw=0dd33ecf4e28afa35eb41ad023fce41c md5_norm=0dd33ecf4e28afa35eb41ad023fce41c execute=authenticated
CREATE OR REPLACE FUNCTION public.staff_set_pin(p_tenant uuid, p_user uuid, p_pin text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_role text; v_actor uuid := auth.uid();
BEGIN
  SELECT sp.role INTO v_role FROM public.staff_profiles sp
   JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
   WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.active;
  IF v_actor IS NULL OR v_role IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: funcionário não encontrado.' USING ERRCODE = 'P0002'; END IF;
  IF v_actor <> p_user AND NOT (
       (v_role = 'WAITER' AND public._store_user_permission(v_actor, p_tenant, 'manage_team'))
       OR public._staff_actor_can_manage_role(v_actor, p_tenant, v_role)) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para definir este PIN.' USING ERRCODE = '42501';
  END IF;
  IF p_pin IS NULL OR NOT public._staff_pin_is_acceptable(p_pin) THEN
    RAISE EXCEPTION 'WEAK_PIN: use 4 a 6 dígitos, sem sequência (1234) nem repetição (1111).' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.staff_pins (tenant_id, user_id, pin_hash, failed_attempts, locked_until, updated_by, updated_at)
  VALUES (p_tenant, p_user, extensions.crypt(p_pin, extensions.gen_salt('bf', 8)), 0, NULL, v_actor, now())
  ON CONFLICT (tenant_id, user_id) DO UPDATE
    SET pin_hash = EXCLUDED.pin_hash, failed_attempts = 0, locked_until = NULL, updated_by = v_actor, updated_at = now();
END $function$
;

-- ===== FUNCTION staff_username_state(uuid,text)
-- md5_raw=10bb816f51c793844727498785b1de82 md5_norm=10bb816f51c793844727498785b1de82 execute=service_role
CREATE OR REPLACE FUNCTION public.staff_username_state(p_tenant uuid, p_username text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT COALESCE(
    (SELECT jsonb_build_object(
        'state', CASE WHEN sp.source <> 'STAFF' THEN 'TAKEN' WHEN sp.active THEN 'ACTIVE' ELSE 'INACTIVE' END,
        'user_id', sp.user_id)
     FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.username = lower(btrim(p_username))),
    CASE WHEN EXISTS (SELECT 1 FROM public.waiter_profiles wp WHERE wp.tenant_id = p_tenant AND wp.username = lower(btrim(p_username)))
         THEN jsonb_build_object('state', 'TAKEN') ELSE jsonb_build_object('state', 'FREE') END);
$function$
;

-- ===== FUNCTION staff_verify_pin(uuid,text,text)
-- md5_raw=4d49be943b33f08d866acc4880277e74 md5_norm=4d49be943b33f08d866acc4880277e74 execute=authenticated
CREATE OR REPLACE FUNCTION public.staff_verify_pin(p_tenant uuid, p_username text, p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_actor uuid := auth.uid(); v_sp record; v_pin record;
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id = tu.tenant_id
       WHERE tu.tenant_id = p_tenant AND tu.user_id = v_actor AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem acesso a esta loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._rate_limit_hit('staff_pin_actor', v_actor::text || '|' || p_tenant::text, p_tenant, 30, 300) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'RATE_LIMITED');
  END IF;
  SELECT sp.user_id, sp.role, COALESCE(NULLIF(btrim(u.name), ''), sp.display_name) AS name INTO v_sp
    FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
    LEFT JOIN public.users u ON u.id = sp.user_id
   WHERE sp.tenant_id = p_tenant AND sp.username = lower(btrim(COALESCE(p_username,''))) AND sp.active;
  IF v_sp.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'INVALID'); END IF;
  SELECT * INTO v_pin FROM public.staff_pins p WHERE p.tenant_id = p_tenant AND p.user_id = v_sp.user_id FOR UPDATE;
  IF v_pin.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'INVALID'); END IF;
  IF v_pin.locked_until IS NOT NULL AND v_pin.locked_until > now() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'LOCKED', 'locked_until', v_pin.locked_until);
  END IF;
  IF p_pin IS NOT NULL AND extensions.crypt(p_pin, v_pin.pin_hash) = v_pin.pin_hash THEN
    UPDATE public.staff_pins SET failed_attempts = 0, locked_until = NULL WHERE tenant_id = p_tenant AND user_id = v_sp.user_id;
    RETURN jsonb_build_object('ok', true, 'user_id', v_sp.user_id, 'role', v_sp.role, 'display_name', v_sp.name);
  END IF;
  UPDATE public.staff_pins
     SET failed_attempts = failed_attempts + 1,
         locked_until = CASE WHEN failed_attempts + 1 >= 5 THEN now() + interval '5 minutes' ELSE locked_until END
   WHERE tenant_id = p_tenant AND user_id = v_sp.user_id;
  RETURN jsonb_build_object('ok', false, 'reason', CASE WHEN v_pin.failed_attempts + 1 >= 5 THEN 'LOCKED' ELSE 'INVALID' END);
END $function$
;

-- ===== TABLE public.kitchen_devices (RLS ON; grants: service_role:REFERENCES, service_role:TRIGGER, service_role:TRUNCATE)
-- CREATE TABLE public.kitchen_devices (
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--   tenant_id uuid NOT NULL,
--   user_id uuid NOT NULL,
--   name text NOT NULL,
--   user_agent text,
--   created_by uuid,
--   created_at timestamp with time zone NOT NULL DEFAULT now(),
--   last_seen_at timestamp with time zone,
--   unlocked_until timestamp with time zone,
--   revoked_at timestamp with time zone,
--   revoked_by uuid
-- );
-- CONSTRAINT kitchen_devices_name_check CHECK (((length(name) >= 1) AND (length(name) <= 40)));
-- CONSTRAINT kitchen_devices_pkey PRIMARY KEY (id);
-- CONSTRAINT kitchen_devices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;
-- CONSTRAINT kitchen_devices_user_agent_check CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)));
-- CONSTRAINT kitchen_devices_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
-- CONSTRAINT kitchen_devices_user_id_key UNIQUE (user_id)
-- CREATE UNIQUE INDEX kitchen_devices_pkey ON public.kitchen_devices USING btree (id);
-- CREATE UNIQUE INDEX kitchen_devices_user_id_key ON public.kitchen_devices USING btree (user_id);
-- CREATE INDEX ix_kitchen_devices_tenant ON public.kitchen_devices USING btree (tenant_id)
-- 

-- ===== TABLE public.pdv_cash_sessions (RLS ON; grants: authenticated:SELECT, service_role:INSERT, service_role:SELECT, service_role:UPDATE)
-- CREATE TABLE public.pdv_cash_sessions (
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--   tenant_id uuid NOT NULL,
--   register_id uuid NOT NULL,
--   device_id uuid,
--   operator_id uuid NOT NULL,
--   status text NOT NULL DEFAULT 'OPEN'::text,
--   opening_float numeric(12,2) NOT NULL,
--   opened_at timestamp with time zone NOT NULL DEFAULT now(),
--   closed_at timestamp with time zone,
--   closed_by uuid,
--   close_mode text,
--   counted jsonb,
--   expected jsonb,
--   difference jsonb,
--   reconciled_by uuid,
--   reconciled_at timestamp with time zone,
--   notes text
-- );
-- CONSTRAINT pdv_cash_sessions_check CHECK (((status = 'OPEN'::text) = (closed_at IS NULL)));
-- CONSTRAINT pdv_cash_sessions_close_mode_check CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text]))));
-- CONSTRAINT pdv_cash_sessions_counted_check CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text)));
-- CONSTRAINT pdv_cash_sessions_device_id_fkey FOREIGN KEY (device_id) REFERENCES pdv_devices(id);
-- CONSTRAINT pdv_cash_sessions_difference_check CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text)));
-- CONSTRAINT pdv_cash_sessions_expected_check CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text)));
-- CONSTRAINT pdv_cash_sessions_notes_check CHECK (((notes IS NULL) OR (length(notes) <= 1000)));
-- CONSTRAINT pdv_cash_sessions_opening_float_check CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric)));
-- CONSTRAINT pdv_cash_sessions_pkey PRIMARY KEY (id);
-- CONSTRAINT pdv_cash_sessions_status_check CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text])));
-- CONSTRAINT pdv_cash_sessions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);
-- CONSTRAINT pdv_cash_sessions_tenant_id_id_key UNIQUE (tenant_id, id);
-- CONSTRAINT pdv_cash_sessions_tenant_id_register_id_fkey FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
-- CREATE UNIQUE INDEX pdv_cash_sessions_pkey ON public.pdv_cash_sessions USING btree (id);
-- CREATE UNIQUE INDEX pdv_cash_sessions_tenant_id_id_key ON public.pdv_cash_sessions USING btree (tenant_id, id);
-- CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions USING btree (tenant_id, operator_id) WHERE (status = 'OPEN'::text);
-- CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions USING btree (register_id) WHERE (status = 'OPEN'::text);
-- CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions USING btree (tenant_id, status, opened_at DESC)
-- POLICY pdv_cash_sessions_read r USING (_pdv_can_view_cash(tenant_id, operator_id)) CHECK ()

-- ===== TABLE public.pdv_devices (RLS ON; grants: service_role:DELETE, service_role:INSERT, service_role:REFERENCES, service_role:SELECT, service_role:TRIGGER, service_role:TRUNCATE, service_role:UPDATE)
-- CREATE TABLE public.pdv_devices (
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--   tenant_id uuid NOT NULL,
--   register_id uuid,
--   kind text NOT NULL,
--   name text NOT NULL,
--   token_hash text NOT NULL,
--   user_agent text,
--   created_by uuid,
--   created_at timestamp with time zone NOT NULL DEFAULT now(),
--   last_seen_at timestamp with time zone,
--   revoked_at timestamp with time zone,
--   revoked_by uuid
-- );
-- CONSTRAINT pdv_devices_kind_check CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])));
-- CONSTRAINT pdv_devices_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)));
-- CONSTRAINT pdv_devices_pkey PRIMARY KEY (id);
-- CONSTRAINT pdv_devices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;
-- CONSTRAINT pdv_devices_tenant_id_register_id_fkey FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id);
-- CONSTRAINT pdv_devices_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text));
-- CONSTRAINT pdv_devices_token_hash_key UNIQUE (token_hash);
-- CONSTRAINT pdv_devices_user_agent_check CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)))
-- CREATE UNIQUE INDEX pdv_devices_pkey ON public.pdv_devices USING btree (id);
-- CREATE UNIQUE INDEX pdv_devices_token_hash_key ON public.pdv_devices USING btree (token_hash);
-- CREATE INDEX pdv_devices_tenant_idx ON public.pdv_devices USING btree (tenant_id, revoked_at)
-- 

-- ===== TABLE public.pdv_pairing_codes (RLS ON; grants: service_role:DELETE, service_role:INSERT, service_role:REFERENCES, service_role:SELECT, service_role:TRIGGER, service_role:TRUNCATE, service_role:UPDATE)
-- CREATE TABLE public.pdv_pairing_codes (
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--   tenant_id uuid NOT NULL,
--   code_hash text NOT NULL,
--   kind text NOT NULL,
--   register_id uuid,
--   device_name text,
--   created_by uuid NOT NULL,
--   created_at timestamp with time zone NOT NULL DEFAULT now(),
--   expires_at timestamp with time zone NOT NULL,
--   used_at timestamp with time zone,
--   used_by_device uuid
-- );
-- CONSTRAINT pdv_pairing_codes_code_hash_check CHECK ((code_hash ~ '^[0-9a-f]{64}$'::text));
-- CONSTRAINT pdv_pairing_codes_code_hash_key UNIQUE (code_hash);
-- CONSTRAINT pdv_pairing_codes_device_name_check CHECK (((device_name IS NULL) OR ((length(btrim(device_name)) >= 1) AND (length(btrim(device_name)) <= 40))));
-- CONSTRAINT pdv_pairing_codes_kind_check CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])));
-- CONSTRAINT pdv_pairing_codes_pkey PRIMARY KEY (id);
-- CONSTRAINT pdv_pairing_codes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;
-- CONSTRAINT pdv_pairing_codes_tenant_id_register_id_fkey FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id);
-- CONSTRAINT pdv_pairing_codes_used_by_device_fkey FOREIGN KEY (used_by_device) REFERENCES pdv_devices(id)
-- CREATE UNIQUE INDEX pdv_pairing_codes_pkey ON public.pdv_pairing_codes USING btree (id);
-- CREATE UNIQUE INDEX pdv_pairing_codes_code_hash_key ON public.pdv_pairing_codes USING btree (code_hash);
-- CREATE INDEX pdv_pairing_codes_tenant_idx ON public.pdv_pairing_codes USING btree (tenant_id, expires_at) WHERE (used_at IS NULL)
-- 

-- ===== TABLE public.pdv_registers (RLS ON; grants: service_role:DELETE, service_role:INSERT, service_role:REFERENCES, service_role:SELECT, service_role:TRIGGER, service_role:TRUNCATE, service_role:UPDATE)
-- CREATE TABLE public.pdv_registers (
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--   tenant_id uuid NOT NULL,
--   number integer NOT NULL,
--   name text NOT NULL,
--   active boolean NOT NULL DEFAULT true,
--   scale_enabled boolean NOT NULL DEFAULT false,
--   scale_protocol text NOT NULL DEFAULT 'NONE'::text,
--   scale_baud integer NOT NULL DEFAULT 9600,
--   customer_display_enabled boolean NOT NULL DEFAULT false,
--   printer jsonb NOT NULL DEFAULT '{}'::jsonb,
--   created_by uuid,
--   created_at timestamp with time zone NOT NULL DEFAULT now(),
--   updated_at timestamp with time zone NOT NULL DEFAULT now()
-- );
-- CONSTRAINT pdv_registers_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)));
-- CONSTRAINT pdv_registers_number_check CHECK (((number >= 1) AND (number <= 999)));
-- CONSTRAINT pdv_registers_pkey PRIMARY KEY (id);
-- CONSTRAINT pdv_registers_printer_check CHECK (((jsonb_typeof(printer) = 'object'::text) AND (length((printer)::text) <= 4000)));
-- CONSTRAINT pdv_registers_scale_baud_check CHECK ((scale_baud = ANY (ARRAY[2400, 4800, 9600, 19200])));
-- CONSTRAINT pdv_registers_scale_protocol_check CHECK ((scale_protocol = ANY (ARRAY['NONE'::text, 'TOLEDO_PRT'::text, 'FILIZOLA'::text, 'ELGIN_DP'::text])));
-- CONSTRAINT pdv_registers_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;
-- CONSTRAINT pdv_registers_tenant_id_id_key UNIQUE (tenant_id, id);
-- CONSTRAINT pdv_registers_tenant_id_number_key UNIQUE (tenant_id, number)
-- CREATE UNIQUE INDEX pdv_registers_pkey ON public.pdv_registers USING btree (id);
-- CREATE UNIQUE INDEX pdv_registers_tenant_id_number_key ON public.pdv_registers USING btree (tenant_id, number);
-- CREATE UNIQUE INDEX pdv_registers_tenant_id_id_key ON public.pdv_registers USING btree (tenant_id, id)
-- 

-- ===== TABLE public.staff_pins (RLS ON; grants: service_role:REFERENCES, service_role:TRIGGER, service_role:TRUNCATE)
-- CREATE TABLE public.staff_pins (
--   tenant_id uuid NOT NULL,
--   user_id uuid NOT NULL,
--   pin_hash text NOT NULL,
--   failed_attempts integer NOT NULL DEFAULT 0,
--   locked_until timestamp with time zone,
--   updated_by uuid,
--   updated_at timestamp with time zone NOT NULL DEFAULT now()
-- );
-- CONSTRAINT staff_pins_failed_attempts_check CHECK ((failed_attempts >= 0));
-- CONSTRAINT staff_pins_pkey PRIMARY KEY (tenant_id, user_id);
-- CONSTRAINT staff_pins_tenant_id_user_id_fkey FOREIGN KEY (tenant_id, user_id) REFERENCES staff_profiles(tenant_id, user_id) ON DELETE CASCADE
-- CREATE UNIQUE INDEX staff_pins_pkey ON public.staff_pins USING btree (tenant_id, user_id)
-- 

-- ===== TABLE public.staff_profiles (RLS ON; grants: authenticated:SELECT, service_role:REFERENCES, service_role:TRIGGER, service_role:TRUNCATE)
-- CREATE TABLE public.staff_profiles (
--   tenant_id uuid NOT NULL,
--   user_id uuid NOT NULL,
--   username text NOT NULL,
--   display_name text NOT NULL,
--   role text NOT NULL,
--   phone text,
--   avatar_url text,
--   shift_label text,
--   source text NOT NULL DEFAULT 'STAFF'::text,
--   active boolean NOT NULL DEFAULT true,
--   last_login_at timestamp with time zone,
--   created_by uuid,
--   created_at timestamp with time zone NOT NULL DEFAULT now(),
--   updated_at timestamp with time zone NOT NULL DEFAULT now()
-- );
-- CONSTRAINT staff_profiles_avatar_url_check CHECK (((avatar_url IS NULL) OR (length(avatar_url) <= 500)));
-- CONSTRAINT staff_profiles_created_by_fkey FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL;
-- CONSTRAINT staff_profiles_display_name_check CHECK (((length(btrim(display_name)) >= 2) AND (length(btrim(display_name)) <= 120)));
-- CONSTRAINT staff_profiles_phone_check CHECK (((phone IS NULL) OR ((length(btrim(phone)) >= 8) AND (length(btrim(phone)) <= 32))));
-- CONSTRAINT staff_profiles_pkey PRIMARY KEY (tenant_id, user_id);
-- CONSTRAINT staff_profiles_role_check CHECK ((role = ANY (ARRAY['MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'KITCHEN'::text, 'WAITER'::text])));
-- CONSTRAINT staff_profiles_shift_label_check CHECK (((shift_label IS NULL) OR ((length(btrim(shift_label)) >= 1) AND (length(btrim(shift_label)) <= 40))));
-- CONSTRAINT staff_profiles_source_check CHECK ((source = ANY (ARRAY['STAFF'::text, 'WAITER'::text])));
-- CONSTRAINT staff_profiles_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;
-- CONSTRAINT staff_profiles_tenant_id_username_key UNIQUE (tenant_id, username);
-- CONSTRAINT staff_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
-- CONSTRAINT staff_profiles_username_check CHECK ((username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'::text))
-- CREATE UNIQUE INDEX staff_profiles_pkey ON public.staff_profiles USING btree (tenant_id, user_id);
-- CREATE UNIQUE INDEX staff_profiles_tenant_id_username_key ON public.staff_profiles USING btree (tenant_id, username);
-- CREATE INDEX staff_profiles_tenant_active_idx ON public.staff_profiles USING btree (tenant_id, active);
-- CREATE INDEX staff_profiles_user_idx ON public.staff_profiles USING btree (user_id)
-- POLICY staff_profiles_read r USING (((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text))) CHECK ()

-- ===== TABLE public.store_role_permissions (RLS ON; grants: authenticated:SELECT, service_role:DELETE, service_role:INSERT, service_role:REFERENCES, service_role:SELECT, service_role:TRIGGER, service_role:TRUNCATE, service_role:UPDATE)
-- CREATE TABLE public.store_role_permissions (
--   tenant_id uuid NOT NULL,
--   role text NOT NULL,
--   permission text NOT NULL,
--   enabled boolean NOT NULL
-- );
-- CONSTRAINT store_role_permissions_check CHECK (((role <> 'OWNER'::text) OR enabled));
-- CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text])));
-- CONSTRAINT store_role_permissions_pkey PRIMARY KEY (tenant_id, role, permission);
-- CONSTRAINT store_role_permissions_role_check CHECK ((role = ANY (ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text, 'WAITER'::text, 'KITCHEN'::text])));
-- CONSTRAINT store_role_permissions_role_fkey FOREIGN KEY (role) REFERENCES roles(id);
-- CONSTRAINT store_role_permissions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
-- CREATE UNIQUE INDEX store_role_permissions_pkey ON public.store_role_permissions USING btree (tenant_id, role, permission)
-- POLICY entrega1_permissions_read r USING (has_store_permission(tenant_id, 'manage_team'::text)) CHECK ()

-- ===== TABLE public.tenant_modules (RLS ON; grants: authenticated:SELECT, service_role:REFERENCES, service_role:TRIGGER, service_role:TRUNCATE)
-- CREATE TABLE public.tenant_modules (
--   tenant_id uuid NOT NULL,
--   module_key text NOT NULL,
--   enabled boolean NOT NULL DEFAULT false,
--   config jsonb NOT NULL DEFAULT '{}'::jsonb,
--   updated_by uuid,
--   updated_at timestamp with time zone NOT NULL DEFAULT now()
-- );
-- CONSTRAINT tenant_modules_module_key_check CHECK ((module_key = ANY (ARRAY['addons'::text, 'barcode'::text, 'counter'::text, 'credit_tab'::text, 'delivery'::text, 'dine_in'::text, 'kds'::text, 'loyalty'::text, 'nota_fiscal'::text, 'pickup'::text, 'pos'::text, 'printing'::text, 'quotes'::text, 'reserve_exchange'::text, 'scheduling'::text, 'service_fee'::text, 'store_presentation'::text, 'street_vendor'::text, 'substitution'::text, 'totem'::text, 'variants'::text, 'weight'::text])));
-- CONSTRAINT tenant_modules_pkey PRIMARY KEY (tenant_id, module_key);
-- CONSTRAINT tenant_modules_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;
-- CONSTRAINT tenant_modules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
-- CREATE UNIQUE INDEX tenant_modules_pkey ON public.tenant_modules USING btree (tenant_id, module_key);
-- CREATE INDEX idx_tenant_modules_enabled ON public.tenant_modules USING btree (tenant_id, module_key) WHERE enabled
-- POLICY tenant_modules_select_members r USING (is_tenant_module_member(tenant_id)) CHECK ()

