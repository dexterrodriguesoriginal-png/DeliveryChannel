-- Live staging (xpplivujnumamospioto) read 2026-12-11 after E2, pg_get_functiondef + catalog. No secrets.
-- orders pdv columns: payment_method character varying, payment_status character varying, status character varying, notes text, idempotency_key uuid, operator_id uuid, register_id uuid, cash_session_id uuid, pdv_device_id uuid
-- TABLE order_payments: id uuid NOT NULL DEFAULT gen_random_uuid(), order_id uuid, tenant_id uuid, provider text NOT NULL, provider_payment_id text, method text NOT NULL, amount numeric(12,2) NOT NULL, status text NOT NULL DEFAULT 'creating'::text, raw_status text, paid_at timestamp with time zone, application_fee numeric(12,2), brcode text, checkout_url text, expires_at timestamp with time zone, lease_until timestamp with time zone, created_at timestamp with time zone NOT NULL DEFAULT now(), retain_until timestamp with time zone NOT NULL DEFAULT (now() + '5 years'::interval), anonymized_at timestamp with time zone
--   CONSTRAINT order_payments_amount_check CHECK ((amount > (0)::numeric))
--   CONSTRAINT order_payments_application_fee_check CHECK (((application_fee IS NULL) OR (application_fee = (0)::numeric)))
--   CONSTRAINT order_payments_check CHECK (((provider <> 'manual_pix'::text) OR (method = 'pix'::text)))
--   CONSTRAINT order_payments_method_check CHECK ((method = ANY (ARRAY['pix'::text, 'card'::text])))
--   CONSTRAINT order_payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL
--   CONSTRAINT order_payments_order_id_key UNIQUE (order_id)
--   CONSTRAINT order_payments_pkey PRIMARY KEY (id)
--   CONSTRAINT order_payments_provider_check CHECK ((provider = ANY (ARRAY['mercadopago'::text, 'pagbank'::text, 'infinitepay'::text, 'manual_pix'::text])))
--   CONSTRAINT order_payments_provider_provider_payment_id_key UNIQUE (provider, provider_payment_id)
--   CONSTRAINT order_payments_status_check CHECK ((status = ANY (ARRAY['creating'::text, 'pending'::text, 'awaiting_confirmation'::text, 'paid'::text, 'failed'::text, 'expired'::text])))
--   CONSTRAINT order_payments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE SET NULL
--   POLICY online_payment_gate SELECT {authenticated} USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = order_payments.order_id))) CHECK -
--   POLICY order_payments_staff SELECT {authenticated} USING has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text]) CHECK -
-- TABLE store_role_permissions: tenant_id uuid NOT NULL, role text NOT NULL, permission text NOT NULL, enabled boolean NOT NULL
--   CONSTRAINT store_role_permissions_check CHECK (((role <> 'OWNER'::text) OR enabled))
--   CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text])))
--   CONSTRAINT store_role_permissions_pkey PRIMARY KEY (tenant_id, role, permission)
--   CONSTRAINT store_role_permissions_role_check CHECK ((role = ANY (ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text, 'WAITER'::text, 'KITCHEN'::text])))
--   CONSTRAINT store_role_permissions_role_fkey FOREIGN KEY (role) REFERENCES roles(id)
--   CONSTRAINT store_role_permissions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   POLICY entrega1_permissions_read SELECT {authenticated} USING has_store_permission(tenant_id, 'manage_team'::text) CHECK -
-- TABLE pdv_cash_sessions: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, register_id uuid NOT NULL, device_id uuid, operator_id uuid NOT NULL, status text NOT NULL DEFAULT 'OPEN'::text, opening_float numeric(12,2) NOT NULL, opened_at timestamp with time zone NOT NULL DEFAULT now(), closed_at timestamp with time zone, closed_by uuid, close_mode text, counted jsonb, expected jsonb, difference jsonb, reconciled_by uuid, reconciled_at timestamp with time zone, notes text
--   CONSTRAINT pdv_cash_sessions_check CHECK (((status = 'OPEN'::text) = (closed_at IS NULL)))
--   CONSTRAINT pdv_cash_sessions_close_mode_check CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text]))))
--   CONSTRAINT pdv_cash_sessions_counted_check CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text)))
--   CONSTRAINT pdv_cash_sessions_device_id_fkey FOREIGN KEY (device_id) REFERENCES pdv_devices(id)
--   CONSTRAINT pdv_cash_sessions_difference_check CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text)))
--   CONSTRAINT pdv_cash_sessions_expected_check CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text)))
--   CONSTRAINT pdv_cash_sessions_notes_check CHECK (((notes IS NULL) OR (length(notes) <= 1000)))
--   CONSTRAINT pdv_cash_sessions_opening_float_check CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric)))
--   CONSTRAINT pdv_cash_sessions_pkey PRIMARY KEY (id)
--   CONSTRAINT pdv_cash_sessions_status_check CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text])))
--   CONSTRAINT pdv_cash_sessions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id)
--   CONSTRAINT pdv_cash_sessions_tenant_id_id_key UNIQUE (tenant_id, id)
--   CONSTRAINT pdv_cash_sessions_tenant_id_register_id_fkey FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--   POLICY pdv_cash_sessions_read SELECT {authenticated} USING _pdv_can_view_cash(tenant_id, operator_id) CHECK -
-- TABLE pdv_cash_movements: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, session_id uuid NOT NULL, kind text NOT NULL, method text NOT NULL DEFAULT 'CASH'::text, amount numeric(12,2) NOT NULL, reason text, order_id uuid, return_id uuid, created_by uuid NOT NULL, approved_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now()
--   CONSTRAINT pdv_cash_movements_amount_check CHECK ((abs(amount) <= (1000000)::numeric))
--   CONSTRAINT pdv_cash_movements_check CHECK (
CASE kind
    WHEN 'OPENING'::text THEN (amount >= (0)::numeric)
    WHEN 'ADJUSTMENT'::text THEN (amount <> (0)::numeric)
    ELSE (amount > (0)::numeric)
END)
--   CONSTRAINT pdv_cash_movements_kind_check CHECK ((kind = ANY (ARRAY['OPENING'::text, 'SALE'::text, 'SUPPLY'::text, 'WITHDRAWAL'::text, 'REFUND'::text, 'ADJUSTMENT'::text])))
--   CONSTRAINT pdv_cash_movements_method_check CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT'::text, 'DEBIT'::text, 'VOUCHER'::text, 'OTHER'::text])))
--   CONSTRAINT pdv_cash_movements_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id)
--   CONSTRAINT pdv_cash_movements_pkey PRIMARY KEY (id)
--   CONSTRAINT pdv_cash_movements_reason_check CHECK (((reason IS NULL) OR (length(reason) <= 300)))
--   CONSTRAINT pdv_cash_movements_tenant_id_session_id_fkey FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
--   POLICY pdv_cash_movements_read SELECT {authenticated} USING (EXISTS ( SELECT 1
   FROM pdv_cash_sessions s
  WHERE ((s.id = pdv_cash_movements.session_id) AND (s.tenant_id = pdv_cash_movements.tenant_id)))) CHECK -
