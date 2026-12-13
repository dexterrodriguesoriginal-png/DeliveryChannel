BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e23_restore') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E23 drift'; END IF;
 IF (SELECT count(*) FROM private.pdv_e23_restore)<>2 OR EXISTS (
   SELECT FROM private.pdv_e23_restore r LEFT JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
   WHERE r.digest IS DISTINCT FROM md5(pg_get_functiondef(p.oid)||p.proacl::text)
 ) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E23 drift'; END IF;
END $$;
DROP FUNCTION public.report_sales(uuid,timestamptz,timestamptz,jsonb);
DROP FUNCTION public.e23_channel(uuid,uuid,uuid,text,text);
DROP INDEX public.e23_orders_date,public.e23_orders_operator,public.e23_orders_session;
DROP TABLE private.pdv_e23_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
