BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e28_restore') IS NULL OR to_regclass('public.e28_movements_tenant_created') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E28 drift'; END IF;
 IF (SELECT count(*) FROM private.pdv_e28_restore)<>5 OR EXISTS (
 SELECT FROM private.pdv_e28_restore r LEFT JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
 WHERE r.digest IS DISTINCT FROM md5(pg_get_functiondef(p.oid)||p.proacl::text)
 ) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E28 drift'; END IF;
END $$;
DROP FUNCTION public.stock_low_summary(uuid);
DROP FUNCTION public.report_stock_detail(uuid,timestamptz,timestamptz,uuid,int);
DROP FUNCTION public.report_stock(uuid,timestamptz,timestamptz,jsonb);
DROP FUNCTION private.e28_balances(uuid);
DROP FUNCTION private.e28_group(text);
DROP INDEX public.e28_movements_tenant_created;
DROP TABLE private.pdv_e28_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