-- TABLE pdv_registers: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, number integer NOT NULL, name text NOT NULL, active boolean NOT NULL DEFAULT true, scale_enabled boolean NOT NULL DEFAULT false, scale_protocol text NOT NULL DEFAULT 'NONE'::text, scale_baud integer NOT NULL DEFAULT 9600, customer_display_enabled boolean NOT NULL DEFAULT false, printer jsonb NOT NULL DEFAULT '{}'::jsonb, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now()
--   CONSTRAINT pdv_registers_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)))
--   CONSTRAINT pdv_registers_number_check CHECK (((number >= 1) AND (number <= 999)))
--   CONSTRAINT pdv_registers_pkey PRIMARY KEY (id)
--   CONSTRAINT pdv_registers_printer_check CHECK (((jsonb_typeof(printer) = 'object'::text) AND (length((printer)::text) <= 4000)))
--   CONSTRAINT pdv_registers_scale_baud_check CHECK ((scale_baud = ANY (ARRAY[2400, 4800, 9600, 19200])))
--   CONSTRAINT pdv_registers_scale_protocol_check CHECK ((scale_protocol = ANY (ARRAY['NONE'::text, 'TOLEDO_PRT'::text, 'FILIZOLA'::text, 'ELGIN_DP'::text])))
--   CONSTRAINT pdv_registers_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   CONSTRAINT pdv_registers_tenant_id_id_key UNIQUE (tenant_id, id)
--   CONSTRAINT pdv_registers_tenant_id_number_key UNIQUE (tenant_id, number)

-- TABLE pdv_devices: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, register_id uuid, kind text NOT NULL, name text NOT NULL, token_hash text NOT NULL, user_agent text, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), last_seen_at timestamp with time zone, revoked_at timestamp with time zone, revoked_by uuid
--   CONSTRAINT pdv_devices_kind_check CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])))
--   CONSTRAINT pdv_devices_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)))
--   CONSTRAINT pdv_devices_pkey PRIMARY KEY (id)
--   CONSTRAINT pdv_devices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   CONSTRAINT pdv_devices_tenant_id_register_id_fkey FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--   CONSTRAINT pdv_devices_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
--   CONSTRAINT pdv_devices_token_hash_key UNIQUE (token_hash)
--   CONSTRAINT pdv_devices_user_agent_check CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)))

-- TABLE order_items: id uuid NOT NULL DEFAULT gen_random_uuid(), order_id uuid NOT NULL, product_id uuid, product_name character varying(255) NOT NULL, quantity numeric(14,3) NOT NULL, unit_price numeric(10,2) NOT NULL, total_price numeric(10,2) NOT NULL, notes text, unit character varying(16) NOT NULL DEFAULT 'un'::character varying, original_unit_price numeric(10,2), discount_amount numeric(10,2) NOT NULL DEFAULT 0, item_kind character varying(16) NOT NULL DEFAULT 'PRODUCT'::character varying, offer_id uuid, card_id uuid, station text, fired_at timestamp with time zone
--   CONSTRAINT order_items_card_id_fkey FOREIGN KEY (card_id) REFERENCES campaign_cards(id) ON DELETE SET NULL
--   CONSTRAINT order_items_custom_product CHECK ((((item_kind)::text = 'CUSTOM'::text) = (product_id IS NULL)))
--   CONSTRAINT order_items_discount_amount_check CHECK ((discount_amount >= (0)::numeric))
--   CONSTRAINT order_items_item_kind_check CHECK (((item_kind)::text = ANY ((ARRAY['PRODUCT'::character varying, 'OFFER'::character varying, 'CARD_PRODUCT'::character varying, 'CUSTOM'::character varying])::text[])))
--   CONSTRAINT order_items_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES offers(id) ON DELETE SET NULL
--   CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
--   CONSTRAINT order_items_pkey PRIMARY KEY (id)
--   CONSTRAINT order_items_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT
--   CONSTRAINT order_items_quantity_check CHECK ((quantity > (0)::numeric))
--   CONSTRAINT order_items_station_check CHECK (((station IS NULL) OR (station = ANY (ARRAY['KITCHEN'::text, 'BAR'::text]))))
--   CONSTRAINT order_items_total_price_check CHECK ((total_price >= (0)::numeric))
--   CONSTRAINT order_items_unit_price_check CHECK ((unit_price >= (0)::numeric))
--   POLICY online_payment_gate SELECT {authenticated} USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = order_items.order_id))) CHECK -
--   POLICY order_items_customer_select SELECT {public} USING (EXISTS ( SELECT 1
   FROM (orders o
     JOIN customers c ON ((c.id = o.customer_id)))
  WHERE ((o.id = order_items.order_id) AND (c.user_id = auth.uid()) AND (c.tenant_id = o.tenant_id)))) CHECK -
