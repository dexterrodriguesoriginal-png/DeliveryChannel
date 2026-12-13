BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE public.pdv_cash_sessions,public.pdv_cash_movements,public.pdv_approvals,public.store_role_permissions IN ACCESS EXCLUSIVE MODE;
DO $$
DECLARE r private.pdv_e16_restore;
BEGIN
 SELECT * INTO STRICT r FROM private.pdv_e16_restore;
 IF EXISTS(SELECT FROM public.store_role_permissions WHERE permission IN ('pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers'))
 OR EXISTS(SELECT FROM public.pdv_approvals)
 OR EXISTS(SELECT FROM public.pdv_cash_movements WHERE kind IN ('SUPPLY','WITHDRAWAL') OR client_key IS NOT NULL)
 OR EXISTS(SELECT FROM public.pdv_cash_sessions WHERE status<>'OPEN')
 OR replace(pg_get_functiondef('public._store_role_defaults(text)'::regprocedure),E'\r','') IS DISTINCT FROM r.patched
 OR (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.store_role_permissions'::regclass AND conname='store_role_permissions_permission_check') IS DISTINCT FROM r.patched_check
 THEN RAISE EXCEPTION 'ROLLBACK_REFUSED: dados de caixa ou alterações posteriores.'; END IF;
 EXECUTE r.original;
 ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check;
 EXECUTE 'ALTER TABLE public.store_role_permissions ADD CONSTRAINT store_role_permissions_permission_check '||r.original_check;
END $$;
DROP TABLE public.pdv_approvals;
DROP INDEX public.pdv_cash_client_key;
ALTER TABLE public.pdv_cash_movements DROP COLUMN client_key;
DROP TABLE private.pdv_e16_restore;
DROP FUNCTION public._pdv_approval_guard();
DROP FUNCTION public._pdv_cash_settings(uuid);
DROP FUNCTION public._pdv_cash_lock(text,text);
DROP FUNCTION public._pdv_cash_expected(uuid);
DROP FUNCTION public.pdv_grant_approval(text,text,numeric,text,text);
DROP FUNCTION public._pdv_consume(uuid,text,numeric,text,uuid);
DROP FUNCTION public.pdv_cash_movement(text,text,numeric,text,text,uuid,text);
DROP FUNCTION public.pdv_close_cash_session(text,jsonb,text,text);
DROP FUNCTION public.pdv_my_cash_summary(text);
NOTIFY pgrst, 'reload schema';
COMMIT;
