BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e29_restore') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E29 drift'; END IF;
 IF (SELECT count(*) FROM private.pdv_e29_restore)<>4 OR EXISTS (
 SELECT FROM private.pdv_e29_restore r LEFT JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
 WHERE r.digest IS DISTINCT FROM md5(pg_get_functiondef(p.oid)||p.proacl::text)
 ) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E29 drift'; END IF;
END $$;
DROP FUNCTION public.report_profitability_detail(uuid,timestamptz,timestamptz,uuid,int);
DROP FUNCTION public.report_profitability(uuid,timestamptz,timestamptz,jsonb);
DROP FUNCTION private.e29_lines(uuid,timestamptz,timestamptz);
DROP FUNCTION private.e29_check(uuid,timestamptz,timestamptz);
DROP TABLE private.pdv_e29_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
