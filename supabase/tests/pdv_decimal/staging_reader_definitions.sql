-- Staging pg_get_functiondef exports supplied for the E2 reader guards.

CREATE OR REPLACE FUNCTION public.get_my_tab(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_s public.tab_sessions; v_tab uuid; v_tenant uuid; v_resp boolean;
BEGIN
  SELECT ts.* INTO v_s FROM public.tab_sessions ts
  WHERE ts.id = p_session_id AND ts.auth_user_id = auth.uid()
    AND (ts.expires_at > now() OR (ts.ended_at IS NOT NULL AND ts.ended_at > now() - interval '2 hours'));
  IF NOT FOUND THEN RAISE EXCEPTION 'TAB_NOT_FOUND: comanda nÃ£o encontrada.' USING ERRCODE = '42501'; END IF;
  v_tab := v_s.tab_id; v_tenant := v_s.tenant_id;
  IF public._dine_in_config(v_tenant) IS NULL THEN
    RAISE EXCEPTION 'MODULE_DISABLED: salÃ£o indisponÃ­vel.';
  END IF;
  IF v_s.ended_at IS NOT NULL AND v_s.ended_reason IS DISTINCT FROM 'TAB_CLOSED' THEN
    RETURN jsonb_build_object('ended', true, 'endedReason', v_s.ended_reason,
      'me', jsonb_build_object('sessionId', v_s.id, 'ended', true, 'endedReason', v_s.ended_reason));
  END IF;
  IF v_s.ended_at IS NULL AND v_s.expires_at < now() + interval '6 hours' THEN
    UPDATE public.tab_sessions SET expires_at = now() + interval '12 hours' WHERE id = v_s.id;
  END IF;
  SELECT tb.responsible_user_id = v_s.auth_user_id INTO v_resp FROM public.dining_tabs tb WHERE tb.id = v_tab AND tb.tenant_id = v_tenant;
  RETURN (
    SELECT jsonb_build_object(
      'tabId', tb.id, 'status', tb.status, 'mode', tb.mode, 'tableId', tb.table_id, 'tableLabel', dt.label,
      'joinedTables', COALESCE((SELECT jsonb_agg(jsonb_build_object('id',jt.id,'label',jt.label) ORDER BY jt.label)
        FROM public.dining_tab_tables j JOIN public.dining_tables jt ON jt.id=j.table_id AND jt.tenant_id=j.tenant_id
        WHERE j.tenant_id=tb.tenant_id AND j.tab_id=tb.id),'[]'::jsonb),
      'tableMoves', COALESCE((SELECT jsonb_agg(jsonb_build_object('id',m.id,'action',m.action,'fromLabel',m.from_label,'toLabel',m.to_label,'actorKind',m.actor_kind,'actorName',m.actor_name,'createdAt',m.created_at) ORDER BY m.created_at DESC,m.id)
        FROM public.tab_table_moves m WHERE m.tenant_id=tb.tenant_id AND m.tab_id=tb.id),'[]'::jsonb),
      'serviceFeePercent', tb.service_fee_percent, 'serviceFeeRemoved', tb.service_fee_removed,
      'waiterAuthorized', tb.status = 'WAITER_AUTHORIZED',
      'pixStatus', (SELECT c.status FROM public.tab_pix_charges c
        WHERE c.tab_id=tb.id AND c.tenant_id=tb.tenant_id
        ORDER BY (c.status IN ('creating','pending','paid')) DESC,c.created_at DESC,c.id DESC LIMIT 1),
      'me', jsonb_build_object('sessionId', v_s.id, 'role', CASE WHEN COALESCE(v_resp, false) THEN 'RESPONSIBLE' ELSE 'GUEST' END,
        'approved', v_s.approved_at IS NOT NULL, 'displayName', v_s.display_name,
        'ended', v_s.ended_at IS NOT NULL, 'endedReason', v_s.ended_reason),
      'responsibleName', (SELECT x.display_name FROM public.tab_sessions x
                          WHERE x.tab_id = tb.id AND x.tenant_id = tb.tenant_id AND x.auth_user_id = tb.responsible_user_id
                          ORDER BY x.expires_at DESC LIMIT 1),
      'members', CASE WHEN COALESCE(v_resp, false) AND v_s.ended_at IS NULL THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('sessionId', x.id, 'displayName', x.display_name,
          'role', CASE WHEN x.auth_user_id = tb.responsible_user_id THEN 'RESPONSIBLE' ELSE 'GUEST' END,
          'approved', x.approved_at IS NOT NULL, 'joinedVia', x.joined_via, 'since', x.created_at) ORDER BY x.created_at, x.id)
        FROM public.tab_sessions x
        WHERE x.tab_id = tb.id AND x.tenant_id = tb.tenant_id AND x.ended_at IS NULL AND x.expires_at > now()), '[]'::jsonb)
        ELSE '[]'::jsonb END,
      'rounds', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'orderId', o.id, 'orderNumber', o.order_number, 'roundNo', o.round_no, 'status', o.status,
          'customerName', o.customer_name, 'subtotal', o.subtotal, 'createdAt', o.created_at,
          'mine', o.ordered_by_session_id = v_s.id,
          'confirmedAt', (SELECT min(h.created_at) FROM public.order_status_history h WHERE h.order_id = o.id AND h.status = 'CONFIRMED'),
          'preparingAt', (SELECT min(h.created_at) FROM public.order_status_history h WHERE h.order_id = o.id AND h.status = 'PREPARING'),
          'readyAt', (SELECT min(h.created_at) FROM public.order_status_history h WHERE h.order_id = o.id AND h.status = 'READY'),
          'servedAt', (SELECT min(h.created_at) FROM public.order_status_history h WHERE h.order_id = o.id AND h.status = 'OUT_FOR_DELIVERY'),
          'deliveredAt', CASE WHEN o.status='DELIVERED' THEN o.delivered_at ELSE NULL END,
          'deliveryDispute', (SELECT jsonb_build_object('id',d.id,'status',d.status,'createdAt',d.created_at,'resolvedAt',d.resolved_at)
            FROM public.order_delivery_disputes d WHERE d.order_id=o.id AND d.tenant_id=o.tenant_id),
          'deliveryCode', CASE WHEN v_s.approved_at IS NOT NULL THEN (SELECT c.customer_code FROM public.salon_order_delivery_codes c WHERE c.order_id=o.id AND c.tenant_id=o.tenant_id AND c.confirmed_at IS NULL AND o.status NOT IN ('DELIVERED','CANCELLED')) ELSE NULL END,
          'deliveryConfirmedWithCode', EXISTS(SELECT 1 FROM public.salon_order_delivery_codes c WHERE c.order_id=o.id AND c.tenant_id=o.tenant_id AND c.confirmed_at IS NOT NULL),
          'canDisputeDelivery', o.status='DELIVERED' AND o.delivered_at>=now()-interval '5 minutes' AND o.delivered_at<=now()
            AND NOT EXISTS(SELECT 1 FROM public.order_delivery_disputes d WHERE d.order_id=o.id AND d.tenant_id=o.tenant_id)
            AND NOT EXISTS(SELECT 1 FROM public.salon_order_delivery_codes c WHERE c.order_id=o.id AND c.tenant_id=o.tenant_id AND c.confirmed_at IS NOT NULL),
          'queuePosition', CASE WHEN o.status IN ('PENDING', 'CONFIRMED', 'PREPARING') THEN (
            SELECT count(*) + 1 FROM public.orders act
            WHERE act.tenant_id = tb.tenant_id
              AND act.status IN ('PENDING', 'CONFIRMED', 'PREPARING')
              AND (act.created_at, act.id) < (o.created_at, o.id)
          ) ELSE NULL END,
          'items', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'name', oi.product_name, 'quantity', oi.quantity, 'unitPrice', oi.unit_price,
            'totalPrice', oi.total_price, 'station', oi.station,
            'deliveredAt', CASE WHEN o.status='DELIVERED' THEN o.delivered_at ELSE NULL END
          ) ORDER BY oi.id) FROM public.order_items oi WHERE oi.order_id = o.id), '[]'::jsonb)
        ) ORDER BY o.round_no) FROM public.orders o
        WHERE o.tab_id = tb.id AND o.tenant_id = tb.tenant_id AND o.fulfillment_type = 'DINE_IN'
      ), '[]'::jsonb),
      'subtotal', COALESCE((SELECT sum(o.subtotal) FROM public.orders o
        WHERE o.tab_id = tb.id AND o.tenant_id = tb.tenant_id AND o.fulfillment_type = 'DINE_IN'
          AND o.status <> 'CANCELLED'), 0)
    ) FROM public.dining_tabs tb JOIN public.dining_tables dt ON dt.id = tb.table_id AND dt.tenant_id=tb.tenant_id
    WHERE tb.id = v_tab AND tb.tenant_id = v_tenant
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_promo_offer_performance(p_tenant_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_rows JSONB;
BEGIN
    IF auth.uid() IS NULL OR p_tenant_id IS NULL OR NOT public.is_tenant_owner_or_manager(p_tenant_id) THEN
        RAISE EXCEPTION 'FORBIDDEN: sem permissÃ£o para o desempenho desta loja.' USING ERRCODE = '42501';
    END IF;
    IF p_from IS NULL OR p_to IS NULL OR p_to <= p_from OR p_to - p_from > interval '400 days' THEN
        RAISE EXCEPTION 'INVALID_PERIOD: perÃ­odo invÃ¡lido (mÃ¡ximo 400 dias).';
    END IF;

    WITH o AS (
        SELECT od.id, od.offer_id, od.created_at,
               (od.status <> 'CANCELLED' AND od.payment_status <> 'REFUNDED') AS valid,
               GREATEST(od.total_amount - od.delivery_fee, 0) AS revenue
        FROM public.orders od
        JOIN public.offers f ON f.id = od.offer_id AND f.tenant_id = od.tenant_id
        WHERE od.tenant_id = p_tenant_id AND od.offer_id IS NOT NULL
          AND od.created_at >= p_from AND od.created_at < p_to
    ), it AS (
        SELECT o.id AS order_id,
               COALESCE(sum(oi.quantity) FILTER (WHERE oi.item_kind = 'OFFER'), 0) AS units,
               COALESCE(sum(GREATEST(COALESCE(oi.original_unit_price, oi.unit_price) - oi.unit_price, 0) * oi.quantity
                            + oi.discount_amount), 0) AS discount
        FROM o JOIN public.order_items oi ON oi.order_id = o.id AND oi.offer_id = o.offer_id
        WHERE o.valid
        GROUP BY o.id
    ), agg AS (
        SELECT o.offer_id,
               count(*) FILTER (WHERE o.valid) AS valid_orders,
               count(*) FILTER (WHERE NOT o.valid) AS invalidated_orders,
               COALESCE(sum(o.revenue) FILTER (WHERE o.valid), 0) AS revenue,
               COALESCE(sum(it.units), 0) AS redeemed_units,
               COALESCE(sum(it.discount), 0) AS discount
        FROM o LEFT JOIN it ON it.order_id = o.id
        GROUP BY o.offer_id
    ), last_sale AS (
        SELECT od.offer_id, max(od.created_at) AS last_valid_order_at
        FROM public.orders od
        WHERE od.tenant_id = p_tenant_id AND od.offer_id IS NOT NULL
          AND od.status <> 'CANCELLED' AND od.payment_status <> 'REFUNDED'
        GROUP BY od.offer_id
    ), event_counts AS (
        SELECT e.offer_id,
               count(*) FILTER (WHERE e.event_type = 'CARD_VIEW') AS card_views,
               count(*) FILTER (WHERE e.event_type = 'CARD_CLICK') AS card_clicks
        FROM public.campaign_analytics_events e
        WHERE e.tenant_id = p_tenant_id AND e.source = 'CLIENT'
          AND e.offer_id IS NOT NULL
          AND e.event_type IN ('CARD_VIEW', 'CARD_CLICK')
          AND e.occurred_at >= p_from AND e.occurred_at < p_to
        GROUP BY e.offer_id
    )
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'offer_id', f.id,
               'card_views', COALESCE(ev.card_views, 0),
               'card_clicks', COALESCE(ev.card_clicks, 0),
               'valid_orders', COALESCE(a.valid_orders, 0),
               'invalidated_orders', COALESCE(a.invalidated_orders, 0),
               'revenue', round(COALESCE(a.revenue, 0), 2),
               'redeemed_units', COALESCE(a.redeemed_units, 0),
               'discount', round(COALESCE(a.discount, 0), 2),
               'last_valid_order_at', l.last_valid_order_at) ORDER BY f.id), '[]'::jsonb)
    INTO v_rows
    FROM public.offers f
    LEFT JOIN agg a ON a.offer_id = f.id
    LEFT JOIN last_sale l ON l.offer_id = f.id
    LEFT JOIN event_counts ev ON ev.offer_id = f.id
    WHERE f.tenant_id = p_tenant_id;

    RETURN jsonb_build_object('tenant_id', p_tenant_id, 'from', p_from, 'to', p_to,
                              'attribution', 'orders.offer_id (servidor)', 'revenue_rule', 'total_amount - delivery_fee',
                              'rows', v_rows);
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_tenant_reports_summary(p_tenant_id uuid, p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_result JSONB;
    v_total_orders INT := 0;
    v_total_revenue NUMERIC(10,2) := 0.00;
    v_average_ticket NUMERIC(10,2) := 0.00;
    v_active_customers INT := 0;
    v_daily_sales JSONB;
    v_top_products JSONB;
    v_sales_by_category JSONB;
BEGIN IF NOT public.has_store_permission(p_tenant_id,'view_reports') THEN RAISE EXCEPTION 'FORBIDDEN: sem permissÃ£o para esta operaÃ§Ã£o.' USING ERRCODE='42501'; END IF;
    -- 1. ValidaÃ§Ã£o de autenticaÃ§Ã£o
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Acesso negado: usuÃ¡rio nÃ£o autenticado.';
    END IF;

    -- 2. ValidaÃ§Ã£o estrita de Tenant Isolation e PermissÃµes (OWNER, MANAGER, ou CEO/SUPER_ADMIN)
    IF NOT public.has_tenant_role(v_user_id, p_tenant_id, ARRAY['OWNER', 'MANAGER']) THEN
        RAISE EXCEPTION 'PermissÃ£o negada: vocÃª nÃ£o possui acesso aos relatÃ³rios deste estabelecimento.';
    END IF;

    -- 3. AgregaÃ§Ã£o de Pedidos VÃ¡lidos (status != 'CANCELLED')
    SELECT
        COUNT(id),
        COALESCE(SUM(total_amount), 0.00),
        COUNT(DISTINCT customer_id)
    INTO
        v_total_orders,
        v_total_revenue,
        v_active_customers
    FROM (SELECT * FROM public.orders WHERE NOT awaiting_online_payment)
    WHERE tenant_id = p_tenant_id
      AND status != 'CANCELLED'
      AND created_at >= p_start_date
      AND created_at < p_end_date;

    -- CÃ¡lculo seguro de Ticket MÃ©dio (evita divisÃ£o por zero)
    IF v_total_orders > 0 THEN
        v_average_ticket := ROUND(v_total_revenue / v_total_orders, 2);
    ELSE
        v_average_ticket := 0.00;
    END IF;

    -- 4. EvoluÃ§Ã£o DiÃ¡ria das Vendas (somente pedidos vÃ¡lidos)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'date', order_day::TEXT,
                'orderCount', order_cnt,
                'revenue', total_sum
            )
            ORDER BY order_day ASC
        ),
        '[]'::jsonb
    )
    INTO v_daily_sales
    FROM (
        SELECT
            DATE(created_at) as order_day,
            COUNT(id) as order_cnt,
            COALESCE(SUM(total_amount), 0.00) as total_sum
        FROM (SELECT * FROM public.orders WHERE NOT awaiting_online_payment)
        WHERE tenant_id = p_tenant_id
          AND status != 'CANCELLED'
          AND created_at >= p_start_date
          AND created_at < p_end_date
        GROUP BY DATE(created_at)
    ) day_sub;

    -- 5. Top 5 Produtos Mais Vendidos (agrupado por product_id e ordenado por faturamento DESC)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'productId', product_id,
                'productName', product_name,
                'quantitySold', qty_sum,
                'revenue', revenue_sum
            )
            ORDER BY revenue_sum DESC
        ),
        '[]'::jsonb
    )
    INTO v_top_products
    FROM (
        SELECT
            oi.product_id,
            MAX(oi.product_name) as product_name,
            COALESCE(SUM(oi.quantity), 0) as qty_sum,
            COALESCE(SUM(oi.total_price), 0.00) as revenue_sum
        FROM public.order_items oi
        JOIN (SELECT * FROM public.orders WHERE NOT awaiting_online_payment) o ON o.id = oi.order_id
        WHERE o.tenant_id = p_tenant_id
          AND o.status != 'CANCELLED'
          AND o.created_at >= p_start_date
          AND o.created_at < p_end_date
        GROUP BY oi.product_id
        ORDER BY revenue_sum DESC
        LIMIT 5
    ) tp_sub;

    -- 6. Vendas por Categoria (relacionamento order_items -> products -> categories)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'categoryId', cat_id,
                'categoryName', cat_name,
                'quantitySold', qty_sum,
                'revenue', revenue_sum,
                'percentage', CASE
                    WHEN v_total_revenue > 0 THEN ROUND((revenue_sum / v_total_revenue) * 100, 1)
                    ELSE 0.0
                END
            )
            ORDER BY revenue_sum DESC
        ),
        '[]'::jsonb
    )
    INTO v_sales_by_category
    FROM (
        SELECT
            COALESCE(c.id::TEXT, 'uncategorized') as cat_id,
            COALESCE(c.name, 'Geral / Sem Categoria') as cat_name,
            COALESCE(SUM(oi.quantity), 0) as qty_sum,
            COALESCE(SUM(oi.total_price), 0.00) as revenue_sum
        FROM public.order_items oi
        JOIN (SELECT * FROM public.orders WHERE NOT awaiting_online_payment) o ON o.id = oi.order_id
        LEFT JOIN public.products p ON p.id = oi.product_id
        LEFT JOIN public.categories c ON c.id = p.category_id
        WHERE o.tenant_id = p_tenant_id
          AND o.status != 'CANCELLED'
          AND o.created_at >= p_start_date
          AND o.created_at < p_end_date
        GROUP BY c.id, c.name
        ORDER BY revenue_sum DESC
        LIMIT 6
    ) cat_sub;

    -- 7. Montagem do Objeto Final
    v_result := jsonb_build_object(
        'totalOrders', v_total_orders,
        'totalRevenue', v_total_revenue,
        'averageTicket', v_average_ticket,
        'activeCustomers', v_active_customers,
        'dailySales', v_daily_sales,
        'topProducts', v_top_products,
        'salesByCategory', v_sales_by_category,
        'startDate', p_start_date,
        'endDate', p_end_date
    );

    RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_upsell_stats(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE result jsonb;
BEGIN
 IF NOT public._upsell_staff(p_tenant) THEN RAISE EXCEPTION 'FORBIDDEN: estatÃ­sticas indisponÃ­veis.' USING ERRCODE='42501'; END IF;
 WITH metrics AS (SELECT source_product_id,product_id,sum(impressions) impressions,sum(accepts) accepts
  FROM public.upsell_metrics_daily WHERE tenant_id=p_tenant AND day>=(now() AT TIME ZONE 'America/Sao_Paulo')::date-90 GROUP BY 1,2),
 sales AS (
  SELECT a.source_product_id,a.product_id,sum(i.quantity) quantity,sum(i.total_price) revenue
  FROM public.upsell_conversions a JOIN public.orders o ON o.id=a.order_id AND o.tenant_id=a.tenant_id
  JOIN public.order_items i ON i.order_id=o.id AND i.product_id=a.product_id
  WHERE a.tenant_id=p_tenant AND o.created_at>=now()-interval '90 days' AND public._upsell_completed(o.status,o.payment_status)
  GROUP BY 1,2
 ), pairs AS (SELECT coalesce(m.source_product_id,s.source_product_id) source_product_id,coalesce(m.product_id,s.product_id) product_id,
   coalesce(m.accepts,0) accepts,coalesce(s.quantity,0) quantity,coalesce(s.revenue,0) revenue FROM metrics m FULL JOIN sales s USING(source_product_id,product_id))
 SELECT jsonb_build_object('itemsSold',coalesce((SELECT sum(quantity) FROM sales),0),'revenue',coalesce((SELECT sum(revenue) FROM sales),0),
  'impressions',coalesce((SELECT sum(impressions) FROM metrics),0),'accepts',coalesce((SELECT sum(accepts) FROM metrics),0),
  'acceptanceRate',coalesce((SELECT sum(accepts)::numeric/nullif(sum(impressions),0) FROM metrics),0),
  'topPairs',coalesce((SELECT jsonb_agg(jsonb_build_object('sourceProductId',source_product_id,'productId',product_id,'itemsSold',quantity,'revenue',revenue,'accepts',accepts))
   FROM (SELECT * FROM pairs WHERE quantity>0 ORDER BY quantity DESC,revenue DESC,accepts DESC,source_product_id,product_id LIMIT 5) best),'[]')) INTO result;
 RETURN result;
END $function$;

CREATE OR REPLACE FUNCTION public.kitchen_list_orders(p_tenant_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_tenant uuid := public._kitchen_resolve_tenant(p_tenant_id);
BEGIN
  RETURN COALESCE((
    SELECT jsonb_agg(q.item ORDER BY q.item ->> 'created_at')
    FROM (
      SELECT jsonb_build_object(
        'order_id', o.id, 'order_number', o.order_number, 'status', o.status,
        'fulfillment_type', o.fulfillment_type, 'created_at', o.created_at, 'notes', o.notes,
        'round_no', o.round_no,
        'table_label', CASE WHEN o.fulfillment_type = 'DINE_IN' THEN (
          SELECT dt.label FROM public.dining_tabs tb
          JOIN public.dining_tables dt ON dt.id = COALESCE((SELECT z.table_id FROM public._salon_order_seats z WHERE z.order_id=o.id AND z.tenant_id=o.tenant_id),tb.table_id) AND dt.tenant_id = tb.tenant_id
          WHERE tb.id = o.tab_id AND tb.tenant_id = o.tenant_id
        ) END,
        'customer_first_name', CASE WHEN public._tenant_role_of_caller(v_tenant)<>'KITCHEN' AND o.fulfillment_type IN ('PICKUP', 'DINE_IN')
          THEN NULLIF(split_part(btrim(COALESCE(o.customer_name, '')), ' ', 1), '') END,
        'pickup_code', CASE WHEN public._tenant_role_of_caller(v_tenant)<>'KITCHEN' AND o.fulfillment_type = 'PICKUP' AND pg_catalog.to_regclass('public.pickup_arrivals') IS NOT NULL
          THEN (SELECT a.pickup_code FROM public.pickup_arrivals a WHERE a.order_id = o.id) END,
        'confirmed_at', (SELECT max(h.created_at) FROM public.order_status_history h
          WHERE h.order_id = o.id AND h.status = 'CONFIRMED'),
        'preparing_at', (SELECT max(h.created_at) FROM public.order_status_history h
          WHERE h.order_id = o.id AND h.status = 'PREPARING'),
        'items', COALESCE((
          SELECT jsonb_agg(jsonb_build_object(
            'order_item_id', i.id, 'product_name', i.product_name, 'quantity', i.quantity,
            'unit', i.unit, 'notes', i.notes, 'station', i.station,
            'options', COALESCE((
              SELECT jsonb_agg(jsonb_build_object(
                'group_name', x.group_name_snapshot, 'option_name', x.option_name_snapshot,
                'qty', x.qty, 'fraction', x.fraction
              ) ORDER BY x.id)
              FROM public.order_item_options x
              WHERE x.tenant_id = o.tenant_id AND x.order_item_id = i.id
            ), '[]'::jsonb)
          ) ORDER BY i.product_name)
          FROM public.order_items i WHERE i.order_id = o.id
        ), '[]'::jsonb)
      ) AS item
      FROM (SELECT * FROM public.orders WHERE NOT awaiting_online_payment) o
      WHERE o.tenant_id = v_tenant AND o.status IN ('CONFIRMED', 'PREPARING')
      ORDER BY o.created_at LIMIT 100
    ) q
  ), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.reserve_tab_receipt(p_tab uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT public.reserve_tab_receipt(p_tab,p_user,NULL);
$function$;

CREATE OR REPLACE FUNCTION public.reserve_tab_receipt(p_tab uuid, p_user uuid, p_override_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_tab public.dining_tabs;
 v_charge public.tab_pix_charges;
 v_total integer;
 v_paid_sum integer;
 v_payment_id uuid;
 v_method text;
 v_paid_at timestamptz;
 v_amount_cents integer;
 v_email text;
 v_attempt uuid;
 v_subtotal integer;
 v_payload jsonb;
BEGIN
 SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id=p_tab FOR UPDATE;
 IF NOT FOUND OR NOT public._receipt_staff_account_access(v_tab.id,p_user) THEN
  RAISE EXCEPTION 'FORBIDDEN: comprovante indisponÃ­vel.' USING ERRCODE='42501';
 END IF;
 v_total:=public._tab_total_cents(v_tab.tenant_id,v_tab.id);
 SELECT * INTO v_charge FROM public.tab_pix_charges c WHERE c.tab_id=v_tab.id AND c.tenant_id=v_tab.tenant_id
  AND c.status='paid' AND c.paid_at IS NOT NULL AND NOT c.needs_review
  AND c.amount_cents=v_total
 ORDER BY c.paid_at DESC,c.id DESC LIMIT 1;
 IF v_charge.id IS NOT NULL THEN
  v_amount_cents:=v_charge.amount_cents;
  v_method:='PIX';
  v_paid_at:=v_charge.paid_at;
  v_payment_id:=v_charge.id;
 ELSE
  SELECT COALESCE(sum(p.amount_cents),0)::integer,
   string_agg(DISTINCT p.method::text,' + ' ORDER BY p.method::text),
   max(p.created_at),
   (array_agg(p.id ORDER BY p.created_at DESC,p.id DESC))[1]
  INTO v_paid_sum,v_method,v_paid_at,v_payment_id
  FROM public.tab_payments p
  WHERE p.tab_id=v_tab.id AND p.tenant_id=v_tab.tenant_id AND p.method<>'PIX';
  v_amount_cents:=v_paid_sum;
 END IF;
 IF v_tab.status<>'CLOSED' OR v_payment_id IS NULL OR v_amount_cents IS DISTINCT FROM v_total OR v_total<=0 THEN
  RAISE EXCEPTION 'Comprovante indisponÃ­vel.';
 END IF;
 IF p_override_email IS NOT NULL THEN
  v_email:=lower(btrim(p_override_email));
  IF NOT public._receipt_is_valid_email(p_override_email) THEN
   RAISE EXCEPTION 'INVALID_EMAIL: informe um e-mail vÃ¡lido.' USING ERRCODE='22023';
  END IF;
 ELSE
  v_email:=public._tab_receipt_email(v_tab.id);
  IF v_email IS NULL OR NOT public._receipt_is_valid_email(v_email) THEN RAISE EXCEPTION 'Cliente sem e-mail para comprovante.'; END IF;
 END IF;
 IF (SELECT count(*) FROM public.tab_receipt_sends s WHERE s.tenant_id=v_tab.tenant_id AND s.tab_id=v_tab.id AND s.created_at>now()-interval '10 minutes')>=3 THEN
  RAISE EXCEPTION 'Muitos envios de comprovante. Aguarde.' USING ERRCODE='P0429';
 END IF;
 INSERT INTO public.tab_receipt_sends(tenant_id,tab_id,actor_id,charge_id)
 VALUES(v_tab.tenant_id,v_tab.id,p_user,v_charge.id) RETURNING id INTO v_attempt;
 SELECT round(COALESCE(sum(o.subtotal),0)*100)::integer INTO v_subtotal FROM public.orders o
 WHERE o.tab_id=v_tab.id AND o.tenant_id=v_tab.tenant_id AND o.fulfillment_type='DINE_IN' AND o.status<>'CANCELLED';
 SELECT jsonb_build_object('attempt_id',v_attempt,'recipient_email',v_email,'store_name',t.name,'table_label',dt.label,
  'items',COALESCE((SELECT jsonb_agg(jsonb_build_object('name',i.product_name,'quantity',i.quantity,'unit_price',i.unit_price,'total_price',i.total_price) ORDER BY o.round_no,i.id)
   FROM public.orders o JOIN public.order_items i ON i.order_id=o.id
   WHERE o.tab_id=v_tab.id AND o.tenant_id=v_tab.tenant_id AND o.fulfillment_type='DINE_IN' AND o.status<>'CANCELLED'),'[]'::jsonb),
  'service_fee_cents',v_amount_cents-v_subtotal,'total_cents',v_amount_cents,
  'method',v_method,'paid_at',COALESCE(v_paid_at,v_tab.closed_at,now()),'charge_id',v_payment_id)
 INTO v_payload FROM public.tenants t JOIN public.dining_tables dt ON dt.tenant_id=t.id AND dt.id=v_tab.table_id WHERE t.id=v_tab.tenant_id;
 RETURN v_payload;
END $function$;
