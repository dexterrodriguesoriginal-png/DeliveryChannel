BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e26_restore') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E26 drift'; END IF;
 IF (SELECT count(*) FROM private.pdv_e26_restore)<>1 OR EXISTS (
   SELECT FROM private.pdv_e26_restore r LEFT JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
   WHERE r.digest IS DISTINCT FROM md5(pg_get_functiondef(p.oid)||p.proacl::text)
 ) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E26 drift'; END IF;
END $$;
DROP FUNCTION public.report_cash(uuid,timestamptz,timestamptz,jsonb);
DROP TABLE private.pdv_e26_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
