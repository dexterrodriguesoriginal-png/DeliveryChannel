BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('public.commission_rules') IS NULL OR to_regclass('private.pdv_e27_restore') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E27 drift'; END IF;
 IF (SELECT count(*) FROM private.pdv_e27_restore)<>6 OR EXISTS (
   SELECT FROM private.pdv_e27_restore r LEFT JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
   WHERE r.digest IS DISTINCT FROM md5(pg_get_functiondef(p.oid)||p.proacl::text)
 ) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E27 drift'; END IF;
END $$;
LOCK TABLE public.commission_rules IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
 IF EXISTS(SELECT FROM public.commission_rules) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E27 has rules'; END IF;
END $$;
DROP FUNCTION public.report_commission_detail(uuid,timestamptz,timestamptz,uuid,int);
DROP FUNCTION public.report_commission(uuid,timestamptz,timestamptz,jsonb);
DROP FUNCTION private.e27_lines(uuid,timestamptz,timestamptz);
DROP FUNCTION public.end_commission_rule(uuid,uuid,date);
DROP FUNCTION public.save_commission_rule(uuid,text,text,numeric,text,boolean,date);
DROP FUNCTION public.list_commission_rules(uuid);
DROP TABLE public.commission_rules,private.pdv_e27_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
