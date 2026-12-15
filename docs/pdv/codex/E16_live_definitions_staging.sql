-- Live staging (xpplivujnumamospioto) read 2026-12-12 after E6+E9+E10 (migrations up to 20261213000100). pg_get_functiondef + catalog. No secrets.
-- CR (\r) stripped here for readability; md5 shown is md5(replace(pg_get_functiondef(oid), E'\r','')).
-- PROD (qjmhlbipmwobnuctzpft) on 2026-12-12 has only up to E2 (20261208000900); E6 -> E9 -> E10 will be applied before E16.
-- PROD note: _rate_limit_hit has CRLF in prod (normalized md5 equal). _store_role_defaults in prod is the pre-E6 text (md5n a86ebfbcb10dad04fa2f8994fe8c058d); after E6+E9 it must equal the staging md5n below.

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
--   INDEX CREATE UNIQUE INDEX pdv_cash_movements_pkey ON public.pdv_cash_movements USING btree (id)
--   INDEX CREATE INDEX pdv_cash_movements_session_idx ON public.pdv_cash_movements USING btree (session_id, created_at)
--   INDEX CREATE INDEX pdv_cash_movements_tenant_idx ON public.pdv_cash_movements USING btree (tenant_id, created_at DESC)
--   INDEX CREATE UNIQUE INDEX pdv_cash_movements_one_opening ON public.pdv_cash_movements USING btree (session_id) WHERE (kind = 'OPENING'::text)
--   POLICY pdv_cash_movements_read r USING (EXISTS ( SELECT 1
   FROM pdv_cash_sessions s
  WHERE ((s.id = pdv_cash_movements.session_id) AND (s.tenant_id = pdv_cash_movements.tenant_id))))
