BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL search_path=pg_catalog;
LOCK TABLE public.pdv_screensaver_media IN ACCESS EXCLUSIVE MODE;
DO $$
DECLARE tbl regclass:='public.pdv_screensaver_media';
BEGIN
 IF EXISTS(SELECT FROM public.pdv_screensaver_media) OR EXISTS(SELECT FROM pg_policy WHERE polrelid=tbl)
 OR (SELECT fingerprint FROM private.pdv_e10_restore) IS DISTINCT FROM ((SELECT md5(string_agg(pg_get_functiondef(oid)||coalesce(proacl::text,''),'' ORDER BY oid))
 FROM pg_proc WHERE oid IN (
 'public.get_pdv_screensaver(uuid)'::regprocedure,
 'public.list_pdv_screensaver_media_admin(uuid)'::regprocedure,
 'public.upsert_pdv_screensaver_media(uuid,uuid,uuid,int,boolean,timestamptz,timestamptz,text)'::regprocedure,
 'public.reorder_pdv_screensaver_media(uuid,uuid[])'::regprocedure,
 'public.delete_pdv_screensaver_media(uuid,uuid)'::regprocedure))
 || (SELECT md5(row(relacl,relrowsecurity,relforcerowsecurity,relowner)::text) FROM pg_class WHERE oid=tbl)
 || (SELECT md5(string_agg(row(attname,atttypid,attnotnull,attnum,attacl,atttypmod,attidentity,attgenerated)::text,',' ORDER BY attnum))
 FROM pg_attribute WHERE attrelid=tbl AND attnum>0)
 || (SELECT md5(string_agg(pg_get_constraintdef(oid),',' ORDER BY oid)) FROM pg_constraint WHERE conrelid=tbl)
 || (SELECT md5(string_agg(pg_get_triggerdef(oid),',' ORDER BY oid)) FROM pg_trigger WHERE tgrelid=tbl AND NOT tgisinternal)
 || (SELECT md5(string_agg(pg_get_expr(adbin,adrelid),',' ORDER BY adnum)) FROM pg_attrdef WHERE adrelid=tbl)
 || (SELECT md5(string_agg(pg_get_indexdef(indexrelid),',' ORDER BY indexrelid)) FROM pg_index WHERE indrelid=tbl))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: Há dados ou alterações posteriores à E10.'; END IF;
END $$;
DROP FUNCTION public.delete_pdv_screensaver_media(uuid,uuid);
DROP FUNCTION public.reorder_pdv_screensaver_media(uuid,uuid[]);
DROP FUNCTION public.upsert_pdv_screensaver_media(uuid,uuid,uuid,int,boolean,timestamptz,timestamptz,text);
DROP FUNCTION public.list_pdv_screensaver_media_admin(uuid);
DROP FUNCTION public.get_pdv_screensaver(uuid);
DROP TABLE public.pdv_screensaver_media, private.pdv_e10_restore;
COMMIT;
