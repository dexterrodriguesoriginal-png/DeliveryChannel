BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE public.pdv_tab_receipts IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
 IF EXISTS(SELECT FROM public.pdv_tab_receipts) THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E24 receipts exist'; END IF;
 IF (SELECT count(*) FROM private.pdv_e24_restore)<>9 OR EXISTS(
 SELECT FROM private.pdv_e24_restore r LEFT JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
 WHERE r.digest IS DISTINCT FROM md5(pg_get_functiondef(p.oid)||p.proacl::text))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: E24 drift'; END IF;
END $$;
DROP FUNCTION public.pdv_receipts_detail;
DROP FUNCTION public.pdv_receive_order;
DROP FUNCTION public.pdv_receive_tab;
DROP FUNCTION private.e24_receive;
DROP FUNCTION public.pdv_receipt_summary;
DROP FUNCTION public.pdv_receipt;
DROP FUNCTION public.pdv_list_receivables;
DROP FUNCTION private.e24_bills;
DROP TABLE public.pdv_tab_receipts;
DROP FUNCTION private.e24_immutable;
DROP TABLE private.pdv_e24_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
