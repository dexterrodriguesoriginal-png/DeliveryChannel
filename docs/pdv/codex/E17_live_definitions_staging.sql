-- PDV v2 E17 — definições vivas do STAGING (xpplivujnumamospioto) lidas em 2026-12-12 após E6+E9+E10+E16.
-- Fonte da verdade para a E17. md5 = md5(replace(pg_get_functiondef, E'\r','')).

-- CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text])))

-- _store_role_defaults(text) md5_normalized=b344a71ac8fde43b2daa7bc0bd63f16c has_cr=false acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT CASE p_role
 WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers']
 WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers']
 WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables','pdv_sell','pdv_discount','pdv_cash_movement','pdv_close_register']
 WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
 WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
 WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
 WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
 WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
$function$

;

-- _store_user_permission(uuid,uuid,text) md5_normalized=0d7ca007867afe09eed48ac2fcff3429 has_cr=false acl={postgres=X/postgres,service_role=X/postgres}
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

-- _pdv_is_manager(uuid) md5_normalized=548b2df832b12baa339b2061b775ca1a has_cr=false acl={postgres=X/postgres}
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

-- _pdv_can_view_cash(uuid,uuid) md5_normalized=6146a7ac5868c9a771cb52d461105434 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres}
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

-- _pdv_cash_session_json(uuid) md5_normalized=82be9ee5452f24994db6a280e7345201 has_cr=false acl={postgres=X/postgres}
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

-- pdv_list_cash_sessions(uuid,text,integer) md5_normalized=80287925863ec5ff3cb2fdc37f89aea0 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres}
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

-- _pdv_operator_name(uuid,uuid) md5_normalized=e003aac862fa1da5c876d2d517e1886b has_cr=false acl={postgres=X/postgres}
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

