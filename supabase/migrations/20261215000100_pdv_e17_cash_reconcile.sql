BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e17_restore') IS NOT NULL
 OR to_regclass('private.pdv_e6_receipts') IS NULL OR to_regclass('private.pdv_e16_restore') IS NULL
 OR to_regclass('public.pdv_approvals') IS NULL
 OR to_regprocedure('public._pdv_cash_expected(uuid)') IS NULL
 OR to_regprocedure('public._pdv_cash_settings(uuid)') IS NULL
 OR to_regprocedure('public._store_role_defaults(text)') IS NULL
 OR to_regprocedure('public._store_user_permission(uuid,uuid,text)') IS NULL
 OR to_regprocedure('public._pdv_cash_session_json(uuid)') IS NULL
 OR to_regprocedure('public._pdv_v2_enabled(uuid)') IS NULL
 OR to_regprocedure('public._pdv_operator_name(uuid,uuid)') IS NULL
 OR NOT EXISTS(SELECT FROM pg_publication WHERE pubname='supabase_realtime')
 OR EXISTS(SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_cash_access','_pdv_e17_lock','_pdv_e17_require','_pdv_e17_card','pdv_live_registers','pdv_cash_history','pdv_cash_session_detail','reconcile_cash_session','pdv_get_cash_settings','pdv_save_cash_settings'))
 OR EXISTS(SELECT FROM pg_trigger WHERE tgname='pdv_e17_lock')
 OR EXISTS(SELECT FROM pg_constraint WHERE conname='pdv_cash_sessions_reconcile_note_check')
 OR EXISTS(SELECT FROM information_schema.columns WHERE table_schema='public' AND table_name='pdv_cash_sessions' AND column_name='reconcile_note')
 OR (SELECT count(*) FROM (SELECT * FROM pg_policies WHERE schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements') AND policyname=tablename||'_read') p WHERE cmd='SELECT' AND roles='{authenticated}')<>2
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: dependências ou objetos E17'; END IF;
END $$;

CREATE TABLE private.pdv_e17_restore(original text,original_check text,policies jsonb,added text[],fingerprint text);
REVOKE ALL ON private.pdv_e17_restore FROM PUBLIC,anon,authenticated,service_role;
DO $$
DECLARE original text:=pg_get_functiondef('public._store_role_defaults(text)'::regprocedure);
 patched text:=replace(original,E'\r','');
 old_check text:=(SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.store_role_permissions'::regclass AND conname='store_role_permissions_permission_check');
 added text[]:=ARRAY(SELECT unnest(ARRAY['pdv_cash_sessions','pdv_cash_movements']) EXCEPT SELECT tablename FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements'));
 t text;
BEGIN
 IF md5(patched)<>'b344a71ac8fde43b2daa7bc0bd63f16c' OR old_check IS DISTINCT FROM $check$CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text])))$check$
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: permissões divergentes'; END IF;
 INSERT INTO private.pdv_e17_restore VALUES(original,old_check,(SELECT jsonb_object_agg(tablename,qual) FROM (SELECT * FROM pg_policies WHERE schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements') AND policyname=tablename||'_read') p),added,NULL);
 EXECUTE replace(patched,'''pdv_view_other_registers''','''pdv_view_other_registers'',''pdv_reconcile''');
 ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check;
 EXECUTE 'ALTER TABLE public.store_role_permissions ADD CONSTRAINT store_role_permissions_permission_check '||
 replace(old_check,'''pdv_view_other_registers''::text','''pdv_view_other_registers''::text,''pdv_reconcile''::text');
 FOREACH t IN ARRAY added LOOP
  EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I',t);
 END LOOP;
END $$;

CREATE FUNCTION public.pdv_cash_access(p_tenant uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
SELECT jsonb_build_object(
 'view',public._pdv_v2_enabled(p_tenant) AND public._store_user_permission(auth.uid(),p_tenant,'pdv_view_other_registers'),
 'reconcile',public._pdv_v2_enabled(p_tenant) AND public._store_user_permission(auth.uid(),p_tenant,'pdv_reconcile'))
$$;
REVOKE ALL ON FUNCTION public.pdv_cash_access(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_cash_access(uuid) TO authenticated;

ALTER POLICY pdv_cash_sessions_read ON public.pdv_cash_sessions
 USING ((public.pdv_cash_access(tenant_id)->>'view')::boolean);
ALTER POLICY pdv_cash_movements_read ON public.pdv_cash_movements
 USING ((public.pdv_cash_access(tenant_id)->>'view')::boolean);
ALTER TABLE public.pdv_cash_sessions ADD COLUMN reconcile_note text CHECK(length(reconcile_note)<=1000);

CREATE FUNCTION public._pdv_e17_lock() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF OLD.status='RECONCILED' THEN RAISE EXCEPTION 'CASH_SESSION_LOCKED: Caixa conciliado e travado.'; END IF;
 RETURN NEW;
END
$$;
REVOKE ALL ON FUNCTION public._pdv_e17_lock() FROM PUBLIC,anon,authenticated,service_role;

CREATE TRIGGER pdv_e17_lock BEFORE UPDATE ON public.pdv_cash_sessions
 FOR EACH ROW EXECUTE FUNCTION public._pdv_e17_lock();

CREATE FUNCTION public._pdv_e17_require(p_tenant uuid,p_permission text) RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT public._store_user_permission(auth.uid(),p_tenant,p_permission) THEN
  RAISE EXCEPTION 'FORBIDDEN: Você não tem acesso a este caixa.';
 END IF;
 IF NOT public._pdv_v2_enabled(p_tenant) THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV desativado.'; END IF;
END
$$;
REVOKE ALL ON FUNCTION public._pdv_e17_require(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public._pdv_e17_card(s public.pdv_cash_sessions) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
SELECT public._pdv_cash_session_json(s.id)||jsonb_build_object(
 'expected',coalesce(s.expected,public._pdv_cash_expected(s.id)),
 'difference',s.difference,'delta',(SELECT sum(value::numeric) FROM jsonb_each(s.difference)),
 'sale_count',count(DISTINCT order_id) FILTER(WHERE kind='SALE'),
 'total',coalesce(sum(amount) FILTER(WHERE kind='SALE'),0),
 'withdrawal',coalesce(sum(amount) FILTER(WHERE kind='WITHDRAWAL'),0),
 'supply',coalesce(sum(amount) FILTER(WHERE kind='SUPPLY'),0),
 'methods',(SELECT jsonb_object_agg(method,total) FROM (
   SELECT method,sum(amount) total FROM public.pdv_cash_movements WHERE session_id=s.id AND kind='SALE' GROUP BY method) v),
 'approvals',(SELECT count(*) FROM public.pdv_approvals WHERE session_id=s.id),
 'last_sale',(SELECT to_jsonb(v) FROM (
   SELECT r.summary->>'order_number' number,min(m.created_at) at_time,sum(m.amount) amount
   FROM public.pdv_cash_movements m JOIN private.pdv_e6_receipts r USING(order_id)
   WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary ORDER BY 2 DESC,1 DESC LIMIT 1) v))
 FROM public.pdv_cash_movements WHERE session_id=s.id
$$;
REVOKE ALL ON FUNCTION public._pdv_e17_card(public.pdv_cash_sessions) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.pdv_live_registers(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 RETURN (SELECT coalesce(jsonb_agg(public._pdv_e17_card(s) ORDER BY opened_at),'[]')
 FROM public.pdv_cash_sessions s WHERE tenant_id=p_tenant AND status='OPEN');
END
$$;
REVOKE ALL ON FUNCTION public.pdv_live_registers(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_live_registers(uuid) TO authenticated;

CREATE FUNCTION public.pdv_cash_history(p_tenant uuid,p_from date,p_to date,p_status text DEFAULT NULL,p_register uuid DEFAULT NULL,p_operator uuid DEFAULT NULL,p_limit int DEFAULT 50,p_before timestamptz DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 IF p_from IS NULL OR p_to IS NULL OR p_to-p_from NOT BETWEEN 0 AND 91
 OR p_status NOT IN ('OPEN','CLOSED','RECONCILED') OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
 THEN RAISE EXCEPTION 'INVALID_INPUT: Escolha um período de até 92 dias.'; END IF;
 RETURN (WITH scoped AS (
 SELECT s FROM public.pdv_cash_sessions s WHERE tenant_id=p_tenant
 AND opened_at >= p_from::timestamp AT TIME ZONE 'America/Sao_Paulo'
 AND opened_at < (p_to+1)::timestamp AT TIME ZONE 'America/Sao_Paulo'),
 page AS (SELECT s FROM scoped WHERE
 CASE WHEN p_status IS NULL THEN (s).status<>'OPEN' ELSE (s).status=p_status END
 AND (p_register IS NULL OR (s).register_id=p_register)
 AND (p_operator IS NULL OR (s).operator_id=p_operator)
 AND (p_before IS NULL OR (s).opened_at<p_before)
 ORDER BY (s).opened_at DESC FETCH FIRST p_limit ROWS WITH TIES)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(public._pdv_e17_card(s) ORDER BY (s).opened_at DESC,(s).id) FROM page),'[]'),
 'registers',(SELECT jsonb_object_agg(id,name) FROM public.pdv_registers WHERE id IN (SELECT (s).register_id FROM scoped)),
 'operators',(SELECT jsonb_object_agg(id,public._pdv_operator_name(p_tenant,id)) FROM (SELECT DISTINCT (s).operator_id id FROM scoped) u)));
END
$$;
REVOKE ALL ON FUNCTION public.pdv_cash_history(uuid,date,date,text,uuid,uuid,int,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_cash_history(uuid,date,date,text,uuid,uuid,int,timestamptz) TO authenticated;

CREATE FUNCTION public.pdv_cash_session_detail(p_tenant uuid,p_session uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND id=p_session;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: Caixa indisponível.'; END IF;
 RETURN public._pdv_e17_card(s)||jsonb_build_object('counted',s.counted,'notes',s.notes,
 'reconcile_note',s.reconcile_note,'reconciled_at',s.reconciled_at,
 'reconciler',CASE WHEN s.reconciled_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,s.reconciled_by) END,
 'events',coalesce((SELECT jsonb_agg(event ORDER BY moment DESC) FROM (
 SELECT min(m.created_at) moment,jsonb_build_object('kind','SALE','number',r.summary->>'order_number',
 'at_time',min(m.created_at),'amount',sum(m.amount),'methods',string_agg(DISTINCT m.method,',')) event
 FROM public.pdv_cash_movements m JOIN private.pdv_e6_receipts r USING(order_id)
 WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',kind,'at_time',created_at,'reason',reason,'amount',amount,
 'actor',public._pdv_operator_name(p_tenant,created_by),
 'approver',CASE WHEN approved_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,approved_by) END)
 FROM public.pdv_cash_movements WHERE session_id=s.id AND kind<>'SALE'
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',action,'result',result,'amount',amount,'at_time',created_at,
 'approver',CASE WHEN approver_id IS NOT NULL THEN public._pdv_operator_name(p_tenant,approver_id) END)
 FROM public.pdv_approvals WHERE session_id=s.id) timeline),'[]'));
END
$$;
REVOKE ALL ON FUNCTION public.pdv_cash_session_detail(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_cash_session_detail(uuid,uuid) TO authenticated;

CREATE FUNCTION public.reconcile_cash_session(p_tenant uuid,p_session uuid,p_note text,p_expected_status text DEFAULT 'CLOSED') RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_reconcile');
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND id=p_session FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: Caixa indisponível.'; END IF;
 IF s.status='OPEN' THEN RAISE EXCEPTION 'CASH_SESSION_OPEN: Aguarde o fechamento do caixa.'; END IF;
 IF s.status='RECONCILED' THEN RAISE EXCEPTION 'ALREADY_RECONCILED: Caixa já conciliado.'; END IF;
 IF s.status<>'CLOSED' OR p_expected_status IS DISTINCT FROM s.status OR length(p_note)>1000
 THEN RAISE EXCEPTION 'INVALID_INPUT: Confira a sessão e a nota.'; END IF;
 IF s.operator_id=auth.uid() AND NOT EXISTS(SELECT FROM public.tenant_users WHERE tenant_id=p_tenant AND user_id=auth.uid() AND role_id='OWNER' AND status='ACTIVE')
 THEN RAISE EXCEPTION 'FORBIDDEN: Peça a outra pessoa para conciliar seu turno.'; END IF;
 p_note:=regexp_replace(coalesce(p_note,''),'^[[:space:]]+|[[:space:]]+$','','g');
 IF length(p_note)<3 AND EXISTS(SELECT FROM jsonb_each(s.difference) WHERE value::numeric<>0)
 THEN RAISE EXCEPTION 'NOTE_REQUIRED: Explique a diferença em pelo menos 3 caracteres.'; END IF;
 UPDATE public.pdv_cash_sessions SET status='RECONCILED',reconciled_by=auth.uid(),reconciled_at=clock_timestamp(),
 reconcile_note=nullif(p_note,'') WHERE id=s.id;
 RETURN jsonb_build_object('status','RECONCILED','id',s.id);
END
$$;
REVOKE ALL ON FUNCTION public.reconcile_cash_session(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.reconcile_cash_session(uuid,uuid,text,text) TO authenticated;

CREATE FUNCTION public.pdv_get_cash_settings(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 RETURN public._pdv_cash_settings(p_tenant);
END
$$;
REVOKE ALL ON FUNCTION public.pdv_get_cash_settings(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_get_cash_settings(uuid) TO authenticated;

CREATE FUNCTION public.pdv_save_cash_settings(p_tenant uuid,p_settings jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE k text; v jsonb;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_reconcile');
 IF jsonb_typeof(p_settings)='object' THEN
  FOR k,v IN SELECT * FROM jsonb_each(p_settings) LOOP
   IF k IN ('pdv_blind_close','pdv_show_difference') AND jsonb_typeof(v)='boolean' THEN CONTINUE; END IF;
   IF k IN ('pdv_withdrawal_limit','pdv_close_diff_limit') AND jsonb_typeof(v)='number' THEN
    IF v::numeric BETWEEN 0 AND 100000 AND round(v::numeric,2)=v::numeric THEN CONTINUE; END IF;
   END IF;
   RAISE EXCEPTION 'INVALID_INPUT: Confira os valores das regras.';
  END LOOP;
  UPDATE public.tenant_modules SET config=config||p_settings WHERE tenant_id=p_tenant AND module_key='pos';
  RETURN public._pdv_cash_settings(p_tenant);
 END IF;
 RAISE EXCEPTION 'INVALID_INPUT: Informe as regras do caixa.';
END
$$;
REVOKE ALL ON FUNCTION public.pdv_save_cash_settings(uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_save_cash_settings(uuid,jsonb) TO authenticated;

UPDATE private.pdv_e17_restore SET fingerprint=(SELECT md5(jsonb_agg(item ORDER BY item)::text) FROM (
 SELECT pg_get_functiondef(oid)||coalesce(proacl::text,'') item FROM pg_proc
 WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_cash_access','_pdv_e17_lock','_pdv_e17_require','_pdv_e17_card','pdv_live_registers','pdv_cash_history','pdv_cash_session_detail','reconcile_cash_session','pdv_get_cash_settings','pdv_save_cash_settings','_store_role_defaults')
 UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.store_role_permissions'::regclass AND conname='store_role_permissions_permission_check'
 UNION ALL SELECT row_to_json(p)::text FROM (SELECT * FROM pg_policies WHERE schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements') AND policyname=tablename||'_read') p
 UNION ALL SELECT tablename FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename IN ('pdv_cash_sessions','pdv_cash_movements')
 UNION ALL SELECT pg_get_triggerdef(oid)||tgenabled::text FROM pg_trigger WHERE tgrelid='public.pdv_cash_sessions'::regclass AND tgname='pdv_e17_lock'
 UNION ALL SELECT row_to_json(c)::text FROM information_schema.columns c WHERE table_schema='public' AND table_name='pdv_cash_sessions' AND column_name='reconcile_note'
 UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.pdv_cash_sessions'::regclass AND conname='pdv_cash_sessions_reconcile_note_check'
 ) catalog);
NOTIFY pgrst, 'reload schema';
COMMIT;
