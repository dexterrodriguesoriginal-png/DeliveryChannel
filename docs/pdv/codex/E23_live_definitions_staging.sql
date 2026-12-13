-- E23: definições vivas lidas do STAGING (xpplivujnumamospioto) e PRODUÇÃO (qjmhlbipmwobnuctzpft) em 13/12/2026, após E6..E22 no staging.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r.
-- ATENÇÃO CRLF: public.has_tenant_role(uuid,uuid,text[]) tem CRLF em PRODUÇÃO (staging não). A E23 NÃO deve alterar nenhuma função existente;
-- se por algum motivo precisar, guarda por md5 normalizado + texto original exato (com \r) em private.pdv_e23_restore + rollback byte-idêntico + PGlite LF e CRLF.
-- NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen'). Permissão dos relatórios: public.has_store_permission(tenant,'view_reports').
-- PRODUÇÃO ainda não tem E6..E22 (pacote acumulado aguarda o PC do David; ordem E6 -> E9 -> E10 -> E16 -> E17 -> E15 -> E18 -> E21 -> E22 -> E23).
--
-- === FUNÇÕES (só leitura/reuso; NÃO alterar) ===
-- public._pdv_v2_enabled(uuid)  md5=5eb4689ab87f088a58683aa9203a5e68  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres}
-- public._store_role_defaults(text)  md5=e8da6bd6d2c4490aa578734313f2f8f4  crlf=false  prod=DIFERENTE md5=a86ebfbcb10dad04fa2f8994fe8c058d crlf_prod=false  acl={postgres=X/postgres}
-- public._store_user_permission(uuid,uuid,text)  md5=0d7ca007867afe09eed48ac2fcff3429  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres,service_role=X/postgres}
-- public.get_tenant_financial_summary(uuid,timestamp with time zone,timestamp with time zone)  md5=d3803663c1267ccbfdd8f702bd4f3e72  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.get_tenant_reports_summary(uuid,timestamp with time zone,timestamp with time zone)  md5=cbd792c0319be7b26d5e717d751bc752  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_tenant_permission(uuid,uuid,text)  md5=7e80c0c74988818be6aff27de520de28  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- public.waiter_performance_report(uuid,timestamp with time zone,timestamp with time zone,uuid)  md5=b2f77259cd2f00b33e739ac1edd3fc90  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_store_permission(uuid,text)  md5=03a05644eb43ea278e2d8e56b43894d9  crlf=false  prod=MESMO crlf_prod=false  acl={postgres=X/postgres,authenticated=X/postgres}
-- public.has_tenant_role(uuid,uuid,text[])  md5=eb884c4ab258e26fdce260d31d676aed  crlf=false  prod=MESMO crlf_prod=true  acl={postgres=X/postgres,authenticated=X/postgres}
--
-- === TABELAS public relevantes ===
-- staging: categories, dining_tabs, order_payments, pdv_approvals, pdv_cash_movements, pdv_cash_sessions, pdv_devices, pdv_display_state, pdv_pairing_codes, pdv_product_barcode_keys, pdv_registers, pdv_return_items, pdv_returns, pdv_sale_payments, pdv_scale_settings, pdv_screensaver_media, products, totem_devices
-- produção hoje: categories, dining_tabs, order_payments, pdv_cash_movements, pdv_cash_sessions, pdv_devices, pdv_pairing_codes, pdv_product_barcode_keys, pdv_registers, products, totem_devices
--   (pdv_sale_payments, pdv_returns, pdv_return_items chegam em produção com o pacote E6/E21; report_sales deve exigir que existam via precondição da migração.)
--
-- === COLUNAS (staging) ===
-- order_items: id uuid, order_id uuid, product_id uuid, product_name character varying, quantity numeric, unit_price numeric, total_price numeric, notes text, unit character varying, original_unit_price numeric, discount_amount numeric, item_kind character varying, offer_id uuid, card_id uuid, station text, fired_at timestamp with time zone, unit_cost numeric
-- order_payments: id uuid, order_id uuid, tenant_id uuid, provider text, provider_payment_id text, method text, amount numeric, status text, raw_status text, paid_at timestamp with time zone, application_fee numeric, brcode text, checkout_url text, expires_at timestamp with time zone, lease_until timestamp with time zone, created_at timestamp with time zone, retain_until timestamp with time zone, anonymized_at timestamp with time zone
-- orders: id uuid, tenant_id uuid, customer_id uuid, driver_id uuid, order_number integer, customer_name character varying, customer_phone character varying, customer_email character varying, delivery_address text, address_details jsonb, subtotal numeric, delivery_fee numeric, discount numeric, total_amount numeric, payment_method character varying, payment_status character varying, fulfillment_type character varying, status character varying, notes text, origin character varying, created_at timestamp with time zone, updated_at timestamp with time zone, prep_time_minutes integer, idempotency_key uuid, coupon_id uuid, coupon_code character varying, campaign_id uuid, card_id uuid, offer_id uuid, attribution_source character varying, store_delivery_share numeric, driver_payout numeric, driver_accepted_at timestamp with time zone, picked_up_at timestamp with time zone, delivered_at timestamp with time zone, tab_id uuid, round_no integer, ordered_by_session_id uuid, archived_at timestamp with time zone, archived_by uuid, awaiting_online_payment boolean, waiter_id uuid, delivered_by uuid, totem_device_id uuid, operator_id uuid, register_id uuid, cash_session_id uuid, pdv_device_id uuid
-- pdv_return_items: return_id uuid, order_item_id uuid, product_id uuid, quantity numeric, amount numeric, restocked boolean, damaged_reason text
-- pdv_returns: id uuid, tenant_id uuid, order_id uuid, session_id uuid, operator_id uuid, self_authorized boolean, kind text, reason text, total_amount numeric, refunds jsonb, approval_id uuid, approved_by uuid, client_key uuid, request jsonb, created_at timestamp with time zone
-- pdv_sale_payments: id uuid, tenant_id uuid, order_id uuid, cash_session_id uuid, method text, amount numeric, received_amount numeric, change_amount numeric, reference text, created_by uuid, created_at timestamp with time zone
--
-- === DIFERENÇAS DE COLUNAS EM PRODUÇÃO HOJE ===
-- order_items: falta em produção -> unit_cost numeric
-- order_payments: igual
-- orders: igual
-- pdv_return_items: AUSENTE em produção
-- pdv_returns: AUSENTE em produção
-- pdv_sale_payments: AUSENTE em produção
--
-- === ÍNDICES EXISTENTES (staging) ===
-- CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id)
-- CREATE INDEX menu_best_sellers_items_idx ON public.order_items USING btree (order_id, product_id) INCLUDE (quantity)
-- CREATE UNIQUE INDEX order_items_pkey ON public.order_items USING btree (id)
-- CREATE INDEX idx_orders_campaign ON public.orders USING btree (campaign_id) WHERE (campaign_id IS NOT NULL)
-- CREATE INDEX idx_orders_card ON public.orders USING btree (card_id) WHERE (card_id IS NOT NULL)
-- CREATE INDEX idx_orders_coupon ON public.orders USING btree (coupon_id) WHERE (coupon_id IS NOT NULL)
-- CREATE INDEX idx_orders_created ON public.orders USING btree (created_at DESC)
-- CREATE INDEX idx_orders_driver ON public.orders USING btree (driver_id, status, created_at DESC)
-- CREATE INDEX idx_orders_offer ON public.orders USING btree (offer_id) WHERE (offer_id IS NOT NULL)
-- CREATE INDEX idx_orders_tenant_offer_created ON public.orders USING btree (tenant_id, created_at) WHERE (offer_id IS NOT NULL)
-- CREATE INDEX idx_orders_tenant_status ON public.orders USING btree (tenant_id, status)
-- CREATE INDEX menu_best_sellers_orders_idx ON public.orders USING btree (tenant_id, created_at, id) WHERE (((status)::text <> ALL ((ARRAY['CANCELLED'::character varying, 'CANCELLED_BY_CUSTOMER'::character varying, 'REFUNDED'::character varying])::text[])) AND ((payment_status)::text <> 'REFUNDED'::text) AND (((payment_status)::text = 'PAID'::text) OR ((status)::text = 'DELIVERED'::text)))
-- CREATE INDEX menu_session_reorder_idx ON public.orders USING btree (tenant_id, ordered_by_session_id, tab_id, created_at)
-- CREATE INDEX orders_active_queue_v3 ON public.orders USING btree (tenant_id, created_at, id) WHERE ((status)::text = ANY ((ARRAY['PENDING'::character varying, 'CONFIRMED'::character varying, 'PREPARING'::character varying])::text[]))
-- CREATE INDEX orders_awaiting_online_payment ON public.orders USING btree (tenant_id) WHERE awaiting_online_payment
-- CREATE UNIQUE INDEX orders_dine_in_idempotency_uidx ON public.orders USING btree (tenant_id, idempotency_key) WHERE (((fulfillment_type)::text = 'DINE_IN'::text) AND (idempotency_key IS NOT NULL))
-- CREATE INDEX orders_dine_in_tab_round_idx ON public.orders USING btree (tenant_id, tab_id, round_no) WHERE ((fulfillment_type)::text = 'DINE_IN'::text)
-- CREATE INDEX orders_pdv_cash_session_idx ON public.orders USING btree (cash_session_id) WHERE (cash_session_id IS NOT NULL)
-- CREATE UNIQUE INDEX orders_pkey ON public.orders USING btree (id)
-- CREATE INDEX orders_tenant_archived_at_idx ON public.orders USING btree (tenant_id, archived_at)
-- CREATE UNIQUE INDEX orders_tenant_id_id_key ON public.orders USING btree (tenant_id, id)
-- CREATE INDEX orders_totem_device ON public.orders USING btree (totem_device_id) WHERE (totem_device_id IS NOT NULL)
-- CREATE INDEX orders_waiter_idx ON public.orders USING btree (tenant_id, waiter_id, created_at) WHERE (waiter_id IS NOT NULL)
-- CREATE UNIQUE INDEX uq_orders_tenant_idempotency ON public.orders USING btree (tenant_id, idempotency_key) WHERE (idempotency_key IS NOT NULL)
-- CREATE UNIQUE INDEX pdv_returns_approval_id_key ON public.pdv_returns USING btree (approval_id)
-- CREATE INDEX pdv_returns_order_idx ON public.pdv_returns USING btree (order_id)
-- CREATE UNIQUE INDEX pdv_returns_pkey ON public.pdv_returns USING btree (id)
-- CREATE INDEX pdv_returns_session_idx ON public.pdv_returns USING btree (session_id, created_at)
-- CREATE UNIQUE INDEX pdv_returns_tenant_id_client_key_key ON public.pdv_returns USING btree (tenant_id, client_key)
-- CREATE INDEX pdv_sale_payments_order_idx ON public.pdv_sale_payments USING btree (tenant_id, order_id)
-- CREATE UNIQUE INDEX pdv_sale_payments_pkey ON public.pdv_sale_payments USING btree (id)
-- CREATE INDEX pdv_sale_payments_session_idx ON public.pdv_sale_payments USING btree (cash_session_id)
-- índices em produção hoje: 24 (staging: 32); faltam em produção: pdv_returns_approval_id_key, pdv_returns_order_idx, pdv_returns_pkey, pdv_returns_session_idx, pdv_returns_tenant_id_client_key_key, pdv_sale_payments_order_idx, pdv_sale_payments_pkey, pdv_sale_payments_session_idx
--
-- === VALORES REAIS DE orders.origin x fulfillment_type (staging) ===
-- [{"origin":"storefront","fulfillment_type":"DELIVERY","count":85},{"origin":"storefront","fulfillment_type":"PICKUP","count":17},{"origin":"storefront_promo","fulfillment_type":"DELIVERY","count":12},{"origin":"pos","fulfillment_type":"PICKUP","count":7},{"origin":"storefront_promo","fulfillment_type":"PICKUP","count":1}]
-- Canais conhecidos no código: origin storefront / storefront_promo / pos (PDV antigo e v2) / totem (totem_device_id) / garçom (waiter_id, fulfillment_type DINE_IN, tab_id).
--
-- === Papéis padrão (_store_role_defaults, staging) ===
-- OWNER e MANAGER têm view_reports; só OWNER tem view_finances; CASHIER não tem view_reports.
--
-- === DEFINIÇÕES (staging; produção tem o mesmo md5 salvo indicação acima) ===

