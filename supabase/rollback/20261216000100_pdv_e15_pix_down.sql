BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
DECLARE r record;
BEGIN
 IF to_regclass('private.pdv_e15_restore') IS NULL OR to_regclass('private.pdv_pix_void') IS NULL
 OR to_regclass('private.pdv_settled_movements') IS NULL THEN RAISE EXCEPTION 'ROLLBACK_REFUSED: catálogo'; END IF;
 LOCK TABLE private.pdv_pix_void IN ACCESS EXCLUSIVE MODE;
 IF EXISTS(SELECT FROM private.pdv_pix_void) OR (SELECT count(*) FROM private.pdv_e15_restore)<>7
 OR EXISTS(SELECT FROM private.pdv_e15_restore WHERE fingerprint IS DISTINCT FROM (SELECT md5(string_agg(item,'|' ORDER BY item)) FROM (
 SELECT pg_get_functiondef(p.oid)||coalesce(p.proacl::text,'') item FROM pg_proc p
 WHERE p.pronamespace='public'::regnamespace AND (p.proname IN ('pdv_pix_ready','pdv_cancel_pix_sale','pdv_pending_pix')
 OR p.oid IN (SELECT to_regprocedure(sig) FROM private.pdv_e15_restore))
 UNION ALL SELECT pg_get_viewdef('private.pdv_settled_movements'::regclass)
 UNION ALL SELECT a.attrelid::text||a.attname||a.atttypid::text||a.attnotnull::text
 FROM pg_attribute a WHERE a.attrelid IN ('private.pdv_e15_restore'::regclass,'private.pdv_pix_void'::regclass)
 AND a.attnum>0 AND NOT a.attisdropped
 UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint
 WHERE conrelid IN ('private.pdv_e15_restore'::regclass,'private.pdv_pix_void'::regclass)
 UNION ALL SELECT sig||original FROM private.pdv_e15_restore
 UNION ALL SELECT relname||coalesce(relacl::text,'') FROM pg_class WHERE relnamespace='private'::regnamespace
 AND relname IN ('pdv_pix_void','pdv_e15_restore','pdv_settled_movements')
 ) items)) THEN
  RAISE EXCEPTION 'ROLLBACK_REFUSED: cancelamentos ou catálogo alterado';
 END IF;
 FOR r IN SELECT original FROM private.pdv_e15_restore LOOP EXECUTE r.original; END LOOP;
END $$;
DROP FUNCTION public.pdv_pending_pix(text),public.pdv_cancel_pix_sale(text,uuid,text),public.pdv_pix_ready(uuid);
DROP VIEW private.pdv_settled_movements;
DROP TABLE private.pdv_pix_void,private.pdv_e15_restore;
NOTIFY pgrst, 'reload schema';
COMMIT;
