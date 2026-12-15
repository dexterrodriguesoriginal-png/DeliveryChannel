BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e28_restore') IS NULL OR to_regclass('public.product_cost_history') IS NULL
 OR to_regclass('public.pdv_returns') IS NULL OR to_regclass('public.pdv_return_items') IS NULL
 OR NOT EXISTS (SELECT FROM information_schema.columns WHERE table_schema='public' AND table_name='order_items' AND column_name='unit_cost')
 OR to_regclass('private.pdv_e29_restore') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE (pronamespace='private'::regnamespace AND proname IN ('e29_lines','e29_check'))
 OR (pronamespace='public'::regnamespace AND proname IN ('report_profitability','report_profitability_detail')))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;
CREATE TABLE private.pdv_e29_restore(signature text PRIMARY KEY,digest text NOT NULL);
REVOKE ALL ON private.pdv_e29_restore FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION private.e29_check(t uuid,a timestamptz,b timestamptz) RETURNS void
LANGUAGE plpgsql STABLE SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR public.has_store_permission(t,'view_finances') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF a IS NULL OR b IS NULL OR NOT isfinite(a) OR NOT isfinite(b) OR b<=a OR b-a>interval '366 days'
 THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
END $$;

CREATE FUNCTION private.e29_lines(t uuid,a timestamptz,b timestamptz)
RETURNS TABLE(line_id uuid,event_id uuid,order_number int,created_at timestamptz,channel text,
 product_id uuid,product text,photo text,category_id uuid,category text,customer_id uuid,customer text,
 quantity numeric,revenue numeric,unit_cost numeric,origin text,estimated_on text,restocked boolean,cost numeric,profit numeric)
LANGUAGE sql STABLE SET search_path='' AS $$
 -- Include original lines even when only the return falls in this window.
 WITH refunds AS (
  SELECT r.id,r.order_id,r.created_at,i.order_item_id,i.amount,i.quantity,i.restocked
  FROM public.pdv_returns r JOIN public.pdv_return_items i ON i.return_id=r.id
  WHERE r.tenant_id=t AND r.created_at>=a AND r.created_at<b
 ), shares AS (
  SELECT o.id oid,o.created_at sold,o.order_number,o.customer_id,
   public.e23_channel(o.totem_device_id,o.waiter_id,o.tab_id,o.origin,o.fulfillment_type) channel,
   i.id,i.product_id,i.product_name,i.quantity,i.total_price,i.unit_cost,coalesce(o.discount,0) discount,
   coalesce(round(o.discount*i.total_price/nullif(o.subtotal,0),2),0) share,
   row_number() OVER (PARTITION BY o.id ORDER BY i.total_price DESC,i.id) pos
  FROM public.orders o JOIN public.order_items i ON i.order_id=o.id
  WHERE o.tenant_id=t AND o.status<>'CANCELLED' AND NOT o.awaiting_online_payment
   AND ((o.created_at>=a AND o.created_at<b) OR o.id IN (SELECT order_id FROM refunds))
 -- Allocate before product filtering. The largest line absorbs rounding cents.
 ), priced AS (
  SELECT s.*,total_price-share-CASE WHEN pos=1 THEN discount-sum(share) OVER (PARTITION BY oid) ELSE 0 END net,
   CASE WHEN product_id IS NULL THEN NULL WHEN unit_cost>0 THEN unit_cost WHEN h.cost>0 THEN h.cost END price,
   CASE WHEN product_id IS NULL THEN 'NONE' WHEN unit_cost>0 THEN 'SALE' WHEN coalesce(h.cost,0)<=0 THEN 'NONE'
    WHEN h.effective_from<=sold THEN 'HISTORY' ELSE 'ESTIMATED' END source,
   CASE WHEN h.cost>0 AND h.effective_from>sold THEN to_char(h.effective_from AT TIME ZONE 'America/Sao_Paulo','DD/MM') END estimated
  FROM shares s LEFT JOIN LATERAL (
   SELECT x.cost,x.effective_from FROM public.product_cost_history x
   WHERE x.tenant_id=t AND x.product_id=s.product_id AND coalesce(s.unit_cost,0)<=0
    -- The cost in force at the sale wins even when it is zero or unknown: never borrow an older cost.
    AND (x.effective_from<=s.sold OR (x.source='backfill' AND x.cost>0))
   ORDER BY (x.effective_from<=s.sold) DESC,x.effective_from DESC,x.id DESC LIMIT 1
  ) h ON true
 ), events AS (
  SELECT id,oid event,sold stamp,quantity qty,net amount,NULL::boolean restock FROM priced WHERE sold>=a AND sold<b
  UNION ALL
  SELECT p.id,r.id,r.created_at,-r.quantity,-r.amount,r.restocked FROM priced p
  JOIN refunds r ON r.order_id=p.oid AND r.order_item_id=p.id
 )
 SELECT s.id,e.event,s.order_number,e.stamp,s.channel,s.product_id,coalesce(p.name,s.product_name),
  CASE WHEN trim(p.image_url) ~* '^https://' THEN trim(p.image_url) END,p.category_id,coalesce(c.name,'Sem categoria'),
  s.customer_id,coalesce(n[1]||CASE WHEN cardinality(n)>1 THEN ' '||left(n[cardinality(n)],1)||'.' ELSE '' END,'Sem cadastro'),
  e.qty,e.amount,s.price,s.source,s.estimated,e.restock,v.cost,CASE WHEN s.price IS NOT NULL THEN e.amount-v.cost END
 FROM events e JOIN priced s USING(id)
 LEFT JOIN public.products p ON p.id=s.product_id AND p.tenant_id=t
 LEFT JOIN public.categories c ON c.id=p.category_id AND c.tenant_id=t
 LEFT JOIN public.customers u ON u.id=s.customer_id AND u.tenant_id=t
 CROSS JOIN LATERAL (SELECT regexp_split_to_array(CASE WHEN u.name !~ '[@[:digit:]]' THEN nullif(trim(u.name),'') END,'\s+') n,
   s.price*CASE WHEN e.restock IS FALSE THEN 0 ELSE e.qty END cost) v