-- public.get_tenant_reports_summary(uuid,timestamp with time zone,timestamp with time zone)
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
BEGIN IF NOT public.has_store_permission(p_tenant_id,'view_reports') THEN RAISE EXCEPTION 'FORBIDDEN: sem permissão para esta operação.' USING ERRCODE='42501'; END IF;
    -- 1. Validação de autenticação
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Acesso negado: usuário não autenticado.';
    END IF;

    -- 2. Validação estrita de Tenant Isolation e Permissões (OWNER, MANAGER, ou CEO/SUPER_ADMIN)
    IF NOT public.has_tenant_role(v_user_id, p_tenant_id, ARRAY['OWNER', 'MANAGER']) THEN
        RAISE EXCEPTION 'Permissão negada: você não possui acesso aos relatórios deste estabelecimento.';
    END IF;

    -- 3. Agregação de Pedidos Válidos (status != 'CANCELLED')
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

    -- Cálculo seguro de Ticket Médio (evita divisão por zero)
    IF v_total_orders > 0 THEN
        v_average_ticket := ROUND(v_total_revenue / v_total_orders, 2);
    ELSE
        v_average_ticket := 0.00;
    END IF;

    -- 4. Evolução Diária das Vendas (somente pedidos válidos)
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
                'quantitySold', trim_scale(qty_sum),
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
                'quantitySold', trim_scale(qty_sum),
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
$function$
;

-- public.has_store_permission(uuid,text)
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$
;

-- public.has_tenant_permission(uuid,uuid,text)
CREATE OR REPLACE FUNCTION public.has_tenant_permission(p_user_id uuid, p_tenant_id uuid, p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT (COALESCE(p_user_id=auth.uid(),false) OR auth.role()='service_role')
 AND public._store_user_permission(p_user_id,p_tenant_id,p_permission);
$function$
;
