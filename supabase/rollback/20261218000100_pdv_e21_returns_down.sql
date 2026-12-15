BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE public.pdv_returns,public.pdv_approvals,public.store_role_permissions IN ACCESS EXCLUSIVE MODE;
DO $$
DECLARE stmt text;
BEGIN
 IF EXISTS(SELECT FROM public.pdv_returns) OR EXISTS(SELECT FROM public.pdv_approvals WHERE action='RETURN')
 OR EXISTS(SELECT FROM public.store_role_permissions WHERE permission='pdv_return')
 OR EXISTS(SELECT FROM private.pdv_e21_restore r WHERE r.fingerprint IS NULL OR r.fingerprint IS DISTINCT FROM md5(r.original||'|'||CASE WHEN r.name LIKE 'public.%' THEN
  (SELECT pg_get_functiondef(p.oid)||coalesce(p.proacl::text,'') FROM pg_proc p WHERE p.oid=to_regprocedure(r.name))
 ELSE (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c WHERE c.conrelid=('public.'||r.name)::regclass
 AND c.conname IN ('store_role_permissions_permission_check','pdv_approvals_action_check')) END))
 OR (SELECT count(*) FROM private.pdv_e21_restore)<>6
 THEN RAISE EXCEPTION 'ROLLBACK_REFUSED: uso ou backup incompleto da E21'; END IF;
 FOR stmt IN SELECT original FROM private.pdv_e21_restore LOOP EXECUTE stmt; END LOOP;
END $$;
DROP FUNCTION public.pdv_find_sale_for_return(text,text),public.pdv_create_return(text,uuid,jsonb,text,text,jsonb,text,uuid),
 public.pdv_list_returns(text),private.pdv_return_quote(public.orders);
DROP VIEW private.pdv_return_receipts;
ALTER TABLE public.pdv_cash_movements DROP CONSTRAINT pdv_cash_return_fk;
DROP TABLE public.pdv_return_items,public.pdv_returns,private.pdv_e21_restore;
DROP TRIGGER pdv_prevent_double_return ON public.orders;
DROP FUNCTION private.pdv_prevent_double_return(),private.pdv_own_return_session(uuid,uuid);
NOTIFY pgrst,'reload schema';
COMMIT;