$$;

CREATE FUNCTION public.report_profitability(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_filters jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
 f alias FOR p_filters;
 grain text;
 mode_key text:=coalesce(f->>'view','PRODUCT');
 threshold numeric;
BEGIN
 PERFORM private.e29_check(p_tenant,p_from,p_to);
 IF jsonb_typeof(f) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS (SELECT FROM jsonb_each(f) WHERE (CASE
  WHEN key='page' THEN CASE WHEN jsonb_typeof(value)='number' THEN value::numeric>=1 AND trunc(value::numeric)=value::numeric ELSE false END
  WHEN key='low_margin' THEN CASE WHEN jsonb_typeof(value)='number' THEN value::numeric BETWEEN 0 AND 100 ELSE false END
  WHEN key IN ('product_id','category_id') THEN f->>key ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
  WHEN key='view' THEN f->>key IN ('PRODUCT','CATEGORY','CUSTOMER','PERIOD')
  WHEN key='channel' THEN f->>key IN ('TOTEM','MESA','BALCAO_PDV','DELIVERY','RETIRADA','OUTROS')
  ELSE false END) IS NOT TRUE) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 grain:=CASE WHEN p_to-p_from<=interval '2 days' THEN 'hour' ELSE 'day' END;
 threshold:=coalesce((f->>'low_margin')::numeric,20);
 RETURN (
 WITH base AS (
  SELECT *,created_at>=p_from current_period,date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') stamp
  FROM private.e29_lines(p_tenant,p_from-(p_to-p_from),p_to)
 ), lines AS (
  SELECT * FROM base WHERE (NOT f?'channel' OR channel=f->>'channel')
   AND (NOT f?'product_id' OR product_id=(f->>'product_id')::uuid)
   AND (NOT f?'category_id' OR category_id=(f->>'category_id')::uuid)
 -- Keep product and time aggregates independent of the selected dimension.
 ), grouped AS (
  SELECT current_period,d.kind,d.id,max(d.name) name,max(d.image) photo,sum(quantity) quantity,
   sum(revenue) revenue,sum(cost) cost,sum(profit) profit,
   100*sum(profit)/nullif(sum(revenue) FILTER(WHERE cost IS NOT NULL),0) margin,
   round(100*coalesce(sum(revenue) FILTER(WHERE cost IS NOT NULL),0)/nullif(sum(revenue),0),1) cost_coverage_percent,
   mode() WITHIN GROUP (ORDER BY origin) origin
  FROM lines CROSS JOIN LATERAL (VALUES
   ('PRODUCT',coalesce(product_id::text,'item:'||product),product,photo),
   ('CATEGORY',category_id::text,category,NULL),
   ('CUSTOMER',customer_id::text,customer,NULL),
   ('PERIOD',stamp::text,to_char(stamp,CASE grain WHEN 'hour' THEN 'DD/MM/YYYY HH24:MI' ELSE 'DD/MM/YYYY' END),NULL)
  ) d(kind,id,name,image)
  WHERE d.kind IN ('PRODUCT','PERIOD',mode_key)
  GROUP BY current_period,d.kind,d.id
 ), cards AS (
  SELECT *,to_jsonb(g)-'kind'-'current_period'-'margin'-'id'||jsonb_build_object(
   'margin_percent',round(margin,1),'product_id',CASE WHEN kind='PRODUCT' AND id NOT LIKE 'item:%' THEN id END) card
  FROM grouped g
 ), totals AS (
  SELECT flag,jsonb_build_object(
   'revenue',coalesce(sum(revenue),0),'cost',coalesce(sum(cost),0),'profit',coalesce(sum(profit),0),
   'margin_percent',round(100*sum(profit)/nullif(sum(revenue) FILTER(WHERE cost IS NOT NULL),0),1),
   'cost_coverage_percent',coalesce(round(100*sum(revenue) FILTER(WHERE cost IS NOT NULL)/nullif(sum(revenue),0),1),0),
   'revenue_without_cost',coalesce(sum(revenue) FILTER(WHERE origin='NONE'),0),
   'returns_revenue',coalesce(-sum(revenue) FILTER(WHERE restocked IS NOT NULL),0),
   'damaged_cost',coalesce(sum(-quantity*unit_cost) FILTER(WHERE restocked IS FALSE),0),
   'zero_or_missing_cost_products',count(distinct product_id) FILTER(WHERE origin='NONE'),
   'low_margin_count',(SELECT count(*) FROM grouped WHERE current_period=flag AND kind='PRODUCT' AND margin<threshold)
  ) k FROM (VALUES(true),(false)) periods(flag) LEFT JOIN lines ON current_period=flag GROUP BY flag
 ), selected AS (
  SELECT * FROM cards WHERE current_period AND kind=mode_key
 ), page_rows AS (
  SELECT * FROM selected ORDER BY CASE WHEN kind='PERIOD' THEN id END,profit DESC NULLS LAST,name,id
  LIMIT 50 OFFSET least(9223372036854775807::numeric,50*(coalesce((f->>'page')::numeric,1)-1))::bigint
 )
 SELECT jsonb_build_object(
  'kpis',a.k||jsonb_build_object('coverage_by_origin',(SELECT jsonb_object_agg(src,amount) FROM (
    SELECT src,coalesce(sum(revenue),0) amount FROM unnest(array['SALE','HISTORY','ESTIMATED','NONE']) src
    LEFT JOIN lines ON current_period AND origin=src GROUP BY src) x)),
  'delta',(SELECT jsonb_object_agg(key,round(100*(value::numeric-(z.k->>key)::numeric)/nullif(abs((z.k->>key)::numeric),0),1)) FROM jsonb_each_text(a.k)),
  'grain',grain,'series',ARRAY(SELECT jsonb_build_object('stamp',id,'name',name,'revenue',revenue,'profit',profit,'cost',cost)
    FROM grouped WHERE current_period AND kind='PERIOD' ORDER BY id),
  'count',(SELECT count(*) FROM selected),'rows',ARRAY(SELECT card FROM page_rows),
  'low_margin',ARRAY(SELECT card FROM cards WHERE current_period AND kind='PRODUCT' AND margin<threshold ORDER BY margin,id LIMIT 10),
  'options',jsonb_build_object('product_id',(SELECT jsonb_object_agg(product_id,product) FROM base WHERE current_period AND product_id IS NOT NULL),
   'category_id',(SELECT jsonb_object_agg(category_id,category) FROM base WHERE current_period AND category_id IS NOT NULL)))
 FROM totals a,totals z WHERE a.flag AND NOT z.flag);
END $$;

CREATE FUNCTION public.report_profitability_detail(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_product uuid,p_page int DEFAULT 1)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM private.e29_check(p_tenant,p_from,p_to);
 IF p_page IS NULL OR p_page<1 OR p_product IS NULL THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 RETURN (WITH items AS (
  SELECT line_id,event_id,order_number,created_at,channel,quantity,revenue,unit_cost,origin,cost,profit,restocked,
   round(100*profit/nullif(revenue,0),1) margin_percent,
   CASE origin WHEN 'SALE' THEN 'Custo da venda' WHEN 'HISTORY' THEN 'Custo do histórico'
    WHEN 'ESTIMATED' THEN 'Estimado pelo custo de '||estimated_on ELSE 'Sem custo' END origin_label
  FROM private.e29_lines(p_tenant,p_from,p_to) WHERE product_id=p_product
 ) SELECT jsonb_build_object('count',count(*),'totals',jsonb_build_object('quantity',sum(quantity),'revenue',sum(revenue),
  'cost',sum(cost),'profit',sum(profit),'margin_percent',round(100*sum(profit)/nullif(sum(revenue) FILTER(WHERE cost IS NOT NULL),0),1)),
  'rows',ARRAY(SELECT to_jsonb(i)-'line_id'-'event_id' FROM items i ORDER BY created_at DESC,event_id,line_id LIMIT 50 OFFSET 50::bigint*(p_page-1)))
 FROM items);
END $$;
REVOKE ALL ON FUNCTION private.e29_check(uuid,timestamptz,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.e29_lines(uuid,timestamptz,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.report_profitability(uuid,timestamptz,timestamptz,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.report_profitability(uuid,timestamptz,timestamptz,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.report_profitability_detail(uuid,timestamptz,timestamptz,uuid,int) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.report_profitability_detail(uuid,timestamptz,timestamptz,uuid,int) TO authenticated;
INSERT INTO private.pdv_e29_restore
SELECT signature,md5(pg_get_functiondef(oid)||proacl::text)
FROM unnest(ARRAY['private.e29_check(uuid,timestamptz,timestamptz)', 'private.e29_lines(uuid,timestamptz,timestamptz)', 'public.report_profitability(uuid,timestamptz,timestamptz,jsonb)', 'public.report_profitability_detail(uuid,timestamptz,timestamptz,uuid,int)']) signature JOIN pg_proc ON oid=signature::regprocedure;
NOTIFY pgrst,'reload schema';
COMMIT;
