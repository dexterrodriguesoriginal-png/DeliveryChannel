-- E18: definições vivas lidas do STAGING (xpplivujnumamospioto) em 13/12/2026, após E6+E9+E10+E16+E17+E15.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR).
-- Produção (qjmhlbipmwobnuctzpft): _pdv_device_by_token, _pdv_v2_enabled, _pdv_token_hash, _store_user_permission e _rate_limit_hit
-- têm o MESMO md5; _pdv_e17_require e _pdv_cash_lock só existem após E16/E17 (criadas por migração, texto determinístico).
-- products: scale_plu CHECK '^[0-9]{4,6}$'; CHECK (scale_plu IS NULL OR sold_by_weight);
--   UNIQUE INDEX products_tenant_scale_plu_key ON public.products (tenant_id, scale_plu) WHERE scale_plu IS NOT NULL;
--   anon/authenticated têm SELECT na coluna scale_plu (staging e produção). Nenhum produto tem scale_plu hoje.
-- public.pdv_scale_settings NÃO existe em staging nem produção.

-- public._pdv_e17_require(uuid,text)  md5=d31a91384a5faa578016fe45bc3f5059  acl={postgres=X/postgres}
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

-- public._pdv_cash_lock(text,text)  md5=b43842ce18792bfbfe3a5c78bb8b3eee  acl={postgres=X/postgres}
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

-- public._pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d  acl={postgres=X/postgres}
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

-- public._pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  acl={postgres=X/postgres}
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

-- public._pdv_token_hash(text)  md5=81dae70bbadb771dc39405a762fa3bd6  acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_token_hash(p_token text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN p_token IS NOT NULL AND p_token ~ '^[0-9a-f]{64}$' THEN public._sha256_hex('pdv-device:' || p_token) END;
$function$
;

-- public._store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  acl={postgres=X/postgres,service_role=X/postgres}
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

-- public._rate_limit_hit(text,text,uuid,integer,integer)  md5=8fa760466f555cd9b9f59bcbaac7cf26  acl={postgres=X/postgres}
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
