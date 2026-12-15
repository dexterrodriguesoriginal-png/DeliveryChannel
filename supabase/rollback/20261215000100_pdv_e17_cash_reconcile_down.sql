BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE public.pdv_cash_sessions,public.store_role_permissions IN ACCESS EXCLUSIVE MODE;
DO $$
DECLARE r private.pdv_e17_restore; t text; qual text;
BEGIN
 SELECT * INTO r FROM private.pdv_e17_restore;
 IF r.fingerprint IS DISTINCT FROM (SELECT md5(jsonb_agg(item ORDER BY item)::text) FROM (
 SELECT pg_get_functiondef(oid)||coalesce(proacl::text,'') item FROM pg_proc
 WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_cash_access','_pdv_e17_lock','_pdv_e17_require','_pdv_e17_card','pdv_live_registers','pdv_cash_history','pdv_cash_session_detail','reconcile_cash_session','pdv_get_cash_settings','pdv_save_cash_settings','_store_role_defaults')
 UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.store_role_permissions'::regclass AND conname='store_role_permissions_permission_check'
 UNION ALL SELECT row_to_json(p)::text FROM (SELECT * FROM pg_policies WHERE schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements') AND policyname=tablename||'_read') p
 UNION ALL SELECT tablename FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements')
 UNION ALL SELECT pg_get_triggerdef(oid)||tgenabled::text FROM pg_trigger WHERE tgrelid='public.pdv_cash_sessions'::regclass AND tgname='pdv_e17_lock'
 UNION ALL SELECT row_to_json(c)::text FROM information_schema.columns c WHERE table_schema='public' AND table_name='pdv_cash_sessions' AND column_name='reconcile_note'
 UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.pdv_cash_sessions'::regclass AND conname='pdv_cash_sessions_reconcile_note_check'
 ) catalog)
 OR EXISTS(SELECT FROM public.pdv_cash_sessions WHERE status='RECONCILED' OR reconcile_note IS NOT NULL)
 OR EXISTS(SELECT FROM public.store_role_permissions WHERE permission='pdv_reconcile')
 THEN RAISE EXCEPTION 'ROLLBACK_REFUSED: dados ou catálogo E17 alterados'; END IF;
 EXECUTE r.original;
 ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check;
 EXECUTE 'ALTER TABLE public.store_role_permissions ADD CONSTRAINT store_role_permissions_permission_check '||r.original_check;
 FOR t,qual IN SELECT * FROM jsonb_each_text(r.policies) LOOP
  EXECUTE format('ALTER POLICY %I ON public.%I USING (%s)',t||'_read',t,qual);
 END LOOP;
 FOREACH t IN ARRAY r.added LOOP
  EXECUTE format('ALTER PUBLICATION supabase_realtime DROP TABLE public.%I',t);
 END LOOP;
END $$;
DROP TRIGGER pdv_e17_lock ON public.pdv_cash_sessions;
DROP FUNCTION public.pdv_save_cash_settings(uuid,jsonb);
DROP FUNCTION public.pdv_get_cash_settings(uuid);
DROP FUNCTION public.reconcile_cash_session(uuid,uuid,text,text);
DROP FUNCTION public.pdv_cash_session_detail(uuid,uuid);
DROP FUNCTION public.pdv_cash_history(uuid,date,date,text,uuid,uuid,int,timestamptz);
DROP FUNCTION public.pdv_live_registers(uuid);
DROP FUNCTION public._pdv_e17_card(public.pdv_cash_sessions);
DROP FUNCTION public._pdv_e17_require(uuid,text);
DROP FUNCTION public._pdv_e17_lock();
DROP FUNCTION public.pdv_cash_access(uuid);
ALTER TABLE public.pdv_cash_sessions DROP COLUMN reconcile_note;
DROP TABLE private.pdv_e17_restore;
NOTIFY pgrst, 'reload schema';
COMMIT;