-- _pdv_cash_settings(uuid) md5_normalized=0251910cbc857ac2d732a19f23638bf5 has_cr=false acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_cash_settings(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_build_object(
 'pdv_blind_close',CASE WHEN jsonb_typeof(c->'pdv_blind_close')='boolean' THEN c->'pdv_blind_close' ELSE 'true'::jsonb END,
 'pdv_show_difference',c->'pdv_show_difference' IS NOT DISTINCT FROM 'true'::jsonb,
 'pdv_withdrawal_limit',CASE WHEN jsonb_typeof(w)='number' AND w>='0'::jsonb THEN w ELSE '200'::jsonb END,
 'pdv_close_diff_limit',CASE WHEN jsonb_typeof(d)='number' AND d>='0'::jsonb THEN d ELSE '5'::jsonb END)
 FROM (SELECT config c,config->'pdv_withdrawal_limit' w,config->'pdv_close_diff_limit' d
 FROM (SELECT (SELECT config FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos') config) settings) m
$function$

;

-- _pdv_cash_expected(uuid) md5_normalized=89ffdb7eb606a8b12ab62dcb3878a6d7 has_cr=false acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_cash_expected(sid uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_object_agg(k,total) FROM (
 SELECT k,coalesce(sum(CASE WHEN kind IN ('WITHDRAWAL','REFUND') THEN -amount ELSE amount END),0) total
 FROM unnest(ARRAY['CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER']) k
 LEFT JOIN public.pdv_cash_movements ON session_id=sid AND method=k GROUP BY k) totals
$function$

;

-- pdv_close_cash_session(text,jsonb,text,text) md5_normalized=5e7b97edf5148713bbd99e3cb9a3b0d4 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_close_cash_session(p_device_token text, p_counted jsonb, p_notes text DEFAULT NULL::text, p_approval_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_close_register');
 cfg jsonb:=public._pdv_cash_settings(s.tenant_id);
 totals jsonb:=public._pdv_cash_expected(s.id);
 diff jsonb;
 delta numeric;
 result jsonb;
BEGIN
 IF jsonb_typeof(p_counted) IS DISTINCT FROM 'object' OR NOT p_counted?'CASH' OR length(p_notes)>1000
 THEN RAISE EXCEPTION 'INVALID_COUNT: confira a contagem e a observação.'; END IF;
 IF EXISTS(SELECT FROM jsonb_each(p_counted) WHERE NOT totals?key OR CASE WHEN jsonb_typeof(value)='number'
 THEN value::numeric NOT BETWEEN 0 AND 9999999999.99 OR round(value::numeric,2)<>value::numeric ELSE true END)
 THEN RAISE EXCEPTION 'INVALID_COUNT: confira os valores.'; END IF;
 SELECT jsonb_object_agg(key,coalesce((p_counted->>key)::numeric,0)-value::numeric) INTO diff FROM jsonb_each(totals);
 delta:=abs((diff->>'CASH')::numeric);
 IF delta>(cfg->>'pdv_close_diff_limit')::numeric THEN
   PERFORM public._pdv_consume(s.id,'CLOSE_DIFFERENCE',delta,p_approval_token,s.id);
 END IF;
 UPDATE public.pdv_cash_sessions SET status='CLOSED',closed_at=clock_timestamp(),closed_by=s.operator_id,
 close_mode=CASE WHEN (cfg->>'pdv_blind_close')::boolean THEN 'BLIND' ELSE 'OPEN' END,
 counted=p_counted,expected=totals,difference=diff,notes=p_notes WHERE id=s.id RETURNING * INTO s;
 result:=jsonb_build_object('status',s.status,'closed_at',s.closed_at,'close_mode',s.close_mode);
 IF s.close_mode='OPEN' THEN RETURN result||jsonb_build_object('counted',p_counted,'expected',totals,'difference',diff); END IF;
 IF (cfg->>'pdv_show_difference')::boolean THEN
   result:=result||jsonb_build_object('difference_registered',EXISTS(SELECT FROM jsonb_each(diff) WHERE value::numeric<>0));
 END IF;
 RETURN result;
END $function$

;

-- pdv_my_cash_summary(text) md5_normalized=7841fafca082b5d9840678517c28aa55 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_my_cash_summary(p_device_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,NULL);
 cfg jsonb:=public._pdv_cash_settings(s.tenant_id);
BEGIN
 RETURN cfg||jsonb_build_object('opening_float',s.opening_float,'opened_at',s.opened_at,
 'register',(SELECT name FROM public.pdv_registers WHERE id=s.register_id),
 'operator',public._pdv_operator_name(s.tenant_id,s.operator_id),
 'sale_count',(SELECT count(DISTINCT order_id) FROM public.pdv_cash_movements WHERE session_id=s.id AND kind='SALE'),
 'sales',coalesce((SELECT jsonb_agg(CASE WHEN (cfg->>'pdv_blind_close')::boolean THEN to_jsonb(v)-'amount' ELSE to_jsonb(v) END ORDER BY created_at DESC,number DESC)
 FROM (SELECT (r.summary->>'order_number')::integer number,min(created_at) created_at,sum(amount) amount
 FROM public.pdv_cash_movements JOIN private.pdv_e6_receipts r USING(order_id) WHERE session_id=s.id AND kind='SALE' GROUP BY order_id,r.summary ORDER BY min(created_at) DESC LIMIT 5) v),'[]'),
 'movements',coalesce((SELECT jsonb_agg(jsonb_build_object('kind',kind,'reason',reason,'amount',amount,'created_at',created_at) ORDER BY created_at DESC)
 FROM public.pdv_cash_movements WHERE session_id=s.id AND kind IN ('SUPPLY','WITHDRAWAL')),'[]'));
END $function$

;

/* POLICIES
[
 {
  "t": "pdv_cash_movements",
  "p": "pdv_cash_movements_read",
  "cmd": "SELECT",
  "roles": "{authenticated}",
  "qual": "(EXISTS ( SELECT 1\n   FROM pdv_cash_sessions s\n  WHERE ((s.id = pdv_cash_movements.session_id) AND (s.tenant_id = pdv_cash_movements.tenant_id))))",
  "check": null
 },
 {
  "t": "pdv_cash_sessions",
  "p": "pdv_cash_sessions_read",
  "cmd": "SELECT",
  "roles": "{authenticated}",
  "qual": "_pdv_can_view_cash(tenant_id, operator_id)",
  "check": null
 },
 {
  "t": "tenant_modules",
  "p": "tenant_modules_select_members",
  "cmd": "SELECT",
  "roles": "{authenticated}",
  "qual": "is_tenant_module_member(tenant_id)",
  "check": null
 }
]
*/

/* TABLE ACL
[
 {
  "t": "pdv_approvals",
  "acl": "{postgres=arwdDxtm/postgres}"
 },
 {
  "t": "pdv_cash_movements",
  "acl": "{postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=ar/postgres}"
 },
 {
  "t": "pdv_cash_sessions",
  "acl": "{postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=arw/postgres}"
 },
 {
  "t": "tenant_modules",
  "acl": "{postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}"
 }
]
*/

/* CONSTRAINTS
[
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_check",
  "d": "CHECK (((status = 'OPEN'::text) = (closed_at IS NULL)))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_close_mode_check",
  "d": "CHECK (((close_mode IS NULL) OR (close_mode = ANY (ARRAY['BLIND'::text, 'OPEN'::text]))))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_counted_check",
  "d": "CHECK (((counted IS NULL) OR (jsonb_typeof(counted) = 'object'::text)))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_device_id_fkey",
  "d": "FOREIGN KEY (device_id) REFERENCES pdv_devices(id)"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_difference_check",
  "d": "CHECK (((difference IS NULL) OR (jsonb_typeof(difference) = 'object'::text)))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_expected_check",
  "d": "CHECK (((expected IS NULL) OR (jsonb_typeof(expected) = 'object'::text)))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_notes_check",
  "d": "CHECK (((notes IS NULL) OR (length(notes) <= 1000)))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_opening_float_check",
  "d": "CHECK (((opening_float >= (0)::numeric) AND (opening_float <= (100000)::numeric)))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_pkey",
  "d": "PRIMARY KEY (id)"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_status_check",
  "d": "CHECK ((status = ANY (ARRAY['OPEN'::text, 'CLOSED'::text, 'RECONCILED'::text])))"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_tenant_id_fkey",
  "d": "FOREIGN KEY (tenant_id) REFERENCES tenants(id)"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_tenant_id_id_key",
  "d": "UNIQUE (tenant_id, id)"
 },
 {
  "t": "pdv_cash_sessions",
  "n": "pdv_cash_sessions_tenant_id_register_id_fkey",
  "d": "FOREIGN KEY (tenant_id, register_id) REFERENCES pdv_registers(tenant_id, id)"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_amount_check",
  "d": "CHECK ((abs(amount) <= (1000000)::numeric))"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_check",
  "d": "CHECK (\nCASE kind\n    WHEN 'OPENING'::text THEN (amount >= (0)::numeric)\n    WHEN 'ADJUSTMENT'::text THEN (amount <> (0)::numeric)\n    ELSE (amount > (0)::numeric)\nEND)"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_kind_check",
  "d": "CHECK ((kind = ANY (ARRAY['OPENING'::text, 'SALE'::text, 'SUPPLY'::text, 'WITHDRAWAL'::text, 'REFUND'::text, 'ADJUSTMENT'::text])))"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_method_check",
  "d": "CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT'::text, 'DEBIT'::text, 'VOUCHER'::text, 'OTHER'::text])))"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_order_id_fkey",
  "d": "FOREIGN KEY (order_id) REFERENCES orders(id)"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_pkey",
  "d": "PRIMARY KEY (id)"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_reason_check",
  "d": "CHECK (((reason IS NULL) OR (length(reason) <= 300)))"
 },
 {
  "t": "pdv_cash_movements",
  "n": "pdv_cash_movements_tenant_id_session_id_fkey",
  "d": "FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id)"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_action_check",
  "d": "CHECK ((action = ANY (ARRAY['WITHDRAWAL'::text, 'CLOSE_DIFFERENCE'::text])))"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_approver_username_check",
  "d": "CHECK ((length(approver_username) <= 60))"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_check",
  "d": "CHECK ((((result = 'GRANTED'::text) = (token_hash IS NOT NULL)) AND ((result = 'GRANTED'::text) = (expires_at IS NOT NULL))))"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_check1",
  "d": "CHECK (((consumed_at IS NULL) = (consumed_ref IS NULL)))"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_pkey",
  "d": "PRIMARY KEY (id)"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_result_check",
  "d": "CHECK ((result = ANY (ARRAY['GRANTED'::text, 'DENIED'::text, 'BAD_CREDENTIALS'::text, 'LOCKED'::text, 'RATE_LIMITED'::text])))"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_tenant_id_fkey",
  "d": "FOREIGN KEY (tenant_id) REFERENCES tenants(id)"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_tenant_id_session_id_fkey",
  "d": "FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id)"
 },
 {
  "t": "pdv_approvals",
  "n": "pdv_approvals_token_hash_key",
  "d": "UNIQUE (token_hash)"
 }
]
*/

/* INDEXES
[
 "CREATE UNIQUE INDEX pdv_approvals_pkey ON public.pdv_approvals USING btree (id)",
 "CREATE UNIQUE INDEX pdv_approvals_token_hash_key ON public.pdv_approvals USING btree (token_hash)",
 "CREATE INDEX pdv_approvals_recent ON public.pdv_approvals USING btree (tenant_id, created_at DESC)",
 "CREATE INDEX pdv_approvals_session ON public.pdv_approvals USING btree (session_id)",
 "CREATE UNIQUE INDEX pdv_cash_client_key ON public.pdv_cash_movements USING btree (session_id, client_key) WHERE (client_key IS NOT NULL)",
 "CREATE UNIQUE INDEX pdv_cash_movements_pkey ON public.pdv_cash_movements USING btree (id)",
 "CREATE INDEX pdv_cash_movements_session_idx ON public.pdv_cash_movements USING btree (session_id, created_at)",
 "CREATE INDEX pdv_cash_movements_tenant_idx ON public.pdv_cash_movements USING btree (tenant_id, created_at DESC)",
 "CREATE UNIQUE INDEX pdv_cash_movements_one_opening ON public.pdv_cash_movements USING btree (session_id) WHERE (kind = 'OPENING'::text)",
 "CREATE UNIQUE INDEX pdv_cash_sessions_pkey ON public.pdv_cash_sessions USING btree (id)",
 "CREATE UNIQUE INDEX pdv_cash_sessions_tenant_id_id_key ON public.pdv_cash_sessions USING btree (tenant_id, id)",
 "CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions USING btree (tenant_id, operator_id) WHERE (status = 'OPEN'::text)",
 "CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions USING btree (register_id) WHERE (status = 'OPEN'::text)",
 "CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions USING btree (tenant_id, status, opened_at DESC)"
]
*/

/* supabase_realtime publication (schema public)
[
 "orders",
 "pickup_arrivals",
 "kitchen_order_signals",
 "owner_notifications",
 "order_messages",
 "order_driver_offers",
 "dining_tracking_revisions",
 "order_delivery_disputes"
]
*/

/* tenant_modules columns
[
 "tenant_id:uuid",
 "module_key:text",
 "enabled:boolean",
 "config:jsonb",
 "updated_by:uuid",
 "updated_at:timestamp with time zone"
]
*/

