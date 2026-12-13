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

--
-- =====================================================================================================
-- === ADDENDUM E23 (13/12/2026) — schema vivo verificado só com leitura no STAGING (xpplivujnumamospioto)
-- === e comparado com PRODUÇÃO (qjmhlbipmwobnuctzpft). Complementa (não substitui) tudo o que está acima.
-- === Motivo: o Codex parou na condição obrigatória porque faltavam detalhes de (1) foto de produto,
-- === (2) joins de staff/operador e (3) filtros de caixa/sessão/pagamento.
-- === Formato: coluna tipo [NOT NULL] [DEFAULT ...]; colunas sem NOT NULL são anuláveis.
-- === Todas as tabelas abaixo têm RLS habilitado (staging e produção).
-- =====================================================================================================

-- -----------------------------------------------------------------------------------------------------
-- A) FOTO DE PRODUTO E CATEGORIA
-- -----------------------------------------------------------------------------------------------------
-- A foto do produto é a coluna public.products.image_url. NÃO existe tabela separada de fotos de produto
-- (tabelas com "media" no nome: public.pdv_screensaver_media, que é da proteção de tela E10, e
--  public.marketing_media_assets / public.marketing_media_publication_log, que são de marketing; nenhuma é foto de produto).
-- products.image_url é text NOT NULL, mas pode ser string VAZIA: no staging 29 de 64 produtos têm image_url = ''
-- (em produção 0 de 330). No top_products, trate '' (e só espaços) como "sem foto" e devolva null para o frontend usar o ícone de fallback.
-- products (staging = produção, colunas iguais):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; category_id uuid; name varchar NOT NULL; description text;
--   image_url text NOT NULL; price numeric NOT NULL; promotional_price numeric; cost_price numeric; sku varchar; unit varchar NOT NULL DEFAULT 'un';
--   stock_quantity numeric NOT NULL DEFAULT 0; min_stock_alert int4 DEFAULT 5; is_active bool NOT NULL DEFAULT true; is_featured bool NOT NULL DEFAULT false;
--   created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now(); is_demo bool NOT NULL DEFAULT false;
--   stock_unit varchar NOT NULL DEFAULT 'un'; min_stock numeric NOT NULL DEFAULT 5; safety_stock numeric NOT NULL DEFAULT 0; track_lots bool NOT NULL DEFAULT false;
--   stock_is_resale bool NOT NULL DEFAULT false; carousel_only bool NOT NULL DEFAULT false; sold_by_weight bool NOT NULL DEFAULT false; scale_plu text; barcode text
--   PK (id); UNIQUE (tenant_id, id); FK category_id -> categories(id) ON DELETE SET NULL; FK tenant_id -> tenants(id) ON DELETE CASCADE
--   índices: idx_products_category (category_id); idx_products_tenant (tenant_id, is_active); idx_products_demo (tenant_id, is_demo);
--     products_tenant_scale_plu_key UNIQUE (tenant_id, scale_plu) WHERE scale_plu IS NOT NULL
--   custo: products.cost_price existe, mas custo/rentabilidade é E29 (fora do escopo; order_items.unit_cost ainda não existe em produção).
-- categories (staging = produção):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; name varchar NOT NULL; description text; image_url text; display_order int4 NOT NULL DEFAULT 0;
--   is_active bool NOT NULL DEFAULT true; created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now(); is_demo bool NOT NULL DEFAULT false;
--   station text (CHECK NULL ou KITCHEN/BAR); color text
--   PK (id); FK tenant_id -> tenants(id) ON DELETE CASCADE; índices idx_categories_tenant (tenant_id, is_active), idx_categories_demo (tenant_id, is_demo)
-- Join categoria (igual ao get_tenant_reports_summary): order_items oi LEFT JOIN products p ON p.id = oi.product_id LEFT JOIN categories c ON c.id = p.category_id
--   Filtro category_id: p.category_id = <valor>; filtro product_id: oi.product_id = <valor>.
--   order_items.product_id é ANULÁVEL (item_kind = 'CUSTOM' => product_id IS NULL, CHECK order_items_custom_product); item sem produto não tem foto nem categoria
--   (categoria cai em 'uncategorized' / 'Geral / Sem Categoria', como no resumo atual). No staging 14 de 64 produtos têm category_id nulo.

