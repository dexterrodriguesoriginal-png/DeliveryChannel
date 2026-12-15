BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e23_restore') IS NULL
 OR to_regclass('private.pdv_settled_movements') IS NULL
 OR to_regclass('public.pdv_returns') IS NULL OR to_regclass('public.pdv_sale_payments') IS NULL
 OR to_regclass('private.pdv_e26_restore') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname='report_cash')
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;

CREATE FUNCTION public.report_cash(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_filters jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
 k text;
 v jsonb;
 grain text;
 method_filter text := p_filters->>'payment_method';
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF jsonb_typeof(p_filters) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 FOR k,v IN SELECT * FROM jsonb_each(p_filters) LOOP
   IF k='page' AND jsonb_typeof(v)='number' AND v::text ~ '^[1-9][0-9]{0,16}$' THEN CONTINUE; END IF;
   IF jsonb_typeof(v)='string' THEN
     IF k IN ('register_id','operator_id','cash_session_id') AND p_filters->>k ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$' THEN CONTINUE; END IF;
     IF k='payment_method' AND method_filter IN ('CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER') THEN CONTINUE; END IF;
     IF k='status' AND p_filters->>k IN ('OPEN','CLOSED','RECONCILED') THEN CONTINUE; END IF;
   END IF;
   RAISE EXCEPTION 'INVALID_FILTER';
 END LOOP;
 grain := CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;
 RETURN (
 WITH periods(cur,lo,hi) AS (VALUES(true,p_from,p_to),(false,p_from-(p_to-p_from),p_from)),
 movements AS (
   SELECT p.cur,m.session_id,m.method,m.kind,m.amount,
     date_trunc(grain,m.created_at AT TIME ZONE 'America/Sao_Paulo') stamp,
     CASE WHEN m.kind IN ('WITHDRAWAL','REFUND') THEN -m.amount ELSE m.amount END signed
   FROM periods p JOIN private.pdv_settled_movements m ON m.created_at>=lo AND m.created_at<hi
   WHERE m.tenant_id=p_tenant
 ), activity AS (
   SELECT DISTINCT cur,session_id,bool_or(method_filter IS NULL OR method=method_filter) matched
   FROM movements GROUP BY cur,session_id
 ), candidates AS (
   SELECT p.cur,s.id,s.register_id,s.operator_id,s.opened_at,s.closed_at,s.status,s.opening_float,
     s.expected,s.counted,s.difference,s.reconciled_at,s.reconciled_by,
     s.closed_at>=lo AND s.closed_at<hi closing,
     a.session_id IS NOT NULL OR (s.opened_at>=lo AND s.opened_at<hi) OR s.status='OPEN' listed,
     method_filter IS NULL OR a.matched matched
   FROM periods p CROSS JOIN public.pdv_cash_sessions s
   LEFT JOIN activity a ON a.cur=p.cur AND a.session_id=s.id
   WHERE s.tenant_id=p_tenant AND (a.session_id IS NOT NULL OR s.status='OPEN'
     OR (s.opened_at>=lo AND s.opened_at<hi) OR (s.closed_at>=lo AND s.closed_at<hi))
 ), selected AS (
   SELECT c.*,(SELECT sum(value::numeric) FROM jsonb_each(c.difference)
     WHERE method_filter IS NULL OR key=method_filter) diff
   FROM candidates c WHERE matched
   AND (NOT p_filters?'register_id' OR register_id=(p_filters->>'register_id')::uuid)
   AND (NOT p_filters?'operator_id' OR operator_id=(p_filters->>'operator_id')::uuid)
   AND (NOT p_filters?'cash_session_id' OR id=(p_filters->>'cash_session_id')::uuid)
   AND (NOT p_filters?'status' OR status=p_filters->>'status')
 ), flows AS (
   SELECT m.*,CASE WHEN kind='OPENING' THEN 0 ELSE greatest(signed,0) END incoming,
     greatest(-signed,0) outgoing
   FROM movements m JOIN selected s ON s.id=m.session_id AND s.cur=m.cur
   WHERE method_filter IS NULL OR method=method_filter
 ), totals AS (
   SELECT p.cur,jsonb_build_object(
     'opening',coalesce(sum(amount) FILTER(WHERE kind='OPENING'),0),
     'sales',coalesce(sum(amount) FILTER(WHERE kind='SALE'),0),
     'supply',coalesce(sum(amount) FILTER(WHERE kind='SUPPLY'),0),
     'adjustments',coalesce(sum(amount) FILTER(WHERE kind='ADJUSTMENT'),0),
     'withdrawals',coalesce(sum(amount) FILTER(WHERE kind='WITHDRAWAL'),0),
     'refunds',coalesce(sum(amount) FILTER(WHERE kind='REFUND'),0),
     'inflow',coalesce(sum(incoming),0),'outflow',coalesce(sum(outgoing),0),
     'balance',coalesce(sum(signed),0),'cash_balance',coalesce(sum(signed) FILTER(WHERE method='CASH'),0)
   ) || (SELECT jsonb_build_object(
     'closing_difference',coalesce(sum(diff) FILTER(WHERE closing),0),
     'shortage',coalesce(sum(diff) FILTER(WHERE closing AND diff<0),0),
     'overage',coalesce(sum(diff) FILTER(WHERE closing AND diff>0),0),
     'sessions_open',count(*) FILTER(WHERE listed AND status='OPEN'),
     'sessions_closed',count(*) FILTER(WHERE listed AND status<>'OPEN'),
     'sessions_pending',count(*) FILTER(WHERE listed AND status='CLOSED'),
     'sessions_reconciled',count(*) FILTER(WHERE listed AND status='RECONCILED')
   ) FROM selected s WHERE s.cur=p.cur) stats
   FROM periods p LEFT JOIN flows USING(cur) GROUP BY p.cur
 ), timeline AS (
   SELECT stamp,sum(incoming) inflow,sum(outgoing) outflow,sum(sum(signed)) OVER(ORDER BY stamp) balance
   FROM flows WHERE cur GROUP BY stamp
 ), methods AS (
   SELECT method,(jsonb_build_object('CASH','Dinheiro','PIX','PIX','CREDIT','Crédito','DEBIT','Débito',
     'VOUCHER','Vale-refeição','OTHER','Outros')->>method) label,
     sum(incoming) inflow,sum(outgoing) outflow,sum(signed) balance
   FROM flows WHERE cur GROUP BY method
 ), kinds AS (
   SELECT kind,sum(signed) balance FROM flows WHERE cur GROUP BY kind
 ), names AS (
   SELECT c.id,c.operator_id,c.register_id,c.opened_at,concat(r.number,' · ',r.name) register,
     public._pdv_operator_name(p_tenant,c.operator_id) operator_name,sp.avatar_url avatar
   FROM candidates c JOIN public.pdv_registers r ON r.tenant_id=p_tenant AND r.id=c.register_id
   LEFT JOIN public.staff_profiles sp ON sp.tenant_id=p_tenant AND sp.user_id=c.operator_id
   WHERE c.cur AND c.listed
 ), page AS (
   SELECT * FROM selected WHERE cur AND listed ORDER BY opened_at DESC,id LIMIT 50
   OFFSET 50*(coalesce((p_filters->>'page')::bigint,1)-1)
 ), session_totals AS (
   SELECT session_id,sum(amount) FILTER(WHERE kind='SALE') total,
     sum(amount) FILTER(WHERE kind='WITHDRAWAL') withdrawal,
     sum(amount) FILTER(WHERE kind='SUPPLY') supply,sum(amount) FILTER(WHERE kind='REFUND') return_total
   FROM flows WHERE cur GROUP BY session_id
 ), cards AS (
   SELECT n.*,s.closed_at,s.status,s.opening_float,coalesce(t.total,0) total,
     coalesce(t.withdrawal,0) withdrawal,coalesce(t.supply,0) supply,coalesce(t.return_total,0) return_total,
     CASE WHEN s.status='OPEN' THEN public._pdv_cash_expected(s.id) ELSE s.expected END expected,
     CASE WHEN s.status<>'OPEN' THEN s.counted END counted,
     CASE WHEN s.status<>'OPEN' THEN s.difference END difference,
     s.status='RECONCILED' reconciled,s.reconciled_at,
     CASE WHEN s.reconciled_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,s.reconciled_by) END reconciler
   FROM page s JOIN names n USING(id) LEFT JOIN session_totals t ON t.session_id=s.id
 )
 SELECT jsonb_build_object(
   'kpis',a.stats,'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(b.stats->>key)::numeric)
       /nullif(abs((b.stats->>key)::numeric),0),1)) FROM jsonb_each_text(a.stats)),
   'grain',grain,'series',coalesce((SELECT jsonb_agg(t ORDER BY stamp) FROM timeline t),'[]'),
   'by_method',coalesce((SELECT jsonb_agg(m ORDER BY method) FROM methods m),'[]'),
   'by_kind',coalesce((SELECT jsonb_agg(g ORDER BY kind) FROM kinds g),'[]'),
   'sessions',coalesce((SELECT jsonb_agg(c ORDER BY opened_at DESC,id) FROM cards c),'[]'),
   'count',(SELECT count(*) FROM selected WHERE cur AND listed),
   'options',(SELECT jsonb_build_object('register_id',jsonb_object_agg(register_id,register),
     'operator_id',jsonb_object_agg(operator_id,operator_name),
     'cash_session_id',jsonb_object_agg(id,register||' · '||to_char(opened_at AT TIME ZONE 'America/Sao_Paulo','DD/MM/YYYY HH24:MI')))
     FROM names)
 ) FROM totals a,totals b WHERE a.cur AND NOT b.cur);
END $$;

REVOKE ALL ON FUNCTION public.report_cash(uuid,timestamptz,timestamptz,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.report_cash(uuid,timestamptz,timestamptz,jsonb) TO authenticated;
CREATE TABLE private.pdv_e26_restore(signature text PRIMARY KEY,digest text NOT NULL);
REVOKE ALL ON private.pdv_e26_restore FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO private.pdv_e26_restore
SELECT 'public.report_cash(uuid,timestamptz,timestamptz,jsonb)',md5(pg_get_functiondef(oid)||proacl::text)
FROM pg_proc WHERE oid='public.report_cash(uuid,timestamptz,timestamptz,jsonb)'::regprocedure;
NOTIFY pgrst,'reload schema';
COMMIT;
