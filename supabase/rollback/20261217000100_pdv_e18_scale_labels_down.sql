BEGIN;
SET LOCAL lock_timeout='5s';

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
 IF r IS NULL OR fingerprint IS DISTINCT FROM obj_description(r,'pg_class') THEN
   RAISE EXCEPTION 'PRECONDITION_FAILED: catálogo E18 alterado.';
 END IF;
END $$;
DROP FUNCTION public.pdv_get_scale_settings(uuid);
DROP FUNCTION public.pdv_save_scale_settings(uuid,jsonb);
DROP FUNCTION public.pdv_device_scale_settings(text);
DROP TABLE public.pdv_scale_settings;
NOTIFY pgrst, 'reload schema';
COMMIT;