-- -----------------------------------------------------------------------------------------------------
-- B) STAFF / OPERADOR (joins)
-- -----------------------------------------------------------------------------------------------------
-- staff_profiles (staging = produção):
--   tenant_id uuid NOT NULL; user_id uuid NOT NULL; username text NOT NULL; display_name text NOT NULL; role text NOT NULL; phone text; avatar_url text;
--   shift_label text; source text NOT NULL DEFAULT 'STAFF'; active bool NOT NULL DEFAULT true; last_login_at timestamptz; created_by uuid;
--   created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now()
--   PK (tenant_id, user_id)  <-- chave composta: o join TEM que usar tenant_id E user_id
--   UNIQUE (tenant_id, username); FK user_id -> public.users(id) ON DELETE CASCADE; FK tenant_id -> tenants(id) ON DELETE CASCADE; FK created_by -> users(id) ON DELETE SET NULL
--   CHECK role IN ('MANAGER','CASHIER','OPERATOR','KITCHEN','WAITER'); CHECK source IN ('STAFF','WAITER'); avatar_url <= 500 chars
--   índices: staff_profiles_user_idx (user_id); staff_profiles_tenant_active_idx (tenant_id, active)
--   Obs.: o DONO (OWNER) não tem linha em staff_profiles (os papéis de staff_profiles não incluem OWNER).
-- tenant_users (staging = produção):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); user_id uuid NOT NULL; tenant_id uuid; role_id varchar NOT NULL; status varchar NOT NULL DEFAULT 'ACTIVE';
--   created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now()
--   PK (id); UNIQUE (user_id, tenant_id); FK user_id -> users(id) ON DELETE CASCADE; FK tenant_id -> tenants(id) ON DELETE CASCADE; FK role_id -> roles(id)
--   CHECK status IN ('ACTIVE','SUSPENDED','INVITED','PENDING','INACTIVE')
--   roles.id possíveis: CASHIER, CEO, CUSTOMER, DELIVERY_MANAGER, DRIVER, KITCHEN, MANAGER, OPERATOR, OWNER, SUPER_ADMIN, WAITER
-- users (staging = produção): id uuid NOT NULL (FK -> auth.users(id) ON DELETE CASCADE); name varchar NOT NULL; email varchar NOT NULL; avatar_url text;
--   created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now(); phone varchar
-- waiter_profiles (staging = produção; garçom antigo, copiado para staff_profiles pelo backfill da E1):
--   user_id uuid NOT NULL (PK; FK -> users(id) ON DELETE CASCADE); tenant_id uuid NOT NULL; username text NOT NULL; phone text NOT NULL; contact_email text; photo_url text;
--   active bool NOT NULL DEFAULT true; created_by uuid; created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now()
-- Semântica dos ids de operador (confirmado na migração E6 20261208001000: pos_sale grava operator_id = v_user = auth.uid() de quem vendeu):
--   orders.operator_id              = public.users.id / auth.uid() de quem fez a venda no PDV (SEM FK; pode ser dono/gerente sem linha em staff_profiles)
--   orders.waiter_id                = public.users.id do garçom (FK -> users(id) ON DELETE SET NULL)
--   pdv_cash_sessions.operator_id   = public.users.id de quem abriu o caixa (NOT NULL, SEM FK)
--   pdv_returns.operator_id         = operador que fez a devolução; pdv_sale_payments.created_by = quem registrou o pagamento
-- Join recomendado (mesmo critério de public._pdv_operator_name, já usado pelo caixa):
--   nome   = COALESCE(sp.display_name, NULLIF(btrim(u.name), ''), 'Operador')
--   avatar = COALESCE(sp.avatar_url, u.avatar_url)
--   LEFT JOIN public.staff_profiles sp ON sp.tenant_id = o.tenant_id AND sp.user_id = COALESCE(o.operator_id, o.waiter_id)
--   LEFT JOIN public.users u ON u.id = COALESCE(o.operator_id, o.waiter_id)
--   Nunca devolva users.email, users.phone nem staff_profiles.phone.
-- Dados reais: no staging nenhum pedido tem operator_id/waiter_id/register_id/cash_session_id preenchido (os 7 pedidos origin='pos' são do PDV antigo,
--   de 14 a 19/10/2026); as 2 sessões de caixa existentes têm operator_id que casa com staff_profiles. Em produção há 1 pedido com waiter_id e 18 com tab_id.
--   Ou seja, o ranking de operadores pode vir vazio: o frontend precisa do estado vazio amigável.

