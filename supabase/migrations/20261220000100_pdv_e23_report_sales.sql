BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e22_restore') IS NULL
 OR to_regclass('public.pdv_sale_payments') IS NULL OR to_regclass('public.pdv_returns') IS NULL
 OR to_regclass('private.pdv_e23_restore') IS NOT NULL
 OR to_regclass('public.e23_orders_date') IS NOT NULL
 OR to_regclass('public.e23_orders_operator') IS NOT NULL
 OR to_regclass('public.e23_orders_session') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('report_sales','e23_channel'))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;

CREATE INDEX e23_orders_date ON public.orders(tenant_id,created_at);
CREATE INDEX e23_orders_operator ON public.orders(tenant_id,operator_id,created_at) WHERE operator_id IS NOT NULL;
CREATE INDEX e23_orders_session ON public.orders(tenant_id,cash_session_id) WHERE cash_session_id IS NOT NULL;

CREATE FUNCTION public.e23_channel(totem uuid, waiter uuid, tab_id uuid, origin text, fulfillment text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT CASE WHEN totem IS NOT NULL THEN 'TOTEM'
 WHEN waiter IS NOT NULL OR fulfillment='DINE_IN' OR tab_id IS NOT NULL THEN 'MESA'
 WHEN origin='pos' THEN 'BALCAO_PDV'
 WHEN fulfillment='DELIVERY' THEN 'DELIVERY'
 WHEN fulfillment='PICKUP' THEN 'RETIRADA' ELSE 'OUTROS' END
$$;
REVOKE ALL ON FUNCTION public.e23_channel FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.report_sales(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_filters jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
 f alias for p_filters;
 prev_start timestamptz;
 grain text;
 result jsonb;
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(p_tenant,'view_reports') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
 IF jsonb_typeof(f) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS (SELECT FROM jsonb_each(f) WHERE NOT CASE
 WHEN key='page' THEN jsonb_typeof(value)='number' AND value::text ~ '^[1-9][0-9]{0,8}$'
 WHEN key IN ('register_id','cash_session_id','operator_id','category_id','product_id')
 THEN jsonb_typeof(value)='string' AND f->>key ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
 WHEN key='channel' THEN value IN (SELECT jsonb_array_elements('["TOTEM","MESA","BALCAO_PDV","DELIVERY","RETIRADA","OUTROS"]'))
 WHEN key='payment_method' THEN value IN (SELECT jsonb_array_elements('["PIX","CASH","CREDIT_CARD","DEBIT_CARD","MEAL_VOUCHER","OTHER"]'))
 ELSE false END) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 prev_start:=p_from-(p_to-p_from);
 grain:=CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;

 WITH refunds AS (
   SELECT order_id,total_amount,created_at>=p_from AS current_period
   FROM public.pdv_returns WHERE tenant_id=p_tenant AND created_at>=prev_start AND created_at<p_to
 ), candidates AS (
   SELECT id FROM public.orders WHERE tenant_id=p_tenant AND created_at>=prev_start AND created_at<p_to
     AND status<>'CANCELLED' AND NOT awaiting_online_payment
   UNION SELECT order_id FROM refunds
 ), base AS (
   SELECT o.id,o.order_number,o.created_at,o.total_amount,o.customer_id,o.payment_method,
     o.register_id,o.cash_session_id,coalesce(o.operator_id,o.waiter_id) AS staff,
     public.e23_channel(o.totem_device_id,o.waiter_id,o.tab_id,o.origin,o.fulfillment_type) AS channel,
     o.created_at>=prev_start AND o.created_at<p_to AND o.status<>'CANCELLED' AND NOT o.awaiting_online_payment AS valid
   FROM candidates k JOIN public.orders o ON o.id=k.id AND o.tenant_id=p_tenant
 ), payments AS (
   SELECT b.id,coalesce(p.method,b.payment_method) AS method,coalesce(p.amount,b.total_amount) AS amount
   FROM base b LEFT JOIN public.pdv_sale_payments p ON p.order_id=b.id AND p.tenant_id=p_tenant
 ), lines AS (
   SELECT b.id,i.product_id,i.product_name,i.quantity,i.total_price,nullif(btrim(p.image_url),'') AS photo,
     p.category_id,coalesce(c.name,'Geral / Sem Categoria') AS category
   FROM base b JOIN public.order_items i ON i.order_id=b.id
   LEFT JOIN public.products p ON p.id=i.product_id AND p.tenant_id=p_tenant
   LEFT JOIN public.categories c ON c.id=p.category_id AND c.tenant_id=p_tenant
 ), staff_names AS (
   SELECT staff,coalesce(s.display_name,nullif(btrim(u.name),''),'Operador') AS name,
     coalesce(s.avatar_url,u.avatar_url) AS avatar
   FROM (SELECT DISTINCT staff FROM base WHERE staff IS NOT NULL) a
   LEFT JOIN public.staff_profiles s ON s.user_id=a.staff AND s.tenant_id=p_tenant
   LEFT JOIN public.users u ON u.id=a.staff
 ), matched AS (
   SELECT b.*,b.created_at>=p_from AS current_period FROM base b
   WHERE (NOT f?'register_id' OR register_id=(f->>'register_id')::uuid)
     AND (NOT f?'cash_session_id' OR cash_session_id=(f->>'cash_session_id')::uuid)
     AND (NOT f?'operator_id' OR staff=(f->>'operator_id')::uuid)
     AND (NOT f?'channel' OR channel=f->>'channel')
     AND (NOT f?'payment_method' OR id IN (SELECT id FROM payments WHERE method=f->>'payment_method'))
     AND (NOT (f ?| array['product_id','category_id']) OR id IN (
       SELECT id FROM lines WHERE (NOT f?'product_id' OR product_id=(f->>'product_id')::uuid)
       AND (NOT f?'category_id' OR category_id=(f->>'category_id')::uuid)))
 ), sales AS (
   SELECT * FROM matched WHERE valid AND current_period
 ), stats AS (
   SELECT period,round(coalesce(sum(total_amount),0),2) AS revenue,count(id) AS orders,
     count(distinct customer_id) AS customers,
     coalesce((SELECT sum(r.total_amount) FROM refunds r JOIN matched m ON m.id=r.order_id WHERE r.current_period=period),0) AS returns,
     coalesce((SELECT sum(l.quantity) FROM lines l JOIN matched m USING(id) WHERE m.valid AND m.current_period=period),0) AS qty
   FROM (VALUES(true),(false)) periods(period) LEFT JOIN matched ON valid AND current_period=period GROUP BY period
 ), metrics AS (
   SELECT period,jsonb_build_object('revenue',revenue,'orders',orders,'customers',customers,'returns',returns,
     'net_revenue',revenue-returns,'average_ticket',coalesce(round(revenue/nullif(orders,0),2),0),
     'items_per_sale',coalesce(round(qty/nullif(orders,0),2),0)) AS k FROM stats
 ), buckets AS (
   SELECT date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') AS stamp,sum(total_amount) AS revenue
   FROM sales GROUP BY 1
 ), series AS (
   SELECT stamp,coalesce(revenue,0) AS revenue FROM generate_series(
     date_trunc(grain,p_from AT TIME ZONE 'America/Sao_Paulo'),
     date_trunc(grain,(p_to-interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
     ('1 '||grain)::interval) stamp LEFT JOIN buckets USING(stamp)
 ), channels AS (
   SELECT channel,sum(total_amount) AS revenue,count(*) AS orders FROM sales GROUP BY channel
 ), methods AS (
   SELECT method,sum(amount) AS revenue FROM sales JOIN payments USING(id) GROUP BY method
 ), products AS (
   SELECT product_id,max(product_name) AS name,max(photo) AS photo,max(category) AS category,
     sum(quantity) AS quantity,sum(total_price) AS revenue FROM lines JOIN sales USING(id)
   GROUP BY product_id,CASE WHEN product_id IS NULL THEN product_name END ORDER BY revenue DESC,name LIMIT 10
 ), categories AS (
   SELECT category_id,category AS name,sum(total_price) AS revenue FROM lines JOIN sales USING(id) GROUP BY category_id,category
 ), operators AS (
   SELECT staff,name,avatar,count(*) AS orders,sum(total_amount) AS revenue,round(avg(total_amount),2) AS average_ticket
   FROM sales JOIN staff_names USING(staff) GROUP BY staff,name,avatar
 ), detail AS (
   SELECT id,order_number,created_at,channel,n.name AS operator,total_amount,
     ARRAY(SELECT DISTINCT method FROM payments p WHERE p.id=s.id ORDER BY method) AS methods,
     (SELECT jsonb_agg(jsonb_build_object('name',product_name,'quantity',quantity)) FROM lines l WHERE l.id=s.id) AS items
   FROM sales s LEFT JOIN staff_names n USING(staff) ORDER BY created_at DESC,id
   LIMIT 50 OFFSET 50::bigint*(coalesce((f->>'page')::int,1)-1)
 )
 SELECT jsonb_build_object(
   'kpis',a.k,'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(b.k->>key)::numeric)/nullif(abs((b.k->>key)::numeric),0),1)) FROM jsonb_each_text(a.k)),
   'grain',grain,'series',(SELECT jsonb_agg(x ORDER BY stamp) FROM series x),
   'by_channel',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM channels x),'[]'),
   'by_payment',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM methods x),'[]'),
   'top_products',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM products x),'[]'),
   'by_category',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM categories x),'[]'),
   'operators',coalesce((SELECT jsonb_agg(x ORDER BY revenue DESC) FROM operators x),'[]'),
   'detail',coalesce((SELECT jsonb_agg(to_jsonb(x) - 'id' ORDER BY created_at DESC,id) FROM detail x),'[]'),
   'options',jsonb_build_object(
     'operator_id',(SELECT jsonb_object_agg(staff,name) FROM staff_names),
     'register_id',(SELECT jsonb_object_agg(id,number||' · '||name) FROM public.pdv_registers WHERE tenant_id=p_tenant),
     'cash_session_id',(SELECT jsonb_object_agg(s.id,r.number||' · '||to_char(s.opened_at AT TIME ZONE 'America/Sao_Paulo','DD/MM/YYYY HH24:MI'))
       FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id=s.register_id AND r.tenant_id=p_tenant
       WHERE s.tenant_id=p_tenant AND s.id IN (SELECT cash_session_id FROM base)),
     'category_id',(SELECT jsonb_object_agg(id,name) FROM public.categories WHERE tenant_id=p_tenant),
     'product_id',(SELECT jsonb_object_agg(id,name) FROM public.products WHERE tenant_id=p_tenant)
   )
 ) INTO result FROM metrics a,metrics b WHERE a.period AND NOT b.period;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.report_sales FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.report_sales TO authenticated;
CREATE TABLE private.pdv_e23_restore(signature text PRIMARY KEY,digest text NOT NULL);
REVOKE ALL ON private.pdv_e23_restore FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO private.pdv_e23_restore
 SELECT 'public.'||proname||'('||oidvectortypes(proargtypes)||')',md5(pg_get_functiondef(oid)||proacl::text)
 FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('report_sales','e23_channel');
NOTIFY pgrst,'reload schema';
COMMIT;