--   POLICY order_items_staff_select SELECT {public} USING (is_ceo(auth.uid()) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND (has_tenant_role(auth.uid(), o.tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'OPERATOR'::text, 'CASHIER'::text, 'DELIVERY_MANAGER'::text]) OR ((o.driver_id = auth.uid()) AND has_tenant_role(auth.uid(), o.tenant_id, ARRAY['DRIVER'::text]))))))) CHECK -
--   POLICY order_items_waiter_select SELECT {authenticated} USING (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND ((o.fulfillment_type)::text = 'DINE_IN'::text) AND has_tenant_scoped_role(o.tenant_id, ARRAY['WAITER'::text])))) CHECK -
-- TABLE staff_profiles: tenant_id uuid NOT NULL, user_id uuid NOT NULL, username text NOT NULL, display_name text NOT NULL, role text NOT NULL, phone text, avatar_url text, shift_label text, source text NOT NULL DEFAULT 'STAFF'::text, active boolean NOT NULL DEFAULT true, last_login_at timestamp with time zone, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now()
--   CONSTRAINT staff_profiles_avatar_url_check CHECK (((avatar_url IS NULL) OR (length(avatar_url) <= 500)))
--   CONSTRAINT staff_profiles_created_by_fkey FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
--   CONSTRAINT staff_profiles_display_name_check CHECK (((length(btrim(display_name)) >= 2) AND (length(btrim(display_name)) <= 120)))
--   CONSTRAINT staff_profiles_phone_check CHECK (((phone IS NULL) OR ((length(btrim(phone)) >= 8) AND (length(btrim(phone)) <= 32))))
--   CONSTRAINT staff_profiles_pkey PRIMARY KEY (tenant_id, user_id)
--   CONSTRAINT staff_profiles_role_check CHECK ((role = ANY (ARRAY['MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'KITCHEN'::text, 'WAITER'::text])))
--   CONSTRAINT staff_profiles_shift_label_check CHECK (((shift_label IS NULL) OR ((length(btrim(shift_label)) >= 1) AND (length(btrim(shift_label)) <= 40))))
--   CONSTRAINT staff_profiles_source_check CHECK ((source = ANY (ARRAY['STAFF'::text, 'WAITER'::text])))
--   CONSTRAINT staff_profiles_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   CONSTRAINT staff_profiles_tenant_id_username_key UNIQUE (tenant_id, username)
--   CONSTRAINT staff_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
--   CONSTRAINT staff_profiles_username_check CHECK ((username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'::text))
--   POLICY staff_profiles_read SELECT {authenticated} USING ((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text)) CHECK -

-- ===== _carousel_insert_base(uuid,uuid,jsonb,numeric,numeric,text)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._carousel_insert_base(p_order_id uuid, p_tenant uuid, p_lines jsonb, p_discount numeric, p_eligible_base numeric, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_line JSONB;
    v_total NUMERIC;
    v_share NUMERIC;
    v_allocated NUMERIC := 0;
    v_eligible_seen NUMERIC := 0;
    v_has_fraction boolean;
    v_eligible_left INT;
    v_prev numeric(14,3);
    v_out JSONB := '[]'::jsonb;
    v_pid UUID;
    v_qty numeric(14,3);
BEGIN
    SELECT count(*), bool_or((l ->> 'quantity')::numeric <> trunc((l ->> 'quantity')::numeric))
    INTO v_eligible_left, v_has_fraction
    FROM jsonb_array_elements(p_lines) l WHERE NOT (l ->> 'is_promotional')::boolean;
    FOR v_line IN SELECT l FROM jsonb_array_elements(p_lines) l ORDER BY l ->> 'product_id' NULLS LAST, l ->> 'card_id' LOOP
        v_pid := NULLIF(v_line ->> 'product_id', '')::uuid;
        v_qty := (v_line ->> 'quantity')::numeric;
        v_total := round((v_line ->> 'unit_price')::numeric * v_qty, 2);
        v_share := 0;
        IF COALESCE(p_discount, 0) > 0 AND NOT (v_line ->> 'is_promotional')::boolean THEN
            v_eligible_left := v_eligible_left - 1;
            IF v_eligible_left = 0 THEN
                v_share := p_discount - v_allocated;
            ELSIF v_has_fraction THEN
                v_eligible_seen := v_eligible_seen + v_total;
                v_share := round(p_discount * v_eligible_seen / p_eligible_base, 2) - v_allocated;
            ELSE
                v_share := round(p_discount * v_total / p_eligible_base, 2);
            END IF;
            v_allocated := v_allocated + v_share;
        END IF;

        INSERT INTO public.order_items (order_id, product_id, product_name, quantity, unit_price, total_price, notes, unit,
                                        original_unit_price, discount_amount, item_kind, offer_id, card_id)
        VALUES (p_order_id, v_pid, v_line ->> 'name', v_qty, (v_line ->> 'unit_price')::numeric, v_total,
                v_line ->> 'notes', COALESCE(v_line ->> 'unit', 'un'), (v_line ->> 'original_price')::numeric, v_share,
                COALESCE(v_line ->> 'item_kind', 'PRODUCT'), NULLIF(v_line ->> 'offer_id', '')::uuid,
                NULLIF(v_line ->> 'card_id', '')::uuid);

        IF v_pid IS NOT NULL THEN
            SELECT stock_quantity INTO v_prev FROM public.products WHERE id = v_pid AND tenant_id = p_tenant FOR UPDATE;
            IF v_prev < v_qty THEN
                RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
                    v_line ->> 'name', v_prev, trim_scale(v_qty);
            END IF;
            UPDATE public.products SET stock_quantity = v_prev - v_qty, updated_at = now() WHERE id = v_pid AND tenant_id = p_tenant;
            INSERT INTO public.inventory_movements (tenant_id, product_id, product_name, quantity, type, reference_id, reason,
                                                    previous_stock, new_stock, created_by_name)
            VALUES (p_tenant, v_pid, v_line ->> 'name', -v_qty, 'VENDA', p_order_id::text,
                    'Baixa atômica por venda - Pedido #' || p_order_id::text, v_prev, v_prev - v_qty, p_actor);
        END IF;

        v_out := v_out || jsonb_build_object('product_id', v_pid, 'quantity', trim_scale(v_qty),
            'unit_price', (v_line ->> 'unit_price')::numeric, 'original_unit_price', (v_line ->> 'original_price')::numeric,
            'is_promotional', (v_line ->> 'is_promotional')::boolean, 'discount_amount', v_share);
    END LOOP;
    RETURN v_out;
END;
$function$

-- ===== _checkout_order_summary(uuid,boolean)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._checkout_order_summary(p_order_id uuid, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT jsonb_build_object(
        'order_id', o.id, 'order_number', o.order_number, 'subtotal', o.subtotal, 'discount', o.discount,
        'delivery_fee', o.delivery_fee, 'total_amount', o.total_amount, 'status', o.status,
        'payment_status', o.payment_status,
        'coupon', CASE WHEN o.coupon_code IS NULL THEN NULL ELSE jsonb_build_object('code', o.coupon_code, 'discount', o.discount) END,
        'prep_time_minutes', o.prep_time_minutes,
        'items', COALESCE((SELECT jsonb_agg(jsonb_build_object('product_id', oi.product_id, 'quantity', trim_scale(oi.quantity),
                     'unit_price', oi.unit_price, 'original_unit_price', oi.original_unit_price,
                     'is_promotional', (oi.original_unit_price IS NOT NULL AND oi.unit_price < oi.original_unit_price),
                     'discount_amount', oi.discount_amount) ORDER BY oi.product_id)
                   FROM public.order_items oi WHERE oi.order_id = o.id), '[]'::jsonb),
        'payment', jsonb_build_object('method', o.payment_method,
                     'pix_available', (o.payment_method = 'PIX' AND EXISTS (SELECT 1 FROM public.tenant_payment_settings ps
                                       WHERE ps.tenant_id = o.tenant_id AND ps.pix_enabled))),
        'replayed', p_replayed)
    FROM public.orders o WHERE o.id = p_order_id;
$function$

-- ===== _coupon_consume(uuid,uuid,uuid,uuid,numeric,text,uuid)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._coupon_consume(p_tenant uuid, p_coupon_id uuid, p_order_id uuid, p_customer_id uuid, p_discount numeric, p_channel text, p_applied_by uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    UPDATE public.coupons SET times_used = times_used + 1
    WHERE id = p_coupon_id AND tenant_id = p_tenant AND status = 'ACTIVE'
      AND (usage_limit IS NULL OR times_used < usage_limit);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'COUPON_EXHAUSTED: %', public._coupon_message('COUPON_EXHAUSTED');
    END IF;
    INSERT INTO public.coupon_redemptions (tenant_id, coupon_id, order_id, customer_id, channel, applied_by, discount_amount)
    VALUES (p_tenant, p_coupon_id, p_order_id, p_customer_id, p_channel, p_applied_by, p_discount);
END;
$function$

-- ===== _insert_order_lines(uuid,uuid,jsonb,numeric,numeric,text)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._insert_order_lines(p_order_id uuid, p_tenant uuid, p_lines jsonb, p_discount numeric, p_eligible_base numeric, p_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE plan jsonb; x jsonb; k record; result jsonb; previous numeric;
BEGIN
 plan:=COALESCE(NULLIF(current_setting('app.carousel_plan',true),'')::jsonb,'[]');
 FOR x IN SELECT value FROM jsonb_array_elements(plan) ORDER BY value->>'item' LOOP
  PERFORM public._carousel_terms(p_tenant,(x->>'item')::uuid,(x->>'product')::uuid,(x->>'quantity')::int,now(),true);
  UPDATE public.promotion_carousel_items SET units_sold=units_sold+(x->>'quantity')::int WHERE tenant_id=p_tenant AND id=(x->>'item')::uuid;
 END LOOP;
 FOR k IN SELECT c.product_id,sum(c.quantity*(x.value->>'quantity')::int)::int qty
 FROM jsonb_array_elements(plan) x JOIN public.carousel_kit_components c ON c.item_id=(x.value->>'item')::uuid AND c.tenant_id=p_tenant
 GROUP BY c.product_id ORDER BY c.product_id LOOP
  SELECT stock_quantity INTO previous FROM public.products WHERE tenant_id=p_tenant AND id=k.product_id AND is_active FOR UPDATE;
  IF previous IS NULL OR previous<k.qty THEN RAISE EXCEPTION 'OUT_OF_STOCK: componentes do kit.'; END IF;
  INSERT INTO public.carousel_kit_order_consumptions(tenant_id,order_id,product_id,quantity)
  VALUES(p_tenant,p_order_id,k.product_id,k.qty);
  UPDATE public.products SET stock_quantity=previous-k.qty WHERE tenant_id=p_tenant AND id=k.product_id;
  INSERT INTO public.inventory_movements(tenant_id,product_id,product_name,quantity,type,reference_id,reason,previous_stock,new_stock,created_by_name)
  SELECT p_tenant,id,name,-k.qty,'VENDA',p_order_id::text,'Componentes de kit promocional',previous,previous-k.qty,p_actor
  FROM public.products WHERE tenant_id=p_tenant AND id=k.product_id;
 END LOOP;
 result:=public._carousel_insert_base(p_order_id,p_tenant,p_lines,p_discount,p_eligible_base,p_actor);
 PERFORM set_config('app.carousel_plan','[]',true);
 RETURN result;
END $function$

-- ===== _pdv_cash_movements_immutable()  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_cash_movements_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RAISE EXCEPTION 'CASH_MOVEMENT_IMMUTABLE: movimento de caixa não pode ser alterado nem apagado; registre um ajuste.' USING ERRCODE = '42501';
END $function$

-- ===== _pdv_cash_session_json(uuid)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_cash_session_json(p_session uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object('id', s.id, 'tenant_id', s.tenant_id, 'status', s.status,
    'register', jsonb_build_object('id', r.id, 'number', r.number, 'name', r.name),
    'device_id', s.device_id, 'operator_id', s.operator_id, 'operator_name', public._pdv_operator_name(s.tenant_id, s.operator_id),
    'opening_float', s.opening_float, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
    'movements', (SELECT count(*) FROM public.pdv_cash_movements m WHERE m.session_id = s.id))
  FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id = s.register_id
  WHERE s.id = p_session;
$function$

-- ===== _pdv_device_by_token(text)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_device_by_token(p_token text)
 RETURNS pdv_devices
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT d.* FROM public.pdv_devices d JOIN public.tenants t ON t.id = d.tenant_id
  WHERE d.token_hash = public._pdv_token_hash(p_token) AND d.revoked_at IS NULL AND t.status = 'ACTIVE';
$function$

-- ===== _pdv_operator_name(uuid,uuid)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_operator_name(p_tenant uuid, p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT COALESCE((SELECT sp.display_name FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user),
                  (SELECT NULLIF(btrim(u.name), '') FROM public.users u WHERE u.id = p_user), 'Operador');
$function$

-- ===== _price_items(uuid,jsonb,boolean)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._price_items(p_tenant uuid, p_items jsonb, p_lock boolean)
 RETURNS TABLE(r_product_id uuid, r_quantity numeric, r_notes text, r_name text, r_unit text, r_stock numeric, r_unit_price numeric, r_original_price numeric, r_is_promotional boolean, r_price_source text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_elem jsonb;
  v_key text;
  v_weighed boolean;
  v_weighed_ids uuid[] := ARRAY[]::uuid[];
  v_agg record;
  v_prod record;
  v_price record;
  v_addon_cents integer;
  v_campaign record;
  v_plan jsonb := '[]'::jsonb;
BEGIN
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART: a sacola de compras não pode estar vazia.';
  END IF;
  IF jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'TOO_MANY_ITEMS: máximo de 100 linhas por pedido.';
  END IF;
  PERFORM set_config('app.carousel_plan', '[]', true);
  PERFORM set_config('app.product_option_items', p_items::text, true);
  PERFORM set_config('app.product_option_used', '[]', true);
  FOR v_elem IN SELECT value FROM jsonb_array_elements(p_items) LOOP
    IF jsonb_typeof(v_elem) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'INVALID_ITEM: item do pedido inválido.';
    END IF;
    FOR v_key IN SELECT jsonb_object_keys(v_elem) LOOP
      IF v_key NOT IN ('productId', 'quantity', 'notes', 'options', 'source', 'campaignItemId') THEN
        RAISE EXCEPTION 'UNEXPECTED_FIELD: campo "%" não é aceito nos itens.', v_key;
      END IF;
    END LOOP;
    IF jsonb_typeof(v_elem -> 'productId') IS DISTINCT FROM 'string'
       OR (v_elem ->> 'productId') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION 'INVALID_ITEM: ID do produto inválido no pedido.';
    END IF;
    SELECT p.sold_by_weight INTO v_weighed FROM public.products p
    WHERE p.id = (v_elem ->> 'productId')::uuid AND p.tenant_id = p_tenant;
    IF NOT coalesce(v_weighed, false) OR v_elem ->> 'source' = 'campaign' THEN
      IF jsonb_typeof(v_elem -> 'quantity') IS DISTINCT FROM 'number'
         OR (v_elem ->> 'quantity') !~ '^[0-9]+$'
         OR (v_elem ->> 'quantity')::numeric NOT BETWEEN 1 AND 999 THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.';
      END IF;
    ELSIF jsonb_typeof(v_elem -> 'quantity') IS DISTINCT FROM 'number'
       OR scale((v_elem ->> 'quantity')::numeric) > 3
       OR (v_elem ->> 'quantity')::numeric NOT BETWEEN 0.001 AND 9999.999 THEN
      RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade de produto vendido por peso deve ter no máximo 3 casas decimais e estar entre 0,001 e 9999,999.';
    ELSE
      v_weighed_ids := array_append(v_weighed_ids, (v_elem ->> 'productId')::uuid);
    END IF;
    IF v_elem ? 'notes' AND jsonb_typeof(v_elem -> 'notes') NOT IN ('string', 'null') THEN
      RAISE EXCEPTION 'INVALID_ITEM: observação do item inválida.';
    END IF;
    IF length(COALESCE(v_elem ->> 'notes', '')) > 300 THEN
      RAISE EXCEPTION 'INVALID_ITEM: observação do item com mais de 300 caracteres.';
    END IF;
    IF v_elem ? 'options' AND jsonb_typeof(v_elem -> 'options') IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION 'ADICIONAIS_INVALIDOS: As opções selecionadas são inválidas.';
    END IF;
  END LOOP;
  -- Preserve the legacy per-product cap for regular and campaign cart lines.
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) e
    LEFT JOIN public.products p ON p.id = (e.value ->> 'productId')::uuid AND p.tenant_id = p_tenant
    WHERE NOT coalesce(p.sold_by_weight, false) OR e.value ->> 'source' = 'campaign'
    GROUP BY e.value ->> 'productId'
    HAVING sum((e.value ->> 'quantity')::numeric) > 999
  ) THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: quantidade máxima por produto é 999.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) e
    JOIN public.products p ON p.id = (e.value ->> 'productId')::uuid AND p.tenant_id = p_tenant
    WHERE p.sold_by_weight
    GROUP BY p.id
    HAVING sum((e.value ->> 'quantity')::numeric) > 9999.999
  ) THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade de produto vendido por peso deve ter no máximo 3 casas decimais e estar entre 0,001 e 9999,999.';
  END IF;

  FOR v_agg IN
    SELECT (line.value ->> 'productId')::uuid AS pid,
           sum((line.value ->> 'quantity')::numeric)::numeric(14,3) AS qty,
           string_agg(NULLIF(btrim(line.value ->> 'notes'), ''), ' | ') AS notes,
           line.value ->> 'source' AS source, line.value ->> 'campaignItemId' AS campaign_id,
           line.normalized_options AS selections
    FROM (
      SELECT e.value, public._normalize_product_option_selections(e.value -> 'options') AS normalized_options
      FROM jsonb_array_elements(p_items) e
    ) line
    GROUP BY (line.value ->> 'productId')::uuid, line.normalized_options, line.value ->> 'source', line.value ->> 'campaignItemId'
    ORDER BY (line.value ->> 'productId')::uuid, line.normalized_options::text
  LOOP
    IF p_lock THEN
      SELECT p.* INTO v_prod FROM public.products p
      WHERE p.id = v_agg.pid AND p.tenant_id = p_tenant FOR UPDATE;
    ELSE
      SELECT p.* INTO v_prod FROM public.products p
      WHERE p.id = v_agg.pid AND p.tenant_id = p_tenant;
    END IF;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'PRODUCT_NOT_FOUND: produto não encontrado no catálogo deste estabelecimento.';
    END IF;
    -- Revalidate if a concurrent product edit turned off weighed sales before the row lock.
    IF NOT v_prod.sold_by_weight AND v_agg.pid = ANY(v_weighed_ids) THEN
      IF EXISTS (
        SELECT FROM jsonb_array_elements(p_items) e
        WHERE (e.value ->> 'productId')::uuid = v_agg.pid
          AND ((e.value ->> 'quantity') !~ '^[0-9]+$'
            OR (e.value ->> 'quantity')::numeric NOT BETWEEN 1 AND 999)
      ) THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.';
      END IF;
      IF EXISTS (
        SELECT FROM jsonb_array_elements(p_items) e
        WHERE (e.value ->> 'productId')::uuid = v_agg.pid
        GROUP BY e.value ->> 'productId'
        HAVING sum((e.value ->> 'quantity')::numeric) > 999
      ) THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: quantidade máxima por produto é 999.';
      END IF;
    END IF;
    IF NOT v_prod.is_active THEN
      RAISE EXCEPTION 'PRODUCT_UNAVAILABLE: o produto "%" está temporariamente indisponível.', v_prod.name;
    END IF;
    SELECT * INTO v_price FROM public._effective_product_price(p_tenant, v_agg.pid, now());
    IF v_agg.source = 'campaign' THEN
      SELECT * INTO v_campaign FROM public._carousel_terms(p_tenant, v_agg.campaign_id::uuid, v_agg.pid, v_agg.qty::integer, now(), p_lock);
      v_price.unit_price := v_campaign.unit_price;
      v_price.original_price := v_prod.price;
      -- Coupon eligibility follows the validated origin, even without a reference price.
      v_price.is_promotional := true;
      v_price.price_source := 'CAROUSEL';
      v_plan := v_plan || jsonb_build_object('item', v_agg.campaign_id, 'product', v_agg.pid, 'quantity', v_agg.qty::integer);
    ELSIF v_agg.campaign_id IS NOT NULL OR COALESCE(v_agg.source, 'catalog') <> 'catalog' OR v_prod.carousel_only THEN
      RAISE EXCEPTION 'CAMPAIGN_ITEM_INVALID: origem promocional obrigatória ou inválida.';
    END IF;
    v_addon_cents := public._product_option_selection_price(p_tenant, v_agg.pid, v_agg.selections);
    r_product_id := v_agg.pid;
    r_quantity := v_agg.qty;
    r_notes := v_agg.notes;
    r_name := v_prod.name;
    r_unit := v_prod.unit;
    r_stock := v_prod.stock_quantity;
    r_unit_price := v_price.unit_price + (v_addon_cents::numeric / 100);
    r_original_price := v_price.original_price + (v_addon_cents::numeric / 100);
    r_is_promotional := v_price.is_promotional;
    r_price_source := v_price.price_source;
    RETURN NEXT;
  END LOOP;
  PERFORM set_config('app.carousel_plan', v_plan::text, true);
END;
$function$

-- ===== _store_role_defaults(text)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT CASE p_role
 WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter']
 WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders']
 WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables']
 WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
 WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
 WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
 WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
 WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
$function$

-- ===== _store_tool_enabled(uuid,text)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._store_tool_enabled(p_tenant uuid, p_tool text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT COALESCE((SELECT s.enabled FROM public.store_tools s WHERE s.tenant_id=p_tenant AND s.tool=p_tool),false);
$function$

-- ===== _store_user_permission(uuid,uuid,text)  ACL={postgres=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public._store_user_permission(p_user uuid, p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id=tu.tenant_id
 WHERE tu.user_id=p_user AND tu.tenant_id=p_tenant AND tu.status='ACTIVE' AND t.status='ACTIVE'
 AND p_perm=ANY(public._store_role_defaults('OWNER'))
 AND (tu.role_id='OWNER' OR (p_perm NOT IN('view_finances','manage_subscription')
 AND (tu.role_id<>'KITCHEN' OR (p_perm='manage_kitchen' AND public._store_tool_enabled(p_tenant,'kitchen')))
 AND (tu.role_id<>'WAITER' OR p_perm IN('waiter','manage_tables'))
 AND (tu.role_id<>'DRIVER' OR p_perm IN('view_assigned_orders','deliver_orders'))
 AND (tu.role_id<>'WAITER' OR public._store_tool_enabled(p_tenant,'waiter'))
 AND (p_perm<>'manage_kitchen' OR public._store_tool_enabled(p_tenant,'kitchen'))
 AND (p_perm<>'waiter' OR public._store_tool_enabled(p_tenant,'waiter'))
 AND COALESCE((SELECT rp.enabled FROM public.store_role_permissions rp WHERE rp.tenant_id=p_tenant AND rp.role=tu.role_id AND rp.permission=p_perm),p_perm=ANY(public._store_role_defaults(tu.role_id))))));
$function$

-- ===== _tenant_role_of_caller(uuid)  ACL={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._tenant_role_of_caller(p_tenant_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT tu.role_id
    FROM public.tenant_users tu
    JOIN public.tenants t ON t.id = tu.tenant_id
    WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant_id
      AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE'
    LIMIT 1;
$function$

-- ===== has_store_permission(uuid,text)  ACL={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$

-- ===== pdv_my_cash_session(text)  ACL={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_my_cash_session(p_device_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices; v_uid uuid := auth.uid(); v_id uuid; v_busy uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED: entre com seu usuário.' USING ERRCODE = '28000'; END IF;
  d := public._pdv_device_by_token(p_device_token);
  IF d.id IS NULL OR d.kind <> 'POS' THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = v_uid AND tu.tenant_id = d.tenant_id AND tu.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'FORBIDDEN: seu usuário não faz parte desta loja.' USING ERRCODE = '42501';
  END IF;
  SELECT s.id INTO v_id FROM public.pdv_cash_sessions s WHERE s.tenant_id = d.tenant_id AND s.operator_id = v_uid AND s.status = 'OPEN';
  IF d.register_id IS NOT NULL THEN
    SELECT s.operator_id INTO v_busy FROM public.pdv_cash_sessions s WHERE s.register_id = d.register_id AND s.status = 'OPEN' AND s.operator_id <> v_uid;
  END IF;
  RETURN jsonb_build_object(
    'session', CASE WHEN v_id IS NULL THEN NULL ELSE public._pdv_cash_session_json(v_id) END,
    'can_open', public._store_user_permission(v_uid, d.tenant_id, 'manage_cashier'),
    'register_busy_by', CASE WHEN v_busy IS NULL THEN NULL ELSE public._pdv_operator_name(d.tenant_id, v_busy) END,
    -- Aparelho sem caixa fixo: caixas ativos para escolher (só número, nome e se está ocupado).
    'registers', CASE WHEN d.register_id IS NOT NULL THEN NULL ELSE COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', r.id, 'number', r.number, 'name', r.name,
        'busy', EXISTS (SELECT 1 FROM public.pdv_cash_sessions s WHERE s.register_id = r.id AND s.status = 'OPEN')) ORDER BY r.number)
      FROM public.pdv_registers r WHERE r.tenant_id = d.tenant_id AND r.active), '[]'::jsonb) END);
END $function$

-- ===== pdv_open_cash_session(text,numeric,uuid)  ACL={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_open_cash_session(p_device_token text, p_opening_float numeric, p_register uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  d public.pdv_devices; v_uid uuid := auth.uid(); v_reg uuid; v_float numeric(12,2); v_id uuid; v_other record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED: entre com seu usuário para abrir o caixa.' USING ERRCODE = '28000'; END IF;
  d := public._pdv_device_by_token(p_device_token);
  IF d.id IS NULL OR d.kind <> 'POS' THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(d.tenant_id) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
  IF NOT public._store_user_permission(v_uid, d.tenant_id, 'manage_cashier')
     OR EXISTS (SELECT 1 FROM public.staff_profiles sp WHERE sp.tenant_id = d.tenant_id AND sp.user_id = v_uid AND NOT sp.active) THEN
    RAISE EXCEPTION 'FORBIDDEN: seu usuário não pode abrir caixa nesta loja.' USING ERRCODE = '42501';
  END IF;
  IF d.register_id IS NOT NULL AND p_register IS NOT NULL AND p_register <> d.register_id THEN
    RAISE EXCEPTION 'REGISTER_MISMATCH: este aparelho está ligado a outro caixa.' USING ERRCODE = '22023';
  END IF;
  v_reg := COALESCE(d.register_id, p_register);
  IF v_reg IS NULL THEN RAISE EXCEPTION 'REGISTER_REQUIRED: escolha o caixa.' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pdv_registers r WHERE r.id = v_reg AND r.tenant_id = d.tenant_id AND r.active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  IF p_opening_float IS NULL OR p_opening_float < 0 OR p_opening_float > 100000 OR p_opening_float <> round(p_opening_float, 2) THEN
    RAISE EXCEPTION 'INVALID_INPUT: fundo de troco entre R$ 0,00 e R$ 100.000,00.' USING ERRCODE = '22023';
  END IF;
  v_float := p_opening_float;
  -- Mensagens claras antes da garantia final (índices únicos parciais, que também cobrem a corrida).
  SELECT s.id, r.number, r.name INTO v_other FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id = s.register_id
  WHERE s.tenant_id = d.tenant_id AND s.operator_id = v_uid AND s.status = 'OPEN';
  IF v_other.id IS NOT NULL THEN
    RAISE EXCEPTION 'CASH_SESSION_ALREADY_OPEN: você já tem o caixa % (%) aberto. Feche-o antes de abrir outro.', v_other.number, v_other.name USING ERRCODE = 'P0409';
  END IF;
  SELECT s.id, s.operator_id INTO v_other FROM public.pdv_cash_sessions s WHERE s.register_id = v_reg AND s.status = 'OPEN';
  IF v_other.id IS NOT NULL THEN
    RAISE EXCEPTION 'REGISTER_BUSY: este caixa já está aberto por %.', public._pdv_operator_name(d.tenant_id, v_other.operator_id) USING ERRCODE = 'P0409';
  END IF;
  BEGIN
    INSERT INTO public.pdv_cash_sessions(tenant_id, register_id, device_id, operator_id, opening_float)
    VALUES (d.tenant_id, v_reg, d.id, v_uid, v_float) RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'CASH_SESSION_ALREADY_OPEN: já existe um caixa aberto para você ou para este caixa.' USING ERRCODE = 'P0409';
  END;
  INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, method, amount, reason, created_by)
  VALUES (d.tenant_id, v_id, 'OPENING', 'CASH', v_float, 'Fundo de troco', v_uid);
  UPDATE public.pdv_devices SET last_seen_at = now() WHERE id = d.id;
  RETURN public._pdv_cash_session_json(v_id);
END $function$

-- ===== process_pos_sale_atomic(uuid,jsonb,text,text,text,uuid,text,uuid,text)  ACL={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.process_pos_sale_atomic(p_tenant_id uuid, p_items jsonb, p_payment_method text, p_customer_name text DEFAULT NULL::text, p_customer_phone text DEFAULT NULL::text, p_customer_id uuid DEFAULT NULL::uuid, p_coupon_code text DEFAULT NULL::text, p_idempotency_key uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user UUID := auth.uid();
    v_role TEXT;
    v_actor TEXT;
    v_existing UUID;
    v_cust_id UUID;
    v_cust_name TEXT;
    v_cust_phone TEXT;
    v_name TEXT;
    v_phone TEXT;
    v_lines JSONB := '[]'::jsonb;
    v_line RECORD;
    v_subtotal NUMERIC := 0;
    v_base NUMERIC := 0;
    v_discount NUMERIC := 0;
    v_coupon RECORD;
    v_coupon_id UUID;
    v_coupon_code TEXT;
    v_total NUMERIC;
    v_order_id UUID;
    v_result JSONB;
BEGIN
    IF v_user IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: autenticação necessária.' USING ERRCODE = '42501';
    END IF;
    v_role := public._tenant_role_of_caller(p_tenant_id);
    IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','CASHIER') THEN
        RAISE EXCEPTION 'POS_FORBIDDEN: somente OWNER, MANAGER ou CASHIER da loja podem registrar vendas no PDV.' USING ERRCODE = '42501';
    END IF;
    IF p_payment_method IS NULL OR p_payment_method NOT IN ('PIX','CREDIT_CARD','DEBIT_CARD','CASH') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_METHOD: forma de pagamento "%" inválida.', p_payment_method;
    END IF;
    IF length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_NOTE: observação com mais de 500 caracteres.';
    END IF;
    IF NOT public._rate_limit_hit('pos_sale', public._sha256_hex(v_user::text), p_tenant_id, 60, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas vendas em sequência; aguarde.';
    END IF;

    IF p_idempotency_key IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(p_tenant_id::text || ':' || p_idempotency_key::text, 0));
        SELECT id INTO v_existing FROM public.orders WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key;
        IF v_existing IS NOT NULL THEN
            RETURN public._checkout_order_summary(v_existing, true);
        END IF;
    END IF;

    IF p_customer_id IS NOT NULL THEN
        SELECT id, name, phone INTO v_cust_id, v_cust_name, v_cust_phone
        FROM public.customers WHERE id = p_customer_id AND tenant_id = p_tenant_id;
        IF v_cust_id IS NULL THEN
            RAISE EXCEPTION 'CUSTOMER_NOT_FOUND: cliente não encontrado nesta loja.';
        END IF;
    END IF;
    v_name := left(COALESCE(NULLIF(btrim(p_customer_name), ''), v_cust_name, 'Cliente Balcão'), 120);
    v_phone := left(COALESCE(NULLIF(regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g'), ''), v_cust_phone, ''), 32);

    FOR v_line IN SELECT * FROM public._price_items(p_tenant_id, p_items, true) LOOP
        IF v_line.r_stock < v_line.r_quantity THEN
            RAISE EXCEPTION 'OUT_OF_STOCK: estoque insuficiente para o produto "%". Disponível: %, solicitado: %',
                v_line.r_name, trim_scale(v_line.r_stock), trim_scale(v_line.r_quantity);
        END IF;
        v_subtotal := v_subtotal + round(v_line.r_unit_price * v_line.r_quantity, 2);
        IF NOT v_line.r_is_promotional THEN
            v_base := v_base + round(v_line.r_unit_price * v_line.r_quantity, 2);
        END IF;
        v_lines := v_lines || jsonb_build_object('product_id', v_line.r_product_id, 'quantity', trim_scale(v_line.r_quantity),
            'notes', v_line.r_notes, 'name', v_line.r_name, 'unit', v_line.r_unit, 'unit_price', v_line.r_unit_price,
            'original_price', v_line.r_original_price, 'is_promotional', v_line.r_is_promotional, 'item_kind', 'PRODUCT');
    END LOOP;

    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(p_tenant_id, p_coupon_code, p_customer_id, v_base, true);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;
    v_total := v_subtotal - v_discount;

    SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') INTO v_actor FROM public.users u WHERE u.id = v_user;
    v_actor := COALESCE(v_actor, 'Equipe') || ' (' || v_role || ')';

    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code)
    VALUES (p_tenant_id, p_customer_id, v_name, v_phone, NULL, 'Venda no Balcão (PDV)', NULL,
            v_subtotal, 0, v_discount, v_total, p_payment_method,
            CASE WHEN p_payment_method = 'PIX' THEN 'PENDING' ELSE 'PAID' END,
            'PICKUP', 'DELIVERED', NULLIF(btrim(COALESCE(p_notes, '')), ''), 'pos', NULL, p_idempotency_key, v_coupon_id, v_coupon_code)
    RETURNING id INTO v_order_id;

    PERFORM public._insert_order_lines(v_order_id, p_tenant_id, v_lines, v_discount, v_base, v_actor);

    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(p_tenant_id, v_coupon_id, v_order_id, p_customer_id, v_discount, 'POS', v_user);
    END IF;

    IF p_customer_id IS NOT NULL THEN
        PERFORM set_config('app.internal_customer_update', 'true', true);
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total,
            first_order_date = COALESCE(first_order_date, CURRENT_DATE), last_order_date = CURRENT_DATE, updated_at = now()
        WHERE id = p_customer_id AND tenant_id = p_tenant_id;
        PERFORM set_config('app.internal_customer_update', 'false', true);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'DELIVERED', 'Venda registrada no PDV', v_actor);

    v_result := public._checkout_order_summary(v_order_id, false);
    RETURN v_result;
END;
$function$

-- ===== process_pos_sale_atomic_v2(uuid,jsonb,text,text,text,uuid,text,uuid,text)  ACL={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.process_pos_sale_atomic_v2(p_tenant_id uuid, p_items jsonb, p_payment_method text, p_customer_name text DEFAULT NULL::text, p_customer_phone text DEFAULT NULL::text, p_customer_id uuid DEFAULT NULL::uuid, p_coupon_code text DEFAULT NULL::text, p_idempotency_key uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    RETURN public.process_pos_sale_atomic(
      p_tenant_id, p_items, p_payment_method, p_customer_name, p_customer_phone,
      p_customer_id, p_coupon_code, p_idempotency_key, p_notes
    );
END;
$function$