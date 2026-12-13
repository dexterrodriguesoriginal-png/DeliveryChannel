BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE public.pdv_returns,public.pdv_approvals,public.store_role_permissions IN ACCESS EXCLUSIVE MODE;
DO $$
DECLARE stmt text;
BEGIN
 IF EXISTS(SELECT FROM public.pdv_returns) OR EXISTS(SELECT FROM public.pdv_approvals WHERE action='RETURN')
 OR EXISTS(SELECT FROM public.store_role_permissions WHERE permission='pdv_return')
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
