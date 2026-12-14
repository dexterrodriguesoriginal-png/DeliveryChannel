BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e26_restore') IS NULL OR to_regclass('public.pdv_returns') IS NULL
 OR to_regclass('public.pdv_return_items') IS NULL OR to_regclass('private.pdv_e27_restore') IS NOT NULL
 OR to_regclass('public.commission_rules') IS NOT NULL OR to_regclass('public.e27_target') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN
 ('list_commission_rules','save_commission_rule','end_commission_rule','report_commission','report_commission_detail')
 OR pronamespace='private'::regnamespace AND proname='e27_lines')
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;

CREATE TABLE public.commission_rules(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.tenants,
 scope text NOT NULL CHECK(scope IN ('DEFAULT','ROLE','STAFF')),
 scope_ref text CHECK ((scope='DEFAULT')=(scope_ref IS NULL)),
 percent numeric(5,2) NOT NULL CHECK(percent BETWEEN 0 AND 100),
 base text NOT NULL DEFAULT 'NET_SALES' CHECK(base IN ('NET_SALES','GROSS')),
 include_delivery_fee boolean NOT NULL DEFAULT false,
 valid_from date NOT NULL, valid_to date CHECK(valid_to>=valid_from),
 created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX e27_target ON public.commission_rules(tenant_id,scope,scope_ref,valid_from DESC);
ALTER TABLE public.commission_rules ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.commission_rules FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.list_commission_rules(p_tenant uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE 
 today date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_finances') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 RETURN (
 WITH targets AS (
   SELECT r.*,CASE scope WHEN 'DEFAULT' THEN 'Padrão da loja' WHEN 'ROLE' THEN ro.name
    ELSE public._pdv_operator_name(p_tenant,scope_ref::uuid) END AS name,s.avatar_url avatar
   FROM public.commission_rules r
   LEFT JOIN public.roles ro ON scope='ROLE' AND ro.id=scope_ref
   LEFT JOIN public.staff_profiles s ON scope='STAFF' AND s.user_id::text=scope_ref AND s.tenant_id=p_tenant
   WHERE r.tenant_id=p_tenant
 ), history AS (SELECT * FROM targets WHERE valid_to<today ORDER BY valid_to DESC,id LIMIT 50),
 staff AS (
   SELECT t.user_id,public._pdv_operator_name(p_tenant,t.user_id) name,s.avatar_url avatar,t.role_id role
   FROM public.tenant_users t LEFT JOIN public.staff_profiles s USING(tenant_id,user_id)
   WHERE t.tenant_id=p_tenant AND t.status='ACTIVE'
 ), roles AS (SELECT id,name FROM public.roles WHERE id NOT IN ('OWNER','CUSTOMER','SUPER_ADMIN','CEO'))
 SELECT jsonb_build_object(
 'rules',coalesce((SELECT jsonb_agg(t ORDER BY valid_from) FROM targets t WHERE valid_to IS NULL OR valid_to>=today),'[]'),
 'history',coalesce((SELECT jsonb_agg(h ORDER BY valid_to DESC) FROM history h),'[]'),
 'staff',coalesce((SELECT jsonb_agg(s ORDER BY name) FROM staff s),'[]'),
 'roles',coalesce((SELECT jsonb_agg(r ORDER BY name) FROM roles r),'[]')));
END $$;
REVOKE ALL ON FUNCTION public.list_commission_rules(uuid) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.list_commission_rules(uuid) TO authenticated;

CREATE FUNCTION public.save_commission_rule(p_tenant uuid,p_scope text,p_scope_ref text,p_percent numeric,p_base text,p_include_delivery_fee boolean,p_valid_from date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE saved public.commission_rules;
 today date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_finances') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_tenant::text,27));
 IF p_scope IS NULL OR p_scope NOT IN ('DEFAULT','ROLE','STAFF')
 OR (p_scope='DEFAULT')<>(p_scope_ref IS NULL)
 OR p_base IS NULL OR p_base NOT IN ('NET_SALES','GROSS') OR p_include_delivery_fee IS NULL
 OR (p_scope='ROLE' AND (p_scope_ref IN ('OWNER','CUSTOMER','SUPER_ADMIN','CEO')
 OR NOT EXISTS(SELECT FROM public.roles WHERE id=p_scope_ref))) THEN RAISE EXCEPTION 'INVALID_SCOPE'; END IF;
 IF p_scope='STAFF' AND NOT EXISTS(SELECT FROM public.tenant_users
 WHERE tenant_id=p_tenant AND user_id::text=p_scope_ref AND status='ACTIVE')
 THEN RAISE EXCEPTION 'STAFF_NOT_IN_STORE'; END IF;
 IF p_percent IS NULL OR p_percent NOT BETWEEN 0 AND 100 OR round(p_percent,2)<>p_percent
 THEN RAISE EXCEPTION 'INVALID_PERCENT'; END IF;
 IF p_valid_from IS NULL OR NOT isfinite(p_valid_from) OR p_valid_from<today THEN RAISE EXCEPTION 'INVALID_DATE'; END IF;

 -- Replace only a same-day start. Preserve later scheduled changes.
 DELETE FROM public.commission_rules WHERE tenant_id=p_tenant AND scope=p_scope
 AND scope_ref IS NOT DISTINCT FROM p_scope_ref AND valid_from=p_valid_from;
 UPDATE public.commission_rules SET valid_to=p_valid_from-1 WHERE tenant_id=p_tenant AND scope=p_scope
 AND scope_ref IS NOT DISTINCT FROM p_scope_ref AND valid_from<p_valid_from AND (valid_to IS NULL OR valid_to>=p_valid_from);
 INSERT INTO public.commission_rules(tenant_id,scope,scope_ref,percent,base,include_delivery_fee,valid_from,valid_to,created_by)
 SELECT p_tenant,p_scope,p_scope_ref,p_percent,p_base,p_include_delivery_fee,p_valid_from,min(valid_from)-1,auth.uid()
 FROM public.commission_rules WHERE tenant_id=p_tenant AND scope=p_scope
 AND scope_ref IS NOT DISTINCT FROM p_scope_ref AND valid_from>p_valid_from RETURNING * INTO saved;
 RETURN to_jsonb(saved);
END $$;
REVOKE ALL ON FUNCTION public.save_commission_rule(uuid,text,text,numeric,text,boolean,date) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.save_commission_rule(uuid,text,text,numeric,text,boolean,date) TO authenticated;

CREATE FUNCTION public.end_commission_rule(p_tenant uuid,p_rule uuid,p_valid_to date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE r public.commission_rules;
 today date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_finances') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_tenant::text,27));
 SELECT * INTO r FROM public.commission_rules WHERE tenant_id=p_tenant AND id=p_rule;
 IF NOT FOUND OR r.valid_to<today OR p_valid_to IS NULL OR NOT isfinite(p_valid_to) OR p_valid_to<today-1
 THEN RAISE EXCEPTION 'INVALID_DATE'; END IF;
 IF r.valid_from>today OR p_valid_to<r.valid_from THEN
   DELETE FROM public.commission_rules WHERE id=r.id;
   RETURN jsonb_build_object('removed',true);
 END IF;
 IF p_valid_to>r.valid_to THEN RAISE EXCEPTION 'INVALID_DATE'; END IF;
 UPDATE public.commission_rules SET valid_to=p_valid_to WHERE id=r.id RETURNING * INTO r;
 RETURN to_jsonb(r);
END $$;
REVOKE ALL ON FUNCTION public.end_commission_rule(uuid,uuid,date) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.end_commission_rule(uuid,uuid,date) TO authenticated;

-- One event per sale or refund. Resolve both against the original sale date.
CREATE FUNCTION private.e27_lines(t uuid,lo timestamptz,hi timestamptz)
RETURNS TABLE(event_id uuid,order_number integer,created_at timestamptz,channel text,register_id uuid,
 user_id uuid,role text,kind text,base numeric,percent numeric,commission numeric,rule_label text)
LANGUAGE sql STABLE SET search_path='' AS $$
 WITH events AS (
   SELECT o.id event_id,o.id order_id,o.created_at,'SALE' kind,NULL::numeric refund
   FROM public.orders o WHERE o.tenant_id=t AND o.created_at>=lo AND o.created_at<hi
   AND o.status<>'CANCELLED' AND NOT o.awaiting_online_payment
   UNION ALL
   SELECT r.id,r.order_id,r.created_at,'RETURN',r.total_amount FROM public.pdv_returns r
   WHERE r.tenant_id=t AND r.created_at>=lo AND r.created_at<hi
 ), priced AS (
   SELECT e.event_id,o.order_number,e.created_at,
     public.e23_channel(o.totem_device_id,o.waiter_id,o.tab_id,o.origin,o.fulfillment_type) channel,
     o.register_id,a.staff,u.role_id::text,e.kind,
     coalesce(-e.refund,CASE WHEN rule.base='GROSS' THEN o.subtotal ELSE o.total_amount-o.delivery_fee END
       + CASE WHEN rule.include_delivery_fee THEN o.delivery_fee ELSE 0 END) amount,
     coalesce(rule.percent,0) rate,rule.scope
   FROM events e JOIN public.orders o ON o.id=e.order_id AND o.tenant_id=t
   CROSS JOIN LATERAL (SELECT coalesce(o.operator_id,o.waiter_id) staff) a
   LEFT JOIN public.tenant_users u ON u.tenant_id=t AND u.user_id=a.staff
   LEFT JOIN LATERAL (
     SELECT c.* FROM public.commission_rules c WHERE c.tenant_id=t AND a.staff IS NOT NULL
     AND (o.created_at AT TIME ZONE 'America/Sao_Paulo')::date BETWEEN c.valid_from AND coalesce(c.valid_to,'infinity')
     AND (c.scope='DEFAULT' OR c.scope='ROLE' AND c.scope_ref=u.role_id OR c.scope='STAFF' AND c.scope_ref=a.staff::text)
     ORDER BY CASE c.scope WHEN 'STAFF' THEN 1 WHEN 'ROLE' THEN 2 ELSE 3 END LIMIT 1
   ) rule ON true WHERE a.staff IS NOT NULL OR e.kind='SALE'
 )
 SELECT event_id,order_number,created_at,channel,register_id,staff,role_id,kind,amount,rate,
 round(amount*rate/100,2),coalesce(replace(trim_scale(rate)::text,'.',',')||'% · '||
 CASE scope WHEN 'STAFF' THEN 'por pessoa' WHEN 'ROLE' THEN 'por função' WHEN 'DEFAULT' THEN 'padrão' END,'sem regra')
 FROM priced
$$;
REVOKE ALL ON FUNCTION private.e27_lines(uuid,timestamptz,timestamptz) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.report_commission(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_filters jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE f jsonb:=p_filters; grain text;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF jsonb_typeof(f) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS (SELECT FROM jsonb_each(f) WHERE NOT CASE
   WHEN key IN ('operator_id','register_id') THEN jsonb_typeof(value)='string' AND f->>key ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
   WHEN key='role' THEN EXISTS(SELECT FROM public.roles WHERE id=f->>key)
   WHEN key='channel' THEN jsonb_typeof(value)='string' AND f->>key IN ('TOTEM','MESA','BALCAO_PDV','DELIVERY','RETIRADA','OUTROS')
   WHEN key='page' THEN jsonb_typeof(value)='number' AND f->>key ~ '^[1-9][0-9]{0,8}$'
   ELSE false END) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 grain := CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;
 RETURN (
 WITH events AS (
   SELECT *,created_at>=p_from cur FROM private.e27_lines(p_tenant,p_from-(p_to-p_from),p_to)
 ), matched AS (
   SELECT * FROM events WHERE (NOT f?'operator_id' OR user_id=(f->>'operator_id')::uuid)
   AND (NOT f?'register_id' OR register_id=(f->>'register_id')::uuid)
   AND (NOT f?'role' OR role=f->>'role') AND (NOT f?'channel' OR channel=f->>'channel')
 ), totals AS (
   SELECT cur,coalesce(sum(commission),0) commission,coalesce(sum(base) FILTER(WHERE user_id IS NOT NULL),0) base,
   coalesce(sum(commission) FILTER(WHERE kind='SALE'),0) gross_commission,
   coalesce(-sum(commission) FILTER(WHERE kind='RETURN'),0) returns_commission,
   count(user_id) FILTER(WHERE kind='SALE') orders,count(*) FILTER(WHERE kind='RETURN') returns,
   count(DISTINCT user_id) staff_count,coalesce(sum(base) FILTER(WHERE user_id IS NULL),0) unassigned_sales,
   count(kind) FILTER(WHERE user_id IS NULL) unassigned_orders
   FROM (VALUES(true),(false)) periods(cur) LEFT JOIN matched USING(cur) GROUP BY cur
 ), metrics AS (
   SELECT cur,to_jsonb(t)-'cur'||jsonb_build_object('effective_percent',coalesce(round(100*commission/nullif(base,0),1),0)) k FROM totals t
 ), staff AS (
   SELECT user_id,role,string_agg(DISTINCT rule_label,' / ' ORDER BY rule_label) rule_label,
   count(*) FILTER(WHERE kind='SALE') orders,sum(base) base,sum(commission) commission,
   coalesce(sum(commission) FILTER(WHERE kind='SALE'),0) gross_commission,
   coalesce(-sum(commission) FILTER(WHERE kind='RETURN'),0) returns_commission,
   coalesce(round(100*sum(commission)/nullif(sum(base),0),1),0) effective_percent
   FROM matched WHERE cur AND user_id IS NOT NULL GROUP BY user_id,role
 ), page AS (
   SELECT s.*,public._pdv_operator_name(p_tenant,s.user_id) name,p.avatar_url avatar
   FROM staff s LEFT JOIN public.staff_profiles p ON p.user_id=s.user_id AND p.tenant_id=p_tenant
   ORDER BY commission DESC,s.user_id LIMIT 50 OFFSET 50::bigint*(coalesce((f->>'page')::int,1)-1)
 ), roles AS (
   SELECT role,sum(commission) commission,sum(base) base,sum(orders) orders FROM staff GROUP BY role
 ), buckets AS (
   SELECT date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') stamp,sum(commission) commission
   FROM matched WHERE cur GROUP BY 1
 ), series AS (
   SELECT stamp,coalesce(commission,0) commission FROM generate_series(
     date_trunc(grain,p_from AT TIME ZONE 'America/Sao_Paulo'),
     date_trunc(grain,(p_to-interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
     ('1 '||grain)::interval) stamp LEFT JOIN buckets USING(stamp)
 ), opts AS (SELECT DISTINCT user_id,role,register_id FROM events WHERE cur)
 SELECT jsonb_build_object('kpis',a.k,
   'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(b.k->>key)::numeric)/nullif(abs((b.k->>key)::numeric),0),1)) FROM jsonb_each_text(a.k)),
   'grain',grain,'series',(SELECT jsonb_agg(x ORDER BY stamp) FROM series x),
   'by_staff',coalesce((SELECT jsonb_agg(x ORDER BY commission DESC,user_id) FROM page x),'[]'),
   'by_role',coalesce((SELECT jsonb_agg(x ORDER BY commission DESC) FROM roles x),'[]'),
   'has_rules',EXISTS(SELECT FROM public.commission_rules WHERE tenant_id=p_tenant),
   'options',jsonb_build_object(
     'operator_id',(SELECT jsonb_object_agg(user_id,public._pdv_operator_name(p_tenant,user_id)) FROM opts WHERE user_id IS NOT NULL),
     'role',(SELECT jsonb_object_agg(id,name) FROM public.roles WHERE id IN (SELECT role FROM opts)),
     'register_id',(SELECT jsonb_object_agg(id,number||' · '||name) FROM public.pdv_registers WHERE tenant_id=p_tenant AND id IN (SELECT register_id FROM opts))))
 FROM metrics a,metrics b WHERE a.cur AND NOT b.cur);
END $$;
REVOKE ALL ON FUNCTION public.report_commission(uuid,timestamptz,timestamptz,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.report_commission(uuid,timestamptz,timestamptz,jsonb) TO authenticated;

CREATE FUNCTION public.report_commission_detail(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_staff uuid,p_page int DEFAULT 1)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE 
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF p_staff IS NULL OR p_page IS NULL OR p_page<1 THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 RETURN (
 WITH events AS (
   SELECT event_id,order_number,created_at,channel,base,percent,commission,kind AS type
   FROM private.e27_lines(p_tenant,p_from,p_to) WHERE user_id=p_staff
 ), page AS (SELECT * FROM events ORDER BY created_at DESC,event_id LIMIT 50 OFFSET 50::bigint*(p_page-1))
 SELECT jsonb_build_object('count',(SELECT count(*) FROM events),
 'rows',coalesce(jsonb_agg(to_jsonb(x)-'event_id' ORDER BY created_at DESC,event_id),'[]')) FROM page x);
END $$;
REVOKE ALL ON FUNCTION public.report_commission_detail(uuid,timestamptz,timestamptz,uuid,int) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.report_commission_detail(uuid,timestamptz,timestamptz,uuid,int) TO authenticated;

CREATE TABLE private.pdv_e27_restore(signature text PRIMARY KEY,digest text NOT NULL);
REVOKE ALL ON private.pdv_e27_restore FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO private.pdv_e27_restore
SELECT signature,md5(pg_get_functiondef(p.oid)||p.proacl::text)
FROM unnest(ARRAY[
 'public.list_commission_rules(uuid)',
 'public.save_commission_rule(uuid,text,text,numeric,text,boolean,date)',
 'public.end_commission_rule(uuid,uuid,date)',
 'private.e27_lines(uuid,timestamptz,timestamptz)',
 'public.report_commission(uuid,timestamptz,timestamptz,jsonb)',
 'public.report_commission_detail(uuid,timestamptz,timestamptz,uuid,int)'
]) signature JOIN pg_proc p ON p.oid=to_regprocedure(signature);
NOTIFY pgrst,'reload schema';
COMMIT;