-- -----------------------------------------------------------------------------------------------------
-- C) CAIXA, SESSÃO (turno), APARELHO E PAGAMENTO (filtros)
-- -----------------------------------------------------------------------------------------------------
-- orders (staging; diferenças de produção no item E):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; customer_id uuid; driver_id uuid; order_number int4 NOT NULL DEFAULT nextval('orders_order_number_seq');
--   customer_name varchar NOT NULL; customer_phone varchar NOT NULL; customer_email varchar; delivery_address text NOT NULL; address_details jsonb;
--   subtotal numeric NOT NULL; delivery_fee numeric NOT NULL DEFAULT 0.00; discount numeric NOT NULL DEFAULT 0.00; total_amount numeric NOT NULL;
--   payment_method varchar NOT NULL; payment_status varchar NOT NULL DEFAULT 'PENDING'; fulfillment_type varchar NOT NULL DEFAULT 'DELIVERY'; status varchar NOT NULL DEFAULT 'PENDING';
--   notes text; origin varchar NOT NULL DEFAULT 'direct'; created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now(); prep_time_minutes int4;
--   idempotency_key uuid; coupon_id uuid; coupon_code varchar; campaign_id uuid; card_id uuid; offer_id uuid; attribution_source varchar; store_delivery_share numeric; driver_payout numeric;
--   driver_accepted_at timestamptz; picked_up_at timestamptz; delivered_at timestamptz; tab_id uuid; round_no int4; ordered_by_session_id uuid; archived_at timestamptz; archived_by uuid;
--   awaiting_online_payment bool NOT NULL DEFAULT false; waiter_id uuid; delivered_by uuid; totem_device_id uuid;
--   operator_id uuid; register_id uuid; cash_session_id uuid; pdv_device_id uuid   <-- 4 colunas do PDV v2 (E5), anuláveis, sem default
--   CHECKs de valores: payment_method IN ('PIX','CREDIT_CARD','DEBIT_CARD','CASH'); payment_status IN ('PENDING','PAID','PAYMENT_ON_DELIVERY','REFUNDED');
--     fulfillment_type IN ('DELIVERY','PICKUP','DINE_IN'); status IN ('PENDING','CONFIRMED','PREPARING','READY','WAITING_FOR_DRIVER','OUT_FOR_DELIVERY','DELIVERED','CANCELLED');
--     total_amount = (subtotal - discount) + delivery_fee
--   FKs: register_id -> pdv_registers(id); cash_session_id -> pdv_cash_sessions(id); pdv_device_id -> pdv_devices(id); totem_device_id -> totem_devices(id) ON DELETE SET NULL;
--     waiter_id -> users(id) ON DELETE SET NULL; (tenant_id, tab_id) -> dining_tabs(tenant_id, id); customer_id -> customers(id); tenant_id -> tenants(id); operator_id SEM FK
--   índices úteis: orders_pdv_cash_session_idx (cash_session_id) WHERE cash_session_id IS NOT NULL; orders_waiter_idx (tenant_id, waiter_id, created_at) WHERE waiter_id IS NOT NULL;
--     orders_totem_device (totem_device_id) WHERE totem_device_id IS NOT NULL; idx_orders_tenant_status (tenant_id, status).
--     NÃO existe índice (tenant_id, created_at) puro nem por operator_id/register_id (por isso os índices novos do item 7 do prompt).
--   Comentário vivo: orders.cash_session_id = 'PDV v2 (E5): sessão de caixa da venda. Nulo para pedidos que não vieram do PDV novo.'
--   Dados pessoais do cliente em orders (NUNCA retornar): customer_name, customer_phone, customer_email, delivery_address, address_details.
-- order_items (staging; produção sem unit_cost):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); order_id uuid NOT NULL; product_id uuid; product_name varchar NOT NULL; quantity numeric NOT NULL; unit_price numeric NOT NULL;
--   total_price numeric NOT NULL; notes text; unit varchar NOT NULL DEFAULT 'un'; original_unit_price numeric; discount_amount numeric NOT NULL DEFAULT 0;
--   item_kind varchar NOT NULL DEFAULT 'PRODUCT'; offer_id uuid; card_id uuid; station text; fired_at timestamptz; unit_cost numeric   <-- unit_cost só no staging (E21)
--   PK (id); FK order_id -> orders(id) ON DELETE CASCADE; FK product_id -> products(id) ON DELETE RESTRICT
--   CHECK item_kind IN ('PRODUCT','OFFER','CARD_PRODUCT','CUSTOM'); quantity > 0
--   índices: idx_order_items_order (order_id); menu_best_sellers_items_idx (order_id, product_id) INCLUDE (quantity)
--   order_items NÃO tem tenant_id, caixa, sessão, canal nem pagamento: tudo isso vem de orders pelo order_id.
-- pdv_registers (staging = produção):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; number int4 NOT NULL; name text NOT NULL; active bool NOT NULL DEFAULT true;
--   scale_enabled bool NOT NULL DEFAULT false; scale_protocol text NOT NULL DEFAULT 'NONE'; scale_baud int4 NOT NULL DEFAULT 9600; customer_display_enabled bool NOT NULL DEFAULT false;
--   printer jsonb NOT NULL DEFAULT '{}'; created_by uuid; created_at timestamptz NOT NULL DEFAULT now(); updated_at timestamptz NOT NULL DEFAULT now()
--   PK (id); UNIQUE (tenant_id, id); UNIQUE (tenant_id, number); FK tenant_id -> tenants(id) ON DELETE CASCADE
--   Rótulo do filtro "caixa": number + name.
-- pdv_cash_sessions (staging; produção sem reconcile_note):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; register_id uuid NOT NULL; device_id uuid; operator_id uuid NOT NULL; status text NOT NULL DEFAULT 'OPEN';
--   opening_float numeric NOT NULL; opened_at timestamptz NOT NULL DEFAULT now(); closed_at timestamptz; closed_by uuid; close_mode text; counted jsonb; expected jsonb; difference jsonb;
--   reconciled_by uuid; reconciled_at timestamptz; notes text; reconcile_note text   <-- reconcile_note só no staging (E17)
--   PK (id); UNIQUE (tenant_id, id); FK (tenant_id, register_id) -> pdv_registers(tenant_id, id); FK device_id -> pdv_devices(id); operator_id SEM FK
--   CHECK status IN ('OPEN','CLOSED','RECONCILED'); CHECK (status = 'OPEN') = (closed_at IS NULL)
--   índices: pdv_cash_sessions_tenant_idx (tenant_id, status, opened_at DESC); UNIQUE parcial one_open_per_operator (tenant_id, operator_id) WHERE status='OPEN';
--     UNIQUE parcial one_open_per_register (register_id) WHERE status='OPEN'
--   Filtro register_id: orders.register_id = <valor> (ou, via sessão, orders.cash_session_id -> pdv_cash_sessions.register_id).
--   Filtro cash_session_id (turno): orders.cash_session_id = <valor>.
--   Pedidos fora do PDV v2 têm register_id/cash_session_id nulos e ficam de fora quando esses filtros são usados.
-- pdv_devices (staging = produção):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; register_id uuid; kind text NOT NULL (CHECK 'POS' ou 'CUSTOMER_DISPLAY'); name text NOT NULL; token_hash text NOT NULL;
--   user_agent text; created_by uuid; created_at timestamptz NOT NULL DEFAULT now(); last_seen_at timestamptz; revoked_at timestamptz; revoked_by uuid
--   PK (id); UNIQUE (token_hash); FK (tenant_id, register_id) -> pdv_registers(tenant_id, id)
--   Não é usado por nenhum filtro da E23 (orders.pdv_device_id aponta para cá). token_hash nunca sai.
-- pdv_sale_payments (SÓ STAGING; chega em produção com E6):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; order_id uuid NOT NULL; cash_session_id uuid NOT NULL; method text NOT NULL; amount numeric NOT NULL;
--   received_amount numeric; change_amount numeric NOT NULL DEFAULT 0; reference text; created_by uuid NOT NULL; created_at timestamptz NOT NULL DEFAULT now()
--   PK (id); FK order_id -> orders(id); FK cash_session_id -> pdv_cash_sessions(id); FK (tenant_id, cash_session_id) -> pdv_cash_sessions(tenant_id, id)
--   CHECK method IN ('CASH','PIX','CREDIT_CARD','DEBIT_CARD','OTHER'); amount > 0; troco só em CASH
--   índices: pdv_sale_payments_order_idx (tenant_id, order_id); pdv_sale_payments_session_idx (cash_session_id)
--   amount é o valor aplicado na venda (sem troco); received_amount = amount + change_amount.
--   Filtro payment_method: casa se existir linha do pedido com esse method ou, para pedido sem linhas em pdv_sale_payments, se orders.payment_method = <valor>.
-- pdv_returns (SÓ STAGING; chega em produção com E21):
--   id uuid NOT NULL; tenant_id uuid NOT NULL; order_id uuid NOT NULL; session_id uuid NOT NULL; operator_id uuid NOT NULL; self_authorized bool NOT NULL; kind text NOT NULL;
--   reason text NOT NULL; total_amount numeric NOT NULL; refunds jsonb NOT NULL; approval_id uuid; approved_by uuid NOT NULL; client_key uuid NOT NULL; request jsonb NOT NULL;
--   created_at timestamptz NOT NULL DEFAULT now()
--   PK (id); UNIQUE (approval_id); UNIQUE (tenant_id, client_key); FK order_id -> orders(id); FK session_id -> pdv_cash_sessions(id)  <-- a coluna da sessão aqui se chama session_id
--   CHECK kind IN ('RETURN','EXCHANGE')
--   índices: pdv_returns_order_idx (order_id); pdv_returns_session_idx (session_id, created_at)
--   Período das devoluções: pdv_returns.created_at em [p_from, p_to).
-- pdv_return_items (SÓ STAGING; chega em produção com E21):
--   return_id uuid NOT NULL; order_item_id uuid NOT NULL; product_id uuid NOT NULL; quantity numeric NOT NULL; amount numeric NOT NULL; restocked bool NOT NULL; damaged_reason text
--   PK (return_id, order_item_id); FK return_id -> pdv_returns(id); FK order_item_id -> order_items(id); índice pdv_return_items_line_idx (order_item_id)
-- dining_tabs (staging = produção; só se precisar para o canal MESA):
--   id uuid NOT NULL DEFAULT gen_random_uuid(); tenant_id uuid NOT NULL; mode text NOT NULL; table_id uuid NOT NULL; card_number int4; status text NOT NULL DEFAULT 'OPEN';
--   opened_at timestamptz NOT NULL DEFAULT now(); closed_at timestamptz; waiter_id uuid (FK -> users(id)); guests int4 NOT NULL DEFAULT 1; service_fee_percent numeric NOT NULL DEFAULT 0;
--   service_fee_removed bool NOT NULL DEFAULT false; merged_into_tab_id uuid; responsible_user_id uuid; responsible_since timestamptz; holder_claimable bool NOT NULL DEFAULT false;
--   closed_by uuid; waiter_authorized_by uuid; waiter_authorized_at timestamptz
--   PK (id); UNIQUE (tenant_id, id); orders.(tenant_id, tab_id) -> dining_tabs(tenant_id, id)
-- order_payments (staging = produção; pagamento online do app do cliente, NÃO é a venda dividida do PDV): colunas já listadas acima.

