-- OPENING_BALANCE é uma fotografia inicial, fora dos deltas e fluxos.
-- RESERVATION afeta o livro, não o fluxo físico. A view soma reservas ACTIVE
-- ao livro para obter o físico. Preservamos todas as linhas e sinais originais.
BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e27_restore') IS NULL OR to_regclass('public.inventory_movements') IS NULL
 OR to_regclass('public.stock_location_balances') IS NULL OR to_regclass('private.pdv_e28_restore') IS NOT NULL
 OR to_regclass('public.e28_movements_tenant_created') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE (pronamespace='public'::regnamespace AND proname IN ('report_stock','report_stock_detail','stock_low_summary'))
 OR (pronamespace='private'::regnamespace AND proname IN ('e28_balances','e28_group')))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;
CREATE INDEX e28_movements_tenant_created ON public.inventory_movements(tenant_id,created_at DESC);
CREATE TABLE private.pdv_e28_restore(signature text PRIMARY KEY,digest text NOT NULL);
REVOKE ALL ON private.pdv_e28_restore FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION private.e28_group(text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT CASE $1
 WHEN 'ENTRADA' THEN 'ENTRY'
 WHEN 'RECEIPT' THEN 'ENTRY'
 WHEN 'OPENING_BALANCE' THEN 'ENTRY'
 WHEN 'VENDA' THEN 'SALE'
 WHEN 'SALE' THEN 'SALE'
 WHEN 'CONSUMPTION' THEN 'SALE'
 WHEN 'SAIDA' THEN 'SALE'
 WHEN 'PERDA' THEN 'LOSS'
 WHEN 'LOSS' THEN 'LOSS'
 WHEN 'DAMAGE' THEN 'LOSS'
 WHEN 'EXPIRY' THEN 'LOSS'
 WHEN 'ESTORNO' THEN 'RETURN'
 WHEN 'CANCEL_RELEASE' THEN 'RETURN'
 WHEN 'CUSTOMER_RETURN' THEN 'RETURN'
 WHEN 'AJUSTE' THEN 'ADJUSTMENT'
 WHEN 'COUNT_ADJUSTMENT' THEN 'ADJUSTMENT'
 WHEN 'WEIGHT_CORRECTION' THEN 'ADJUSTMENT'
 WHEN 'TRANSFER_IN' THEN 'TRANSFER'
 WHEN 'TRANSFER_OUT' THEN 'TRANSFER'
 WHEN 'RESERVATION' THEN 'RESERVATION'
 END
$$;

CREATE FUNCTION private.e28_balances(uuid)
RETURNS TABLE(id uuid,name text,sku text,image_url text,category_id uuid,category text,location_id uuid,location text,
 unit text,physical numeric,reserved numeric,blocked numeric,available numeric,min_stock numeric,status text,
 cost_price numeric,value numeric,active boolean)
LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT b.product_id,b.product_name,p.sku,CASE WHEN p.image_url ~* '^https://[^/[:space:]]+' THEN p.image_url END,
 p.category_id,c.name,l.id,l.name,b.unit,b.physical_quantity,b.reserved_quantity,b.blocked_quantity,b.available_quantity,b.min_stock,
 CASE WHEN b.available_quantity<=0 THEN 'OUT_OF_STOCK' WHEN b.available_quantity<=b.min_stock THEN 'BELOW_MINIMUM' ELSE 'OK' END,
 b.cost_price,greatest(b.physical_quantity,0)*coalesce(b.cost_price,0),b.is_active
 FROM public.stock_location_balances b
 JOIN public.tenants t ON t.id=b.tenant_id
 JOIN public.products p ON p.tenant_id=t.id AND p.id=b.product_id
 JOIN public.stock_locations l ON l.tenant_id=t.id AND l.id=b.location_id
 LEFT JOIN public.categories c ON c.tenant_id=t.id AND c.id=p.category_id
 WHERE t.id=$1 AND (t.category<>'SALAO_BARBEARIA' OR b.stock_is_resale)
$$;

CREATE FUNCTION public.stock_low_summary(p_tenant uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR (public.has_store_permission(p_tenant,'view_reports') OR public._stock_staff(p_tenant)) IS NOT TRUE THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;

 RETURN (WITH alerts AS (
 SELECT DISTINCT ON(id) id,name,available,min_stock,unit,status FROM private.e28_balances(p_tenant)
 WHERE active AND available<=min_stock ORDER BY id,available,location_id
 )
 SELECT jsonb_build_object('below_minimum',count(*),'out_of_stock',count(*) FILTER(WHERE available<=0),
 'signature',md5(coalesce(string_agg(id::text,',' ORDER BY id),'')),
 'top',coalesce((SELECT jsonb_agg(a) FROM (SELECT * FROM alerts ORDER BY available,id LIMIT 5)a),'[]')) FROM alerts);

END $$;

CREATE FUNCTION public.report_stock_detail(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_product uuid,p_page int DEFAULT 1)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR (public.has_store_permission(p_tenant,'view_reports')) IS NOT TRUE THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;

 IF p_product IS NULL OR p_page IS NULL OR p_page<1 THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 RETURN (WITH book AS (
 SELECT m.id,m.created_at,m.type,private.e28_group(m.type) AS "group",m.quantity,m.previous_stock,m.new_stock,
 m.created_by_name,left(m.reason,120) reason,l.name AS location,b.lot_code,o.order_number,m.unit
 FROM public.inventory_movements m
 LEFT JOIN public.stock_locations l ON l.tenant_id=m.tenant_id AND l.id=m.location_id
 LEFT JOIN public.stock_lots b ON b.tenant_id=m.tenant_id AND b.product_id=m.product_id AND b.id=m.lot_id
 LEFT JOIN public.orders o ON o.tenant_id=m.tenant_id AND o.id=m.order_id
 WHERE m.tenant_id=p_tenant AND m.product_id=p_product AND m.created_at>=p_from AND m.created_at<p_to
 AND EXISTS(SELECT FROM private.e28_balances(p_tenant) WHERE id=p_product AND active)
 ), totals AS (
 SELECT "group",sum(CASE WHEN type='OPENING_BALANCE' THEN 0 ELSE quantity END) qty FROM book GROUP BY 1
 ), page AS (
 SELECT *,CASE "group"
 WHEN 'ENTRY' THEN 'Entrada'
 WHEN 'SALE' THEN 'Venda/saída'
 WHEN 'LOSS' THEN 'Perda'
 WHEN 'RETURN' THEN 'Devolução/estorno'
 WHEN 'ADJUSTMENT' THEN 'Ajuste'
 WHEN 'TRANSFER' THEN 'Transferência'
 WHEN 'RESERVATION' THEN 'Reserva'
 END label FROM book ORDER BY created_at DESC,id LIMIT 50 OFFSET (p_page-1)::bigint*50
 )
 SELECT jsonb_build_object('count',count(*),'rows',coalesce((SELECT jsonb_agg(page) FROM page),'[]'),
 'totals',coalesce((SELECT jsonb_object_agg("group",qty) FROM totals),'{}')) FROM book);

END $$;

CREATE FUNCTION public.report_stock(p_tenant uuid,p_from timestamptz,p_to timestamptz,p_filters jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR (public.has_store_permission(p_tenant,'view_reports')) IS NOT TRUE THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR NOT isfinite(p_from) OR NOT isfinite(p_to)
 OR p_to<=p_from OR p_to-p_from>interval '366 days' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;

 IF jsonb_typeof(p_filters) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 IF EXISTS(SELECT FROM jsonb_each(p_filters) WHERE NOT CASE
 WHEN key='page' THEN jsonb_typeof(value)='number' AND value::text ~ '^[1-9][0-9]{0,8}$'
 WHEN jsonb_typeof(value)<>'string' THEN false
 WHEN key IN ('category_id','product_id','location_id') THEN p_filters->>key ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
 WHEN key='status' THEN p_filters->>key IN ('OUT_OF_STOCK','BELOW_MINIMUM','OK')
 WHEN key='movement_group' THEN p_filters->>key IN ('ENTRY','SALE','LOSS','RETURN','ADJUSTMENT','TRANSFER')
 ELSE false END) THEN RAISE EXCEPTION 'INVALID_FILTER'; END IF;
 RETURN (WITH all_rows AS (SELECT * FROM private.e28_balances(p_tenant)),
 balances AS (
 SELECT * FROM all_rows WHERE (NOT p_filters?'product_id' OR id=(p_filters->>'product_id')::uuid)
 AND (NOT p_filters?'category_id' OR category_id=(p_filters->>'category_id')::uuid)
 AND (NOT p_filters?'location_id' OR location_id=(p_filters->>'location_id')::uuid)
 AND (NOT p_filters?'status' OR (active AND (status=p_filters->>'status' OR
 (p_filters->>'status'='BELOW_MINIMUM' AND available<=min_stock))))
 ), movements AS (
 SELECT m.product_id,m.location_id,m.created_at,m.created_at>=p_from AS current_period,
 private.e28_group(m.type) grp,CASE WHEN private.e28_group(m.type)='ADJUSTMENT' THEN m.quantity ELSE abs(m.quantity) END qty,
 coalesce(b.cost_price,0) cost
 FROM public.inventory_movements m JOIN balances b ON b.active AND b.id=m.product_id AND b.location_id=m.location_id
 WHERE m.tenant_id=p_tenant AND m.created_at>=p_from-(p_to-p_from) AND m.created_at<p_to
 AND m.type NOT IN ('OPENING_BALANCE','RESERVATION')
 AND (NOT p_filters?'movement_group' OR private.e28_group(m.type)=p_filters->>'movement_group')
 ), recent AS (SELECT * FROM movements WHERE current_period),
 sold AS (
 SELECT product_id,location_id,sum(qty) sold_qty FROM recent WHERE grp='SALE' GROUP BY product_id,location_id
 ), products AS (
 SELECT b.*,coalesce(s.sold_qty,0) sold_qty,greatest(b.available,0)*extract(epoch FROM p_to-p_from)/86400/nullif(s.sold_qty,0) coverage_days,
 (SELECT max(created_at) FROM public.inventory_movements m WHERE m.tenant_id=p_tenant AND m.product_id=b.id AND m.location_id=b.location_id) last_movement_at
 FROM balances b LEFT JOIN sold s ON s.product_id=b.id AND s.location_id=b.location_id WHERE active
 ), totals AS (
 SELECT period,
 coalesce(sum(qty) FILTER(WHERE grp='ENTRY'),0) entries_qty,
 coalesce(sum(qty) FILTER(WHERE grp='SALE'),0) sales_qty,
 coalesce(sum(qty) FILTER(WHERE grp='LOSS'),0) losses_qty,
 coalesce(sum(qty) FILTER(WHERE grp='RETURN'),0) returns_qty,
 coalesce(sum(qty) FILTER(WHERE grp='ADJUSTMENT'),0) adjustments_qty,
 coalesce(sum(qty*cost) FILTER(WHERE grp='LOSS'),0) losses_value
 FROM (VALUES(true),(false)) v(period) LEFT JOIN movements ON current_period=period GROUP BY period
 ), config AS (SELECT CASE WHEN p_to-p_from<=interval '48 hours' THEN 'hour' ELSE 'day' END grain),
 buckets AS (
 SELECT date_trunc(grain,created_at AT TIME ZONE 'America/Sao_Paulo') stamp,
 coalesce(sum(qty) FILTER(WHERE grp='ENTRY'),0) entries,
 coalesce(sum(qty) FILTER(WHERE grp='SALE'),0) sales,
 coalesce(sum(qty) FILTER(WHERE grp='LOSS'),0) losses FROM recent,config GROUP BY 1
 ), series AS (
 SELECT slot AS stamp,coalesce(entries,0) entries,coalesce(sales,0) sales,coalesce(losses,0) losses
 FROM config CROSS JOIN LATERAL generate_series(
 date_trunc(grain,p_from AT TIME ZONE 'America/Sao_Paulo'),
 date_trunc(grain,(p_to-interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo'),
 CASE WHEN grain='hour' THEN interval '1 hour' ELSE interval '1 day' END) slot
 LEFT JOIN buckets ON stamp=slot WHERE EXISTS(SELECT FROM buckets)
 ), groups AS (SELECT grp,sum(abs(qty)) qty FROM recent GROUP BY grp HAVING sum(abs(qty))>0),
 critical AS (SELECT * FROM products WHERE available<=min_stock ORDER BY available/nullif(min_stock,0) NULLS FIRST,id,location_id LIMIT 10),
 page AS (SELECT * FROM products ORDER BY name,id,location_id LIMIT 50 OFFSET (coalesce((p_filters->>'page')::bigint,1)-1)*50)
 SELECT jsonb_build_object('kpis',(to_jsonb(a)-'period')||jsonb_build_object(
 -- O dashboard inclui inativos somente no valor patrimonial.
 'inventory_value',(SELECT coalesce(sum(value),0) FROM balances),
 'active_skus',count(DISTINCT id),'below_minimum',count(*) FILTER(WHERE available<=min_stock),
 'out_of_stock',count(*) FILTER(WHERE available<=0),'coverage_days',avg(coverage_days)),
 'count',count(id),'delta',jsonb_build_object(
 'entries_qty',100*(a.entries_qty-z.entries_qty)/nullif(abs(z.entries_qty),0),
 'sales_qty',100*(a.sales_qty-z.sales_qty)/nullif(abs(z.sales_qty),0),
 'losses_qty',100*(a.losses_qty-z.losses_qty)/nullif(abs(z.losses_qty),0),
 'returns_qty',100*(a.returns_qty-z.returns_qty)/nullif(abs(z.returns_qty),0),
 'adjustments_qty',100*(a.adjustments_qty-z.adjustments_qty)/nullif(abs(z.adjustments_qty),0)),
 'grain',(SELECT grain FROM config),'series',coalesce((SELECT jsonb_agg(series ORDER BY stamp) FROM series),'[]'),
 'by_group',coalesce((SELECT jsonb_object_agg(grp,qty) FROM groups),'{}'),
 'critical',coalesce((SELECT jsonb_agg(critical) FROM critical),'[]'),
 'products',coalesce((SELECT jsonb_agg(page) FROM page),'[]'),
 'options',(SELECT jsonb_build_object('category_id',jsonb_object_agg(category_id,category) FILTER(WHERE category IS NOT NULL),
 'product_id',jsonb_object_agg(id,name),'location_id',jsonb_object_agg(location_id,location)) FROM all_rows WHERE active))
 FROM totals a CROSS JOIN totals z LEFT JOIN products ON true WHERE a.period AND NOT z.period GROUP BY a,z,a.entries_qty,a.sales_qty,a.losses_qty,a.returns_qty,a.adjustments_qty,z.entries_qty,z.sales_qty,z.losses_qty,z.returns_qty,z.adjustments_qty);

END $$;
REVOKE ALL ON FUNCTION private.e28_group(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.e28_balances(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.report_stock(uuid,timestamptz,timestamptz,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.report_stock(uuid,timestamptz,timestamptz,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.report_stock_detail(uuid,timestamptz,timestamptz,uuid,int) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.report_stock_detail(uuid,timestamptz,timestamptz,uuid,int) TO authenticated;
REVOKE ALL ON FUNCTION public.stock_low_summary(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.stock_low_summary(uuid) TO authenticated;
INSERT INTO private.pdv_e28_restore
SELECT signature,md5(pg_get_functiondef(oid)||proacl::text)
FROM unnest(ARRAY['private.e28_group(text)',
'private.e28_balances(uuid)',
'public.report_stock(uuid,timestamptz,timestamptz,jsonb)',
'public.report_stock_detail(uuid,timestamptz,timestamptz,uuid,int)',
'public.stock_low_summary(uuid)']) signature JOIN pg_proc ON oid=signature::regprocedure;
NOTIFY pgrst,'reload schema';
COMMIT;