--   TRIGGER pdv_cash_movements_no_truncate
--   TRIGGER pdv_cash_movements_no_update
--   ACL postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=ar/postgres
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
--   INDEX CREATE UNIQUE INDEX pdv_cash_sessions_pkey ON public.pdv_cash_sessions USING btree (id)
--   INDEX CREATE UNIQUE INDEX pdv_cash_sessions_tenant_id_id_key ON public.pdv_cash_sessions USING btree (tenant_id, id)
--   INDEX CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions USING btree (tenant_id, operator_id) WHERE (status = 'OPEN'::text)
--   INDEX CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions USING btree (register_id) WHERE (status = 'OPEN'::text)
--   INDEX CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions USING btree (tenant_id, status, opened_at DESC)
--   POLICY pdv_cash_sessions_read r USING _pdv_can_view_cash(tenant_id, operator_id)
--   ACL postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arw/postgres
-- TABLE pdv_devices: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, register_id uuid, kind text NOT NULL, name text NOT NULL, token_hash text NOT NULL, user_agent text, created_by uuid, created_at timestamp with time zone NOT NULL DEFAULT now(), last_seen_at timestamp with time zone, revoked_at timestamp with time zone, revoked_by uuid
--   CONSTRAINT pdv_devices_kind_check CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])))
--   CONSTRAINT pdv_devices_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 40)))
--   CONSTRAINT pdv_devices_pkey PRIMARY KEY (id)
--   CONSTRAINT pdv_devices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   CONSTRAINT pdv_devices_tenant_id_register_id_fkey FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)
--   CONSTRAINT pdv_devices_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
--   CONSTRAINT pdv_devices_token_hash_key UNIQUE (token_hash)
--   CONSTRAINT pdv_devices_user_agent_check CHECK (((user_agent IS NULL) OR (length(user_agent) <= 200)))
--   INDEX CREATE UNIQUE INDEX pdv_devices_pkey ON public.pdv_devices USING btree (id)
--   INDEX CREATE UNIQUE INDEX pdv_devices_token_hash_key ON public.pdv_devices USING btree (token_hash)
--   INDEX CREATE INDEX pdv_devices_tenant_idx ON public.pdv_devices USING btree (tenant_id, revoked_at)
--   ACL postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres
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
--   INDEX CREATE UNIQUE INDEX pdv_registers_pkey ON public.pdv_registers USING btree (id)
--   INDEX CREATE UNIQUE INDEX pdv_registers_tenant_id_number_key ON public.pdv_registers USING btree (tenant_id, number)
--   INDEX CREATE UNIQUE INDEX pdv_registers_tenant_id_id_key ON public.pdv_registers USING btree (tenant_id, id)
--   ACL postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres
-- TABLE pdv_sale_payments: id uuid NOT NULL DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL, order_id uuid NOT NULL, cash_session_id uuid NOT NULL, method text NOT NULL, amount numeric(12,2) NOT NULL, received_amount numeric(12,2), change_amount numeric(12,2) NOT NULL DEFAULT 0, reference text, created_by uuid NOT NULL, created_at timestamp with time zone NOT NULL DEFAULT now()
--   CONSTRAINT pdv_sale_payments_amount_check CHECK (((amount > (0)::numeric) AND (amount < 'Infinity'::numeric)))
--   CONSTRAINT pdv_sale_payments_cash_session_id_fkey FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id)
--   CONSTRAINT pdv_sale_payments_change_amount_check CHECK (((change_amount >= (0)::numeric) AND (change_amount < 'Infinity'::numeric)))
--   CONSTRAINT pdv_sale_payments_check CHECK (((method = 'CASH'::text) OR ((received_amount IS NULL) AND (change_amount = (0)::numeric))))
--   CONSTRAINT pdv_sale_payments_check1 CHECK (
CASE
    WHEN (received_amount IS NULL) THEN (change_amount = (0)::numeric)
    ELSE (received_amount = (amount + change_amount))
END)
--   CONSTRAINT pdv_sale_payments_method_check CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT_CARD'::text, 'DEBIT_CARD'::text, 'OTHER'::text])))
--   CONSTRAINT pdv_sale_payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id)
--   CONSTRAINT pdv_sale_payments_pkey PRIMARY KEY (id)
--   CONSTRAINT pdv_sale_payments_reference_check CHECK ((length(reference) <= 120))
--   CONSTRAINT pdv_sale_payments_tenant_id_cash_session_id_fkey FOREIGN KEY (tenant_id, cash_session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
--   INDEX CREATE UNIQUE INDEX pdv_sale_payments_pkey ON public.pdv_sale_payments USING btree (id)
--   INDEX CREATE INDEX pdv_sale_payments_order_idx ON public.pdv_sale_payments USING btree (tenant_id, order_id)
--   INDEX CREATE INDEX pdv_sale_payments_session_idx ON public.pdv_sale_payments USING btree (cash_session_id)
--   POLICY pdv_sale_payments_read r USING (EXISTS ( SELECT
   FROM pdv_cash_sessions s
  WHERE ((s.id = pdv_sale_payments.cash_session_id) AND (s.tenant_id = pdv_sale_payments.tenant_id))))
--   TRIGGER pdv_sale_payments_immutable
--   ACL postgres=arwdDxtm/postgres,authenticated=r/postgres
-- TABLE staff_pins: tenant_id uuid NOT NULL, user_id uuid NOT NULL, pin_hash text NOT NULL, failed_attempts integer NOT NULL DEFAULT 0, locked_until timestamp with time zone, updated_by uuid, updated_at timestamp with time zone NOT NULL DEFAULT now()
--   CONSTRAINT staff_pins_failed_attempts_check CHECK ((failed_attempts >= 0))
--   CONSTRAINT staff_pins_pkey PRIMARY KEY (tenant_id, user_id)
--   CONSTRAINT staff_pins_tenant_id_user_id_fkey FOREIGN KEY (tenant_id, user_id) REFERENCES staff_profiles(tenant_id, user_id) ON DELETE CASCADE
--   INDEX CREATE UNIQUE INDEX staff_pins_pkey ON public.staff_pins USING btree (tenant_id, user_id)
--   ACL postgres=arwdDxtm/postgres,service_role=Dxtm/postgres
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
--   INDEX CREATE UNIQUE INDEX staff_profiles_pkey ON public.staff_profiles USING btree (tenant_id, user_id)
--   INDEX CREATE UNIQUE INDEX staff_profiles_tenant_id_username_key ON public.staff_profiles USING btree (tenant_id, username)
--   INDEX CREATE INDEX staff_profiles_tenant_active_idx ON public.staff_profiles USING btree (tenant_id, active)
--   INDEX CREATE INDEX staff_profiles_user_idx ON public.staff_profiles USING btree (user_id)
--   POLICY staff_profiles_read r USING ((user_id = auth.uid()) OR has_store_permission(tenant_id, 'manage_team'::text))
--   ACL postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres
-- TABLE store_role_permissions: tenant_id uuid NOT NULL, role text NOT NULL, permission text NOT NULL, enabled boolean NOT NULL
--   CONSTRAINT store_role_permissions_check CHECK (((role <> 'OWNER'::text) OR enabled))
--   CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text])))
--   CONSTRAINT store_role_permissions_pkey PRIMARY KEY (tenant_id, role, permission)
--   CONSTRAINT store_role_permissions_role_check CHECK ((role = ANY (ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text, 'OPERATOR'::text, 'DELIVERY_MANAGER'::text, 'DRIVER'::text, 'WAITER'::text, 'KITCHEN'::text])))
--   CONSTRAINT store_role_permissions_role_fkey FOREIGN KEY (role) REFERENCES roles(id)
--   CONSTRAINT store_role_permissions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   INDEX CREATE UNIQUE INDEX store_role_permissions_pkey ON public.store_role_permissions USING btree (tenant_id, role, permission)
--   POLICY entrega1_permissions_read r USING has_store_permission(tenant_id, 'manage_team'::text)
--   ACL postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres
-- TABLE tenant_modules: tenant_id uuid NOT NULL, module_key text NOT NULL, enabled boolean NOT NULL DEFAULT false, config jsonb NOT NULL DEFAULT '{}'::jsonb, updated_by uuid, updated_at timestamp with time zone NOT NULL DEFAULT now()
--   CONSTRAINT tenant_modules_module_key_check CHECK ((module_key = ANY (ARRAY['addons'::text, 'barcode'::text, 'counter'::text, 'credit_tab'::text, 'delivery'::text, 'dine_in'::text, 'kds'::text, 'loyalty'::text, 'nota_fiscal'::text, 'pickup'::text, 'pos'::text, 'printing'::text, 'quotes'::text, 'reserve_exchange'::text, 'scheduling'::text, 'service_fee'::text, 'store_presentation'::text, 'street_vendor'::text, 'substitution'::text, 'totem'::text, 'variants'::text, 'weight'::text])))
--   CONSTRAINT tenant_modules_pkey PRIMARY KEY (tenant_id, module_key)
--   CONSTRAINT tenant_modules_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   CONSTRAINT tenant_modules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
--   INDEX CREATE UNIQUE INDEX tenant_modules_pkey ON public.tenant_modules USING btree (tenant_id, module_key)
--   INDEX CREATE INDEX idx_tenant_modules_enabled ON public.tenant_modules USING btree (tenant_id, module_key) WHERE enabled
--   POLICY tenant_modules_select_members r USING is_tenant_module_member(tenant_id)
--   TRIGGER salon_delivery_code_setting_guard
--   ACL postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres

