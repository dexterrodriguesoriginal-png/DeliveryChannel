BEGIN;
SET LOCAL lock_timeout='5s';

DO $$
BEGIN
 IF to_regprocedure('public._pdv_e17_require(uuid,text)') IS NULL
 OR to_regprocedure('public._pdv_cash_lock(text,text)') IS NULL
 OR to_regprocedure('public._pdv_v2_enabled(uuid)') IS NULL
 OR (SELECT count(*) FROM information_schema.columns WHERE table_schema='public'
     AND table_name='products' AND column_name IN ('scale_plu','sold_by_weight')) <> 2
 OR to_regclass('public.pdv_scale_settings') IS NOT NULL
 OR to_regtype('public.pdv_scale_settings') IS NOT NULL
 OR EXISTS(SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_get_scale_settings','pdv_save_scale_settings','pdv_device_scale_settings'))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: dependências ausentes ou objetos E18 existentes.'; END IF;
END $$;

CREATE TABLE public.pdv_scale_settings (
 tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
 enabled boolean NOT NULL DEFAULT false,
 prefix text NOT NULL DEFAULT '2' CHECK (prefix ~ '^2[0-9]?$'),
 plu_digits smallint NOT NULL DEFAULT 5 CHECK (plu_digits BETWEEN 4 AND 6),
 value_kind text NOT NULL DEFAULT 'WEIGHT' CHECK (value_kind IN ('WEIGHT','PRICE')),
 value_digits smallint NOT NULL DEFAULT 6 CHECK (value_digits BETWEEN 5 AND 7),
 updated_by uuid,
 updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK (length(prefix)+plu_digits+value_digits+1=13)
);
ALTER TABLE public.pdv_scale_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pdv_scale_settings FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.pdv_get_scale_settings(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 t uuid;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 t := p_tenant;
 RETURN coalesce((SELECT to_jsonb(s) FROM public.pdv_scale_settings s WHERE tenant_id=t),
   jsonb_build_object('enabled',false,'prefix','2','plu_digits',5,'value_kind','WEIGHT','value_digits',6));
END $$;

CREATE FUNCTION public.pdv_save_scale_settings(p_tenant uuid, p_settings jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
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
END $$;

CREATE FUNCTION public.pdv_device_scale_settings(p_device_token text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 t uuid;
BEGIN
 t := (public._pdv_cash_lock(p_device_token,NULL)).tenant_id;
 RETURN coalesce((SELECT to_jsonb(s) FROM public.pdv_scale_settings s WHERE tenant_id=t),
   jsonb_build_object('enabled',false,'prefix','2','plu_digits',5,'value_kind','WEIGHT','value_digits',6));
END $$;
REVOKE ALL ON FUNCTION public.pdv_get_scale_settings(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_get_scale_settings(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_save_scale_settings(uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_save_scale_settings(uuid,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_device_scale_settings(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_device_scale_settings(text) TO authenticated;

DO $$
DECLARE
 r regclass := to_regclass('public.pdv_scale_settings');
 fingerprint text;
BEGIN
 SELECT md5(string_agg(item,'|' ORDER BY item)) INTO fingerprint FROM (
  SELECT pg_get_functiondef(oid)||coalesce(proacl::text,'')||proowner::text item FROM pg_proc
   WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_get_scale_settings','pdv_save_scale_settings','pdv_device_scale_settings')
  UNION ALL SELECT relrowsecurity::text||relowner::text||coalesce(relacl::text,'') FROM pg_class WHERE oid=r
  UNION ALL SELECT attname::text||atttypid::text||attnotnull::text||coalesce(attacl::text,'')
   FROM pg_attribute WHERE attrelid=r AND attnum>0 AND NOT attisdropped
  UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid=r
  UNION ALL SELECT adnum::text||pg_get_expr(adbin,r) FROM pg_attrdef WHERE adrelid=r
  UNION ALL SELECT pg_get_indexdef(indexrelid) FROM pg_index WHERE indrelid=r
  UNION ALL SELECT polname::text FROM pg_policy WHERE polrelid=r
  UNION ALL SELECT pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid=r AND NOT tgisinternal
 ) items;
 EXECUTE format('COMMENT ON TABLE public.pdv_scale_settings IS %L',fingerprint);
END $$;
NOTIFY pgrst, 'reload schema';
COMMIT;