-- -----------------------------------------------------------------------------------------------------
-- D) FUNÇÃO DE APOIO PARA NOME DO OPERADOR (só leitura/reuso; NÃO alterar)
-- -----------------------------------------------------------------------------------------------------
-- public._pdv_operator_name(uuid,uuid)  md5=e003aac862fa1da5c876d2d517e1886b  crlf=false  prod=MESMO  acl={postgres=X/postgres} (não executável por authenticated; copie a lógica, não chame)
-- public.staff_list(uuid) exige manage_team (não serve para a tela de relatórios); public.pdv_list_cash_sessions exige _pdv_is_manager. A E23 não precisa chamá-las.
CREATE OR REPLACE FUNCTION public._pdv_operator_name(p_tenant uuid, p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT COALESCE((SELECT sp.display_name FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user),
                  (SELECT NULLIF(btrim(u.name), '') FROM public.users u WHERE u.id = p_user), 'Operador');
$function$
;

-- -----------------------------------------------------------------------------------------------------
-- E) DIFERENÇAS STAGING x PRODUÇÃO relevantes para a E23 (produção lida em 13/12/2026)
-- -----------------------------------------------------------------------------------------------------
-- products, categories, staff_profiles, tenant_users, users, waiter_profiles, pdv_registers, pdv_devices: colunas, constraints e índices IGUAIS.
-- orders: mesmas colunas (inclusive operator_id, register_id, cash_session_id, pdv_device_id e as FKs do PDV); só muda a ordem física de
--   store_delivery_share/driver_payout e o nome do CHECK de prep_time_minutes (chk_orders_prep_time em produção, orders_prep_time_minutes_check no staging). Irrelevante para a E23.
-- order_items: produção NÃO tem unit_cost (E29; não usar).
-- pdv_cash_sessions: produção NÃO tem reconcile_note (chega com E17). Não usar essa coluna.
-- pdv_cash_movements: produção NÃO tem client_key (não é usado pela E23).
-- pdv_sale_payments, pdv_returns, pdv_return_items, private.pdv_e22_restore: AUSENTES em produção até o pacote E6..E22 (a precondição da migração E23 exige que existam).
-- Valores de orders.origin em produção incluem 'direct' e 'qr_code' (inclusive qr_code + DINE_IN, mesa), além de storefront/pos; no staging: storefront, storefront_promo, pos.
--   Por isso o canal OUTROS existe e o mapeamento não pode depender só de origin.
-- Produção: staff_profiles vazia (0 linhas) e pdv_registers vazia (0 linhas) hoje.
-- Fuso do banco: UTC nos dois ambientes; por isso a série por dia/hora precisa converter para America/Sao_Paulo explicitamente (created_at AT TIME ZONE 'America/Sao_Paulo').