-- ===== _pdv_can_view_cash(p_tenant uuid, p_operator uuid)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=6146a7ac5868c9a771cb52d461105434
CREATE OR REPLACE FUNCTION public._pdv_can_view_cash(p_tenant uuid, p_operator uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND (
    (p_operator = auth.uid() AND EXISTS (SELECT 1 FROM public.tenant_users tu
       WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant AND tu.status = 'ACTIVE'))
    OR public._pdv_is_manager(p_tenant));
$function$
;

-- ===== _pdv_cash_session_json(p_session uuid)  ACL={postgres=X/postgres}  md5(normalized)=82be9ee5452f24994db6a280e7345201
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
;

-- ===== _pdv_device_by_token(p_token text)  ACL={postgres=X/postgres}  md5(normalized)=e6c7f976171b491ad850f7c77215eb5d
CREATE OR REPLACE FUNCTION public._pdv_device_by_token(p_token text)
 RETURNS pdv_devices
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT d.* FROM public.pdv_devices d JOIN public.tenants t ON t.id = d.tenant_id
  WHERE d.token_hash = public._pdv_token_hash(p_token) AND d.revoked_at IS NULL AND t.status = 'ACTIVE';
$function$
;

-- ===== _pdv_is_manager(p_tenant uuid)  ACL={postgres=X/postgres}  md5(normalized)=548b2df832b12baa339b2061b775ca1a
CREATE OR REPLACE FUNCTION public._pdv_is_manager(p_tenant uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id = tu.tenant_id
    WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE'
      AND tu.role_id IN ('OWNER','MANAGER'));
$function$
;

-- ===== _pdv_operator_name(p_tenant uuid, p_user uuid)  ACL={postgres=X/postgres}  md5(normalized)=e003aac862fa1da5c876d2d517e1886b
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

-- ===== _pdv_require_manager(p_tenant uuid)  ACL={postgres=X/postgres}  md5(normalized)=a7a3a0e176b3536de9352b2a6b28280d
CREATE OR REPLACE FUNCTION public._pdv_require_manager(p_tenant uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT public._pdv_is_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente o dono ou o gerente gerencia caixas e aparelhos.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(p_tenant) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
END $function$
;

-- ===== _pdv_v2_enabled(p_tenant uuid)  ACL={postgres=X/postgres}  md5(normalized)=5eb4689ab87f088a58683aa9203a5e68
CREATE OR REPLACE FUNCTION public._pdv_v2_enabled(p_tenant uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.tenant_modules m JOIN public.tenants t ON t.id = m.tenant_id
    WHERE m.tenant_id = p_tenant AND m.module_key = 'pos' AND m.enabled AND t.status = 'ACTIVE'
      AND COALESCE(m.config, '{}'::jsonb) -> 'pdv_v2' = 'true'::jsonb);
$function$
;

-- ===== _rate_limit_hit(p_scope text, p_subject text, p_tenant uuid, p_limit integer, p_window_s integer)  ACL={postgres=X/postgres}  md5(normalized)=8fa760466f555cd9b9f59bcbaac7cf26
CREATE OR REPLACE FUNCTION public._rate_limit_hit(p_scope text, p_subject text, p_tenant uuid, p_limit integer, p_window_s integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_window TIMESTAMPTZ;
    v_hits INT;
BEGIN
    IF p_subject IS NULL OR p_subject = '' THEN
        RETURN true;
    END IF;
    v_window := to_timestamp(floor(extract(epoch FROM now()) / GREATEST(p_window_s, 1)) * GREATEST(p_window_s, 1));
    INSERT INTO public.security_rate_limits (scope, subject_key, tenant_id, window_start, hits)
    VALUES (p_scope, p_subject, p_tenant, v_window, 1)
    ON CONFLICT (scope, subject_key, window_start) DO UPDATE SET hits = public.security_rate_limits.hits + 1
    RETURNING hits INTO v_hits;
    -- limpeza oportunista (retenção de 24 h)
    IF random() < 0.01 THEN
        DELETE FROM public.security_rate_limits WHERE window_start < now() - interval '24 hours';
    END IF;
    RETURN v_hits <= p_limit;
END;
$function$
;

-- ===== _staff_pin_is_acceptable(p_pin text)  ACL={postgres=X/postgres}  md5(normalized)=38c9bd1b88adcc2e3e4e84a8204e89c7
CREATE OR REPLACE FUNCTION public._staff_pin_is_acceptable(p_pin text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT p_pin ~ '^[0-9]{4,6}$'
     AND p_pin !~ '^(.)\1+$'
     AND position(p_pin IN '0123456789') = 0
     AND position(p_pin IN '9876543210') = 0;
$function$
;

-- ===== _store_role_defaults(p_role text)  ACL={postgres=X/postgres}  md5(normalized)=d95d6922db1d64a849334bde6d321b0b
CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT CASE p_role
 WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design']
 WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design']
 WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables','pdv_sell','pdv_discount']
 WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
 WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
 WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
 WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
 WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
$function$
;

-- ===== _store_user_permission(p_user uuid, p_tenant uuid, p_perm text)  ACL={postgres=X/postgres,service_role=X/postgres}  md5(normalized)=0d7ca007867afe09eed48ac2fcff3429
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
;

-- ===== has_store_permission(p_tenant uuid, p_perm text)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=03a05644eb43ea278e2d8e56b43894d9
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$
;

-- ===== pdv_device_context(p_token text)  ACL={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}  md5(normalized)=671f7e71dd6e99d21e39c81ef7acf7c3
CREATE OR REPLACE FUNCTION public.pdv_device_context(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices; v_t record; v_r record;
BEGIN
  d := public._pdv_device_by_token(p_token);
  IF d.id IS NULL THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(d.tenant_id) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
  UPDATE public.pdv_devices SET last_seen_at = now() WHERE id = d.id AND (last_seen_at IS NULL OR last_seen_at < now() - interval '60 seconds');
  SELECT t.id, t.name, t.slug, th.logo_url INTO v_t
  FROM public.tenants t LEFT JOIN public.tenant_themes th ON th.tenant_id = t.id WHERE t.id = d.tenant_id;
  SELECT id, number, name, scale_enabled, scale_protocol, scale_baud, customer_display_enabled INTO v_r
  FROM public.pdv_registers WHERE id = d.register_id AND active;
  RETURN jsonb_build_object('device_id', d.id, 'kind', d.kind, 'device_name', d.name,
    'tenant_id', v_t.id, 'store_name', v_t.name, 'slug', v_t.slug, 'logo_url', v_t.logo_url,
    'register', CASE WHEN v_r.id IS NULL THEN NULL ELSE jsonb_build_object('id', v_r.id, 'number', v_r.number, 'name', v_r.name,
      'scale_enabled', v_r.scale_enabled, 'scale_protocol', v_r.scale_protocol, 'scale_baud', v_r.scale_baud,
      'customer_display_enabled', v_r.customer_display_enabled) END);
END $function$
;

-- ===== pdv_list_cash_sessions(p_tenant uuid, p_status text, p_limit integer)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=80287925863ec5ff3cb2fdc37f89aea0
CREATE OR REPLACE FUNCTION public.pdv_list_cash_sessions(p_tenant uuid, p_status text DEFAULT 'OPEN'::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT public._pdv_is_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente o dono ou o gerente vê os caixas da loja.' USING ERRCODE = '42501';
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('OPEN','CLOSED','RECONCILED') THEN
    RAISE EXCEPTION 'INVALID_INPUT: situação inválida.' USING ERRCODE = '22023';
  END IF;
  RETURN COALESCE((SELECT jsonb_agg(public._pdv_cash_session_json(x.id) ORDER BY x.opened_at DESC)
    FROM (SELECT s.id, s.opened_at FROM public.pdv_cash_sessions s
          WHERE s.tenant_id = p_tenant AND (p_status IS NULL OR s.status = p_status)
          ORDER BY s.opened_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)) x), '[]'::jsonb);
END $function$
;

-- ===== pdv_my_cash_session(p_device_token text)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=62ef9d2ee6e0738c6f1c47cc98a85b71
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
;

-- ===== pdv_open_cash_session(p_device_token text, p_opening_float numeric, p_register uuid)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=fa1449b335821357bca66245100439a5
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
;

-- ===== pos_sale_v3(p_device_token text, p_items jsonb, p_payments jsonb, p_idempotency_key uuid, p_customer_name text, p_customer_phone text, p_customer_id uuid, p_coupon_code text, p_notes text)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=2ad622d8e99c97c013b66456b480ae55
CREATE OR REPLACE FUNCTION public.pos_sale_v3(p_device_token text, p_items jsonb, p_payments jsonb, p_idempotency_key uuid, p_customer_name text DEFAULT NULL::text, p_customer_phone text DEFAULT NULL::text, p_customer_id uuid DEFAULT NULL::uuid, p_coupon_code text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    d public.pdv_devices;
    v_session uuid;
    v_register uuid;
    v_tenant uuid;
    v_hash text;
    v_catalog jsonb := '[]';
    item jsonb;
    pay jsonb;
    v_amount numeric;
    v_received numeric;
    v_change numeric;
    v_paid numeric := 0;
    v_max numeric := 0;
    v_method text;
    v_payments jsonb := '[]';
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
    d := public._pdv_device_by_token(p_device_token);
    IF d.id IS NULL OR d.kind <> 'POS' THEN
        RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho inválido ou desconectado.';
    END IF;
    v_tenant := d.tenant_id;
    IF NOT public._pdv_v2_enabled(v_tenant) THEN
        RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.';
    END IF;
    IF NOT public._store_user_permission(v_user,v_tenant,'pdv_sell')
       OR EXISTS (SELECT FROM public.staff_profiles WHERE tenant_id=v_tenant AND user_id=v_user AND NOT active) THEN
        RAISE EXCEPTION 'POS_FORBIDDEN: seu usuário não pode vender nesta loja.';
    END IF;
    v_role := public._tenant_role_of_caller(v_tenant);
    IF p_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'INVALID_KEY: informe a chave da venda.';
    END IF;
    v_hash := public._sha256_hex(jsonb_build_array(d.id,v_user,p_items,p_payments,p_customer_name,
        p_customer_phone,p_customer_id,p_coupon_code,p_notes)::text);
    PERFORM pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':' || p_idempotency_key::text, 0));
    SELECT id INTO v_existing FROM public.orders WHERE tenant_id=v_tenant AND idempotency_key=p_idempotency_key;
    IF FOUND THEN
        SELECT summary INTO v_result FROM private.pdv_e6_receipts WHERE order_id=v_existing AND fingerprint=v_hash;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave já utilizada em outra venda.';
        END IF;
        -- Repeticao autorizada mesmo apos o fechamento do caixa.
        RETURN v_result || jsonb_build_object('replayed', true);
    END IF;
    -- Sem caixa fixo, vale somente o caixa escolhido na abertura neste aparelho.
    SELECT id,register_id INTO v_session,v_register FROM public.pdv_cash_sessions
     WHERE tenant_id=v_tenant AND operator_id=v_user AND status='OPEN'
       AND (register_id=d.register_id OR (d.register_id IS NULL AND device_id=d.id))
     FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'CASH_SESSION_REQUIRED: abra seu caixa neste aparelho antes de vender.';
    END IF;
    IF length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_NOTE: observação com mais de 500 caracteres.';
    END IF;
    IF NOT public._rate_limit_hit('pos_sale', public._sha256_hex(v_user::text), v_tenant, 60, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas vendas em sequência; aguarde.';
    END IF;

    IF p_customer_id IS NOT NULL THEN
        SELECT id, name, phone INTO v_cust_id, v_cust_name, v_cust_phone
        FROM public.customers WHERE id = p_customer_id AND tenant_id = v_tenant;
        IF v_cust_id IS NULL THEN
            RAISE EXCEPTION 'CUSTOMER_NOT_FOUND: cliente não encontrado nesta loja.';
        END IF;
    END IF;
    v_name := left(COALESCE(NULLIF(btrim(p_customer_name), ''), v_cust_name, 'Cliente Balcão'), 120);
    v_phone := left(COALESCE(NULLIF(regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g'), ''), v_cust_phone, ''), 32);


    IF (CASE WHEN jsonb_typeof(p_items)='array' THEN jsonb_array_length(p_items) ELSE 0 END) NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'INVALID_ITEMS: informe de 1 a 100 itens.';
    END IF;
    FOR item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
        IF item->>'kind' = 'CUSTOM' THEN
            IF NOT public._store_user_permission(v_user,v_tenant,'pdv_price_override') THEN
                RAISE EXCEPTION 'PRICE_OVERRIDE_REQUIRED: sem permissão para itens avulsos.';
            END IF;
            IF item - ARRAY['kind','name','unitPrice','quantity','notes'] <> '{}'
               OR jsonb_typeof(item->'name') IS DISTINCT FROM 'string'
               OR length(btrim(item->>'name')) NOT BETWEEN 1 AND 80
               OR jsonb_typeof(item->'quantity') IS DISTINCT FROM 'number'
               OR item->>'quantity' !~ '^[1-9][0-9]{0,2}$'
               OR jsonb_typeof(item->'unitPrice') IS DISTINCT FROM 'number'
               OR (item->>'unitPrice')::numeric NOT BETWEEN 0.01 AND 99999.99
               OR scale((item->>'unitPrice')::numeric)>2
               OR jsonb_typeof(item->'notes') <> 'string' OR length(item->>'notes')>500 THEN
                RAISE EXCEPTION 'INVALID_CUSTOM: confira nome, preço, quantidade e observação do item avulso.';
            END IF;
            v_subtotal := v_subtotal + (item->>'unitPrice')::numeric * (item->>'quantity')::int;
            -- O rateio de _carousel_insert_base exclui linhas marcadas como promocionais.
            v_lines := v_lines || jsonb_build_object('item_kind','CUSTOM','name',btrim(item->>'name'),
                'quantity',item->'quantity','unit_price',item->'unitPrice','notes',item->>'notes','is_promotional',true);
        ELSE
            v_catalog := v_catalog || jsonb_build_array(item);
        END IF;
    END LOOP;

    IF v_catalog <> '[]' THEN
        FOR v_line IN SELECT * FROM public._price_items(v_tenant, v_catalog, true) LOOP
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
    ELSE
        PERFORM set_config('app.carousel_plan','[]',true);
        PERFORM set_config('app.product_option_items','[]',true);
    END IF;

    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        IF NOT public._store_user_permission(v_user,v_tenant,'pdv_discount') THEN
            RAISE EXCEPTION 'DISCOUNT_FORBIDDEN: sem permissão para aplicar cupom.';
        END IF;
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(v_tenant, p_coupon_code, p_customer_id, v_base, true);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;
    v_total := v_subtotal - v_discount;

    IF (CASE WHEN jsonb_typeof(p_payments)='array' THEN jsonb_array_length(p_payments) ELSE 0 END) NOT BETWEEN 1 AND 4 THEN
        RAISE EXCEPTION 'INVALID_PAYMENTS: informe de um a quatro pagamentos.';
    END IF;
    FOR pay IN SELECT value FROM jsonb_array_elements(p_payments) LOOP
        IF jsonb_typeof(pay) <> 'object' OR COALESCE(pay->>'method','') NOT IN ('CASH','PIX','CREDIT_CARD','DEBIT_CARD','OTHER')
           OR jsonb_typeof(pay->'amount') IS DISTINCT FROM 'number'
           OR jsonb_typeof(pay->'reference') <> 'string' OR length(pay->>'reference')>120
           OR pay - ARRAY['method','amount','received','reference'] <> '{}' THEN
            RAISE EXCEPTION 'INVALID_PAYMENT: confira forma, valor e referência do pagamento.';
        END IF;
        v_amount := (pay->>'amount')::numeric;
        IF v_amount <= 0 OR v_amount > 1000000 OR scale(v_amount)>2 THEN
            RAISE EXCEPTION 'INVALID_PAYMENT: valor fora do limite do caixa ou com mais de duas casas.';
        END IF;
        IF pay ? 'received' AND (pay->>'method'<>'CASH' OR jsonb_typeof(pay->'received') <> 'number') THEN
            RAISE EXCEPTION 'INVALID_RECEIVED: informe o valor recebido apenas em dinheiro.';
        END IF;
        v_received := (pay->>'received')::numeric;
        IF v_received < v_amount OR scale(v_received)>2 OR v_received>9999999999.99 THEN
            RAISE EXCEPTION 'INVALID_RECEIVED: valor recebido insuficiente ou inválido.';
        END IF;
        v_change := coalesce(v_received-v_amount,0);
        v_paid := v_paid + v_amount;
        IF v_amount > v_max THEN
            v_max := v_amount;
            v_method := CASE WHEN pay->>'method'='OTHER' THEN 'CASH' ELSE pay->>'method' END;
        END IF;
        v_payments := v_payments || jsonb_build_object('method',pay->>'method','amount',v_amount,
            'received',v_received,'change',v_change);
    END LOOP;
    IF v_paid <> v_total THEN
        RAISE EXCEPTION 'PAYMENT_TOTAL_MISMATCH: soma dos pagamentos diferente do total da venda.';
    END IF;

    SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') INTO v_actor FROM public.users u WHERE u.id = v_user;
    v_actor := COALESCE(v_actor, 'Equipe') || ' (' || v_role || ')';

    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code,
                               operator_id, register_id, cash_session_id, pdv_device_id)
    VALUES (v_tenant, p_customer_id, v_name, v_phone, NULL, 'Venda no Balcão (PDV)', NULL,
            v_subtotal, 0, v_discount, v_total, v_method,
            CASE WHEN v_method = 'PIX' THEN 'PENDING' ELSE 'PAID' END,
            'PICKUP', 'DELIVERED', NULLIF(btrim(COALESCE(p_notes, '')), ''), 'pos', NULL, p_idempotency_key, v_coupon_id, v_coupon_code,
            v_user, v_register, v_session, d.id)
    RETURNING id INTO v_order_id;

    PERFORM public._insert_order_lines(v_order_id, v_tenant, v_lines, v_discount, v_base, v_actor);

    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(v_tenant, v_coupon_id, v_order_id, p_customer_id, v_discount, 'POS', v_user);
    END IF;

    IF p_customer_id IS NOT NULL THEN
        PERFORM set_config('app.internal_customer_update', 'true', true);
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total,
            first_order_date = COALESCE(first_order_date, CURRENT_DATE), last_order_date = CURRENT_DATE, updated_at = now()
        WHERE id = p_customer_id AND tenant_id = v_tenant;
        PERFORM set_config('app.internal_customer_update', 'false', true);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'DELIVERED', 'Venda registrada no PDV', v_actor);

    INSERT INTO public.pdv_sale_payments(tenant_id,order_id,cash_session_id,method,amount,
                                         received_amount,change_amount,reference,created_by)
    SELECT v_tenant,v_order_id,v_session,x->>'method',(x->>'amount')::numeric,
           (x->>'received')::numeric,(x->>'change')::numeric,p_payments->(n::int-1)->>'reference',v_user
      FROM jsonb_array_elements(v_payments) WITH ORDINALITY AS parts(x,n);

    INSERT INTO public.pdv_cash_movements(tenant_id,session_id,kind,method,amount,order_id,created_by)
    SELECT v_tenant,v_session,'SALE',
           CASE x->>'method' WHEN 'CREDIT_CARD' THEN 'CREDIT' WHEN 'DEBIT_CARD' THEN 'DEBIT' ELSE x->>'method' END,
           (x->>'amount')::numeric,v_order_id,v_user
      FROM jsonb_array_elements(v_payments) AS parts(x);

    v_result := public._checkout_order_summary(v_order_id,false)
        || jsonb_build_object('payments',v_payments,'cashSessionId',v_session);
    INSERT INTO private.pdv_e6_receipts VALUES (v_order_id,v_hash,v_result);
    RETURN v_result;
END;
$function$
;

-- ===== staff_verify_pin(p_tenant uuid, p_username text, p_pin text)  ACL={postgres=X/postgres,authenticated=X/postgres}  md5(normalized)=4d49be943b33f08d866acc4880277e74
CREATE OR REPLACE FUNCTION public.staff_verify_pin(p_tenant uuid, p_username text, p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_actor uuid := auth.uid(); v_sp record; v_pin record;
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id = tu.tenant_id
       WHERE tu.tenant_id = p_tenant AND tu.user_id = v_actor AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem acesso a esta loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._rate_limit_hit('staff_pin_actor', v_actor::text || '|' || p_tenant::text, p_tenant, 30, 300) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'RATE_LIMITED');
  END IF;
  SELECT sp.user_id, sp.role, COALESCE(NULLIF(btrim(u.name), ''), sp.display_name) AS name INTO v_sp
    FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
    LEFT JOIN public.users u ON u.id = sp.user_id
   WHERE sp.tenant_id = p_tenant AND sp.username = lower(btrim(COALESCE(p_username,''))) AND sp.active;
  IF v_sp.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'INVALID'); END IF;
  SELECT * INTO v_pin FROM public.staff_pins p WHERE p.tenant_id = p_tenant AND p.user_id = v_sp.user_id FOR UPDATE;
  IF v_pin.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'INVALID'); END IF;
  IF v_pin.locked_until IS NOT NULL AND v_pin.locked_until > now() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'LOCKED', 'locked_until', v_pin.locked_until);
  END IF;
  IF p_pin IS NOT NULL AND extensions.crypt(p_pin, v_pin.pin_hash) = v_pin.pin_hash THEN
    UPDATE public.staff_pins SET failed_attempts = 0, locked_until = NULL WHERE tenant_id = p_tenant AND user_id = v_sp.user_id;
    RETURN jsonb_build_object('ok', true, 'user_id', v_sp.user_id, 'role', v_sp.role, 'display_name', v_sp.name);
  END IF;
  UPDATE public.staff_pins
     SET failed_attempts = failed_attempts + 1,
         locked_until = CASE WHEN failed_attempts + 1 >= 5 THEN now() + interval '5 minutes' ELSE locked_until END
   WHERE tenant_id = p_tenant AND user_id = v_sp.user_id;
  RETURN jsonb_build_object('ok', false, 'reason', CASE WHEN v_pin.failed_attempts + 1 >= 5 THEN 'LOCKED' ELSE 'INVALID' END);
END $function$
;
