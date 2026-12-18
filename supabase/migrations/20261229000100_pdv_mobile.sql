BEGIN;
SET LOCAL lock_timeout='5s';
CREATE TABLE private.pdv_mobile_restore(original text NOT NULL, applied text NOT NULL);
CREATE TABLE private.pdv_mobile_config(
 tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
 mode text CHECK(mode IN ('SOLO','TEAM')), suggestions jsonb
);
REVOKE ALL ON private.pdv_mobile_config,private.pdv_mobile_restore FROM PUBLIC,anon,authenticated,service_role;

DO $$
DECLARE
 fn regprocedure := 'public.pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)';
 src text := pg_get_functiondef(fn);
 patched text;
BEGIN
 -- E15 (PIX), including the original signature and SECURITY DEFINER settings.
 IF md5(replace(src,E'\r','')) IS DISTINCT FROM 'db3c0fe072ff5ea2ed258ed4225b1dad' THEN
  RAISE EXCEPTION 'PRECONDITION_FAILED: pos_sale_v3';
 END IF;
 patched := replace(src,
  $old$IF NOT public._store_user_permission(v_user,v_tenant,'pdv_price_override') THEN$old$,
  $new$IF NOT (public._store_user_permission(v_user,v_tenant,'pdv_price_override')
                OR public._store_user_permission(v_user,v_tenant,'pdv_sell')) THEN$new$);
 IF patched=src THEN RAISE EXCEPTION 'CUSTOM guard missing'; END IF;
 EXECUTE patched;
 INSERT INTO private.pdv_mobile_restore VALUES(src,md5(replace(pg_get_functiondef(fn),E'\r','')));
END $$;

CREATE FUNCTION public.pdv_mobile_settings(p_tenant uuid,p_mode text DEFAULT NULL,p_suggestions jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 actor text := public._tenant_role_of_caller(p_tenant);
 cfg private.pdv_mobile_config;
 item jsonb;
BEGIN
 IF auth.uid() IS NULL OR public._pdv_v2_enabled(p_tenant) IS NOT TRUE
 OR (coalesce(actor,'') NOT IN ('OWNER','MANAGER') AND public._store_user_permission(auth.uid(),p_tenant,'pdv_sell') IS NOT TRUE)
 OR EXISTS(SELECT FROM public.staff_profiles WHERE tenant_id=p_tenant AND user_id=auth.uid() AND NOT active)
 THEN RAISE EXCEPTION 'POS_FORBIDDEN'; END IF;
 IF p_mode IS NOT NULL AND actor IS DISTINCT FROM 'OWNER' THEN RAISE EXCEPTION 'OWNER_REQUIRED'; END IF;
 IF p_suggestions IS NOT NULL THEN
  IF coalesce(actor,'') NOT IN ('OWNER','MANAGER') THEN RAISE EXCEPTION 'MANAGER_REQUIRED'; END IF;
  IF jsonb_typeof(p_suggestions)<>'array' OR jsonb_array_length(p_suggestions)<>5 THEN RAISE EXCEPTION 'INVALID_LIST'; END IF;
  FOR item IN SELECT value FROM jsonb_array_elements(p_suggestions) LOOP
   IF item - ARRAY['name','unitPrice'] <> '{}' OR jsonb_typeof(item->'name') IS DISTINCT FROM 'string'
    OR length(btrim(item->>'name')) NOT BETWEEN 1 AND 80
    OR jsonb_typeof(item->'unitPrice') IS DISTINCT FROM 'number'
    OR (item->>'unitPrice')::numeric NOT BETWEEN 0.01 AND 99999.99 OR scale((item->>'unitPrice')::numeric)>2
   THEN RAISE EXCEPTION 'INVALID_CUSTOM'; END IF;
  END LOOP;
 END IF;
 IF p_mode IS NOT NULL OR p_suggestions IS NOT NULL THEN
  INSERT INTO private.pdv_mobile_config AS c VALUES(p_tenant,p_mode,p_suggestions)
  ON CONFLICT(tenant_id) DO UPDATE SET mode=coalesce(excluded.mode,c.mode), suggestions=coalesce(excluded.suggestions,c.suggestions);
 END IF;
 SELECT * INTO cfg FROM private.pdv_mobile_config WHERE tenant_id=p_tenant;
 RETURN jsonb_build_object('role',actor,'suggestions',cfg.suggestions,'mode',coalesce(cfg.mode,
  CASE WHEN EXISTS(SELECT FROM public.staff_profiles WHERE tenant_id=p_tenant AND active
   AND public._store_user_permission(user_id,p_tenant,'pdv_sell')) THEN 'TEAM' ELSE 'SOLO' END));
END $$;

CREATE FUNCTION public.pdv_mobile_today(p_device_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 d public.pdv_devices := public._pdv_device_by_token(p_device_token);
 t uuid := d.tenant_id;
 midnight timestamptz := date_trunc('day',now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
 result jsonb;
BEGIN
 IF auth.uid() IS NULL OR d.kind IS DISTINCT FROM 'POS' OR public._pdv_v2_enabled(t) IS NOT TRUE
 OR public._store_user_permission(auth.uid(),t,'pdv_sell') IS NOT TRUE
 OR EXISTS(SELECT FROM public.staff_profiles WHERE tenant_id=t AND user_id=auth.uid() AND NOT active)
 THEN RAISE EXCEPTION 'POS_FORBIDDEN'; END IF;
 SELECT jsonb_build_object('sales',count(*),'amount',coalesce(sum(total_amount),0)) INTO result
 FROM public.orders WHERE tenant_id=t AND origin='pos' AND created_at>=midnight AND status<>'CANCELLED'
 AND payment_status='PAID' AND (operator_id=auth.uid() OR public._store_user_permission(auth.uid(),t,'view_reports'));
 RETURN result || jsonb_build_object('pending',CASE WHEN public._store_user_permission(auth.uid(),t,'view_orders')
 THEN (SELECT count(*) FROM public.orders WHERE tenant_id=t AND status='PENDING' AND origin NOT IN ('pos','totem','waiter')) END);
END $$;
REVOKE ALL ON FUNCTION public.pdv_mobile_settings(uuid,text,jsonb), public.pdv_mobile_today(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_mobile_settings(uuid,text,jsonb), public.pdv_mobile_today(text) TO authenticated;
COMMIT;
