-- PDV v2 E15 — definições vivas do STAGING (xpplivujnumamospioto) lidas em 2026-12-12 após E6+E9+E10+E16+E17.
-- Fonte da verdade para a E15. md5 = md5(replace(pg_get_functiondef, E'\r','')). prod_md5 = mesmo cálculo em PRODUÇÃO (qjmhlbipmwobnuctzpft, ainda sem E6..E17); "ausente" = criada por E6/E16/E17, chega em produção com essas migrações.
-- Publicação supabase_realtime (tabelas relevantes): [{"json_agg":["orders","pdv_cash_sessions","pdv_cash_movements"]}]

-- _pdv_cash_expected(uuid) md5_normalized=89ffdb7eb606a8b12ab62dcb3878a6d7 has_cr=false acl={postgres=X/postgres} prod_md5=ausente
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

-- _pdv_cash_session_json(uuid) md5_normalized=82be9ee5452f24994db6a280e7345201 has_cr=false acl={postgres=X/postgres} prod_md5=82be9ee5452f24994db6a280e7345201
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

-- _pdv_e17_card(pdv_cash_sessions) md5_normalized=6056f3255a353ae8d28da402bd086102 has_cr=false acl={postgres=X/postgres} prod_md5=ausente
CREATE OR REPLACE FUNCTION public._pdv_e17_card(s pdv_cash_sessions)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
SELECT public._pdv_cash_session_json(s.id)||jsonb_build_object(
 'expected',coalesce(s.expected,public._pdv_cash_expected(s.id)),
 'difference',s.difference,'delta',(SELECT sum(value::numeric) FROM jsonb_each(s.difference)),
 'sale_count',count(DISTINCT order_id) FILTER(WHERE kind='SALE'),
 'total',coalesce(sum(amount) FILTER(WHERE kind='SALE'),0),
 'withdrawal',coalesce(sum(amount) FILTER(WHERE kind='WITHDRAWAL'),0),
 'supply',coalesce(sum(amount) FILTER(WHERE kind='SUPPLY'),0),
 'methods',(SELECT jsonb_object_agg(method,total) FROM (
   SELECT method,sum(amount) total FROM public.pdv_cash_movements WHERE session_id=s.id AND kind='SALE' GROUP BY method) v),
 'approvals',(SELECT count(*) FROM public.pdv_approvals WHERE session_id=s.id),
 'last_sale',(SELECT to_jsonb(v) FROM (
   SELECT r.summary->>'order_number' number,min(m.created_at) at_time,sum(m.amount) amount
   FROM public.pdv_cash_movements m JOIN private.pdv_e6_receipts r USING(order_id)
   WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary ORDER BY 2 DESC,1 DESC LIMIT 1) v))
 FROM public.pdv_cash_movements WHERE session_id=s.id
$function$

;

-- confirm_order_payment(uuid,jsonb,uuid) md5_normalized=36eac3065293ae0e3f075c69bb56d39c has_cr=false acl={postgres=X/postgres,service_role=X/postgres} prod_md5=36eac3065293ae0e3f075c69bb56d39c
CREATE OR REPLACE FUNCTION public.confirm_order_payment(p_id uuid, p_confirmation jsonb, p_manual_user uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_payment public.order_payments%ROWTYPE; v_order public.orders%ROWTYPE; v_order_id uuid;
BEGIN
 SELECT order_id INTO v_order_id FROM public.order_payments WHERE id=p_id;
 SELECT * INTO v_order FROM public.orders WHERE id=v_order_id FOR UPDATE;
 SELECT * INTO v_payment FROM public.order_payments WHERE id=p_id FOR UPDATE;
 IF v_payment.id IS NULL OR v_payment.anonymized_at IS NOT NULL OR v_payment.order_id IS NULL THEN RAISE EXCEPTION 'Pagamento indisponível.'; END IF;
 IF p_manual_user IS NOT NULL AND NOT (public._store_user_permission(p_manual_user,v_payment.tenant_id,'manage_orders') OR public._store_user_permission(p_manual_user,v_payment.tenant_id,'manage_cashier')) THEN RAISE EXCEPTION 'FORBIDDEN: sem permissão para receber pagamentos.' USING ERRCODE='42501'; END IF;
 IF v_payment.status='paid' THEN RETURN; END IF;
 IF v_order.status='CANCELLED' OR v_order.payment_status IN ('PAID','REFUNDED') OR v_payment.amount<>v_order.total_amount
 THEN RAISE EXCEPTION 'Pedido não aceita confirmação.'; END IF;
 IF p_manual_user IS NOT NULL THEN
  IF v_payment.provider NOT IN ('manual_pix','infinitepay') OR v_payment.status<>'awaiting_confirmation' OR NOT EXISTS(
   SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id=tu.tenant_id
   WHERE tu.tenant_id=v_payment.tenant_id AND tu.user_id=p_manual_user AND tu.status='ACTIVE' AND tu.role_id IN ('OWNER','MANAGER','CASHIER') AND t.status='ACTIVE')
  THEN RAISE EXCEPTION 'Confirmação manual não permitida.' USING ERRCODE='42501'; END IF;
 ELSE
  IF v_payment.provider NOT IN ('mercadopago','pagbank') OR (p_confirmation->>'currency') IS DISTINCT FROM 'BRL'
   OR (p_confirmation->>'orderId') IS DISTINCT FROM v_payment.order_id::text
   OR (p_confirmation->>'amountCents')::numeric IS DISTINCT FROM (v_order.total_amount*100)
   OR coalesce((p_confirmation->>'paid')::boolean,false) IS NOT TRUE
   OR nullif(p_confirmation->>'providerPaymentId','') IS NULL
  THEN RAISE EXCEPTION 'Confirmação do provedor inválida.'; END IF;
 END IF;
 UPDATE public.order_payments SET status='paid',paid_at=now(),raw_status=CASE WHEN p_manual_user IS NOT NULL THEN 'manual_confirmed' ELSE left(p_confirmation->>'rawStatus',80) END,
  provider_payment_id=coalesce(p_confirmation->>'providerPaymentId',provider_payment_id) WHERE id=p_id;
 UPDATE public.orders SET payment_status='PAID',awaiting_online_payment=false,updated_at=now() WHERE id=v_payment.order_id;
 PERFORM public.log_audit_event('ONLINE_PAYMENT_CONFIRMED','orders',
  CASE WHEN p_manual_user IS NULL THEN 'Confirmação consultada no provedor' ELSE 'Confirmação manual pela equipe autorizada' END,
  v_payment.order_id::text,'PENDING','PAID',v_payment.tenant_id);
END; $function$

;

-- manual_order_payment_brcode(uuid) md5_normalized=ba225d39a4b8f6b081a83ab186b0d489 has_cr=false acl={postgres=X/postgres,service_role=X/postgres} prod_md5=ba225d39a4b8f6b081a83ab186b0d489
CREATE OR REPLACE FUNCTION public.manual_order_payment_brcode(p_order uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_code text;
BEGIN
 SELECT public._pix_brcode(s.pix_key,s.pix_merchant_name,s.pix_merchant_city,o.total_amount,
  upper(left(replace(o.id::text,'-',''),25))) INTO v_code FROM public.orders o
 JOIN public.tenant_payment_settings s ON s.tenant_id=o.tenant_id AND s.pix_enabled WHERE o.id=p_order;
 IF v_code IS NULL THEN RAISE EXCEPTION 'Configure a chave PIX da loja.'; END IF;
 RETURN v_code;
END; $function$

;

-- pdv_cash_movement(text,text,numeric,text,text,uuid,text) md5_normalized=ad15e3bdbd9242e8bdd86090fdb96dc2 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5=ausente
CREATE OR REPLACE FUNCTION public.pdv_cash_movement(p_device_token text, p_kind text, p_amount numeric, p_reason_code text, p_reason_text text, p_client_key uuid, p_approval_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_cash_movement');
 m public.pdv_cash_movements;
 label text;
 detail text:=nullif(btrim(p_reason_text),'');
 replay boolean;
 manager uuid;
 mid uuid:=gen_random_uuid();
BEGIN
 IF p_client_key IS NULL OR p_amount IS NULL OR p_amount NOT BETWEEN .01 AND 100000 OR round(p_amount,2)<>p_amount
 THEN RAISE EXCEPTION 'INVALID_AMOUNT: confira o valor e a chave.'; END IF;
 label:=CASE
 WHEN p_kind IN ('SUPPLY','WITHDRAWAL') AND p_reason_code='OUTRO' AND length(detail)>=3 THEN 'Outro'
 WHEN p_kind='SUPPLY' AND p_reason_code='REFORCO_TROCO' THEN 'Reforço de troco'
 WHEN p_kind='WITHDRAWAL' THEN CASE p_reason_code WHEN 'COFRE' THEN 'Cofre' WHEN 'DEPOSITO_BANCO' THEN 'Depósito bancário'
 WHEN 'PAGAMENTO_FORNECEDOR' THEN 'Pagamento de fornecedor' WHEN 'TROCO_OUTRO_CAIXA' THEN 'Troco para outro caixa' END END;
 IF label IS NULL OR length(concat_ws(': ',label,detail))>300 THEN RAISE EXCEPTION 'INVALID_REASON: confira o motivo.'; END IF;
 label:=concat_ws(': ',label,detail);
 SELECT * INTO m FROM public.pdv_cash_movements WHERE session_id=s.id AND client_key=p_client_key;
 replay:=FOUND;
 IF replay THEN
   IF (m.kind,m.amount,m.reason) IS DISTINCT FROM (p_kind,p_amount,label)
   THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave usada em outro movimento.'; END IF;
 ELSE
   IF p_kind='WITHDRAWAL' THEN
     IF p_amount>(public._pdv_cash_expected(s.id)->>'CASH')::numeric THEN RAISE EXCEPTION 'WITHDRAWAL_EXCEEDS_CASH: dinheiro insuficiente para sangria.'; END IF;
     IF p_amount>(public._pdv_cash_settings(s.tenant_id)->>'pdv_withdrawal_limit')::numeric THEN
       manager:=public._pdv_consume(s.id,p_kind,p_amount,p_approval_token,mid);
     END IF;
   END IF;
   INSERT INTO public.pdv_cash_movements(id,tenant_id,session_id,kind,amount,reason,created_by,approved_by,client_key)
   VALUES(mid,s.tenant_id,s.id,p_kind,p_amount,label,s.operator_id,manager,p_client_key) RETURNING * INTO m;
 END IF;
 RETURN jsonb_build_object('id',m.id,'kind',m.kind,'amount',m.amount,'reason',m.reason,'created_at',m.created_at,
 'operator',public._pdv_operator_name(s.tenant_id,m.created_by),'approved_by',m.approved_by,
 'approver',CASE WHEN m.approved_by IS NOT NULL THEN public._pdv_operator_name(s.tenant_id,m.approved_by) END,'replayed',replay);
END $function$

;

-- pdv_cash_session_detail(uuid,uuid) md5_normalized=1b7df26f4b29336218e679be43faeef7 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5=ausente
CREATE OR REPLACE FUNCTION public.pdv_cash_session_detail(p_tenant uuid, p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE s public.pdv_cash_sessions;
BEGIN
 PERFORM public._pdv_e17_require(p_tenant,'pdv_view_other_registers');
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND id=p_session;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: Caixa indisponível.'; END IF;
 RETURN public._pdv_e17_card(s)||jsonb_build_object('counted',s.counted,'notes',s.notes,
 'reconcile_note',s.reconcile_note,'reconciled_at',s.reconciled_at,
 'reconciler',CASE WHEN s.reconciled_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,s.reconciled_by) END,
 'events',coalesce((SELECT jsonb_agg(event ORDER BY moment DESC) FROM (
 SELECT min(m.created_at) moment,jsonb_build_object('kind','SALE','number',r.summary->>'order_number',
 'at_time',min(m.created_at),'amount',sum(m.amount),'methods',string_agg(DISTINCT m.method,',')) event
 FROM public.pdv_cash_movements m JOIN private.pdv_e6_receipts r USING(order_id)
 WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',kind,'at_time',created_at,'reason',reason,'amount',amount,
 'actor',public._pdv_operator_name(p_tenant,created_by),
 'approver',CASE WHEN approved_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,approved_by) END)
 FROM public.pdv_cash_movements WHERE session_id=s.id AND kind<>'SALE'
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',action,'result',result,'amount',amount,'at_time',created_at,
 'approver',CASE WHEN approver_id IS NOT NULL THEN public._pdv_operator_name(p_tenant,approver_id) END)
 FROM public.pdv_approvals WHERE session_id=s.id) timeline),'[]'));
END
$function$

;

-- pdv_close_cash_session(text,jsonb,text,text) md5_normalized=5e7b97edf5148713bbd99e3cb9a3b0d4 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5=ausente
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

-- pdv_my_cash_summary(text) md5_normalized=7841fafca082b5d9840678517c28aa55 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5=ausente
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

-- pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text) md5_normalized=2ad622d8e99c97c013b66456b480ae55 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5=ausente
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

-- reserve_order_payment(uuid,uuid,text,text) md5_normalized=a233da7671d22d1ab52cab981cd68131 has_cr=false acl={postgres=X/postgres,service_role=X/postgres} prod_md5=a233da7671d22d1ab52cab981cd68131
CREATE OR REPLACE FUNCTION public.reserve_order_payment(p_order uuid, p_user uuid, p_provider text, p_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_order public.orders%ROWTYPE; v_payment public.order_payments%ROWTYPE;
BEGIN
 SELECT * INTO v_order FROM public.orders WHERE id=p_order FOR UPDATE;
 IF NOT FOUND OR NOT (EXISTS(SELECT 1 FROM public.customers c WHERE c.id=v_order.customer_id AND c.tenant_id=v_order.tenant_id AND c.user_id=p_user)
  OR (public._store_user_permission(p_user,v_order.tenant_id,'manage_orders') OR public._store_user_permission(p_user,v_order.tenant_id,'manage_cashier')))
 THEN RAISE EXCEPTION 'Pedido indisponível.' USING ERRCODE='42501'; END IF;
 IF v_order.status='CANCELLED' OR v_order.payment_status IN ('PAID','REFUNDED') THEN RAISE EXCEPTION 'Pedido não aceita pagamento.'; END IF;
 -- Old customers are gated even when replaying an existing reservation. PDV/salon stays unchanged.
 IF v_order.origin<>'pos' AND v_order.fulfillment_type<>'DINE_IN' THEN
   UPDATE public.orders SET awaiting_online_payment=true WHERE id=p_order;
 END IF;
 SELECT * INTO v_payment FROM public.order_payments WHERE order_id=p_order;
 IF FOUND THEN
  IF v_payment.provider<>p_provider OR v_payment.method<>p_method THEN RAISE EXCEPTION 'Este pedido já tem um pagamento em andamento.'; END IF;
  IF v_payment.status <> 'creating' OR v_payment.lease_until > now() THEN
   RETURN jsonb_build_object('payment',to_jsonb(v_payment),'claimed',false);
  END IF;
  -- InfinitePay does not document an idempotency key: never silently create a second link.
  IF p_provider='infinitepay' THEN RAISE EXCEPTION 'Confira o pagamento com a loja antes de tentar novamente.'; END IF;
  UPDATE public.order_payments SET lease_until=now()+interval '45 seconds' WHERE id=v_payment.id RETURNING * INTO v_payment;
  RETURN jsonb_build_object('payment',to_jsonb(v_payment),'claimed',true);
 END IF;
 PERFORM 1 FROM public.tenants t WHERE t.id=v_order.tenant_id FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM public.tenants t WHERE t.id=v_order.tenant_id AND t.status='ACTIVE') OR NOT EXISTS(
   SELECT 1 FROM public.store_payment_accounts a WHERE a.tenant_id=v_order.tenant_id AND a.provider=p_provider AND a.status='connected'
    AND CASE WHEN p_method='pix' THEN a.accepts_pix WHEN p_method='card' THEN a.accepts_card ELSE false END)
 THEN RAISE EXCEPTION 'Forma de pagamento indisponível.'; END IF;
 IF (p_method='pix' AND v_order.payment_method<>'PIX') OR (p_method='card' AND v_order.payment_method<>'CREDIT_CARD')
 THEN RAISE EXCEPTION 'Forma de pagamento incompatível com o pedido.'; END IF;
 INSERT INTO public.order_payments(order_id,tenant_id,provider,method,amount,lease_until)
  VALUES(p_order,v_order.tenant_id,p_provider,p_method,v_order.total_amount,now()+interval '45 seconds') RETURNING * INTO v_payment;
 UPDATE public.orders SET payment_status='PENDING',updated_at=now() WHERE id=p_order AND payment_status='PAYMENT_ON_DELIVERY';
 RETURN jsonb_build_object('payment',to_jsonb(v_payment),'claimed',true);
END; $function$

;

-- save_order_charge(uuid,jsonb) md5_normalized=e0d22cdb5a219ee00066a7dc0d4e3330 has_cr=false acl={postgres=X/postgres,service_role=X/postgres} prod_md5=e0d22cdb5a219ee00066a7dc0d4e3330
CREATE OR REPLACE FUNCTION public.save_order_charge(p_id uuid, p_charge jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 UPDATE public.order_payments SET provider_payment_id=p_charge->>'providerPaymentId',brcode=p_charge->>'brcode',
  checkout_url=p_charge->>'checkoutUrl',expires_at=(p_charge->>'expiresAt')::timestamptz,
  status=CASE WHEN (p_charge->>'manualConfirmation')::boolean THEN 'awaiting_confirmation' ELSE 'pending' END,
  lease_until=NULL WHERE id=p_id AND status='creating';
END; $function$

;

-- TABLE public.order_payments acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
-- colunas:
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--  order_id uuid,
--  tenant_id uuid,
--  provider text NOT NULL,
--  provider_payment_id text,
--  method text NOT NULL,
--  amount numeric(12,2) NOT NULL,
--  status text NOT NULL DEFAULT 'creating'::text,
--  raw_status text,
--  paid_at timestamp with time zone,
--  application_fee numeric(12,2),
--  brcode text,
--  checkout_url text,
--  expires_at timestamp with time zone,
--  lease_until timestamp with time zone,
--  created_at timestamp with time zone NOT NULL DEFAULT now(),
--  retain_until timestamp with time zone NOT NULL DEFAULT (now() + '5 years'::interval),
--  anonymized_at timestamp with time zone
-- constraints:
--   order_payments_amount_check CHECK ((amount > (0)::numeric))
--   order_payments_application_fee_check CHECK (((application_fee IS NULL) OR (application_fee = (0)::numeric)))
--   order_payments_check CHECK (((provider <> 'manual_pix'::text) OR (method = 'pix'::text)))
--   order_payments_method_check CHECK ((method = ANY (ARRAY['pix'::text, 'card'::text])))
--   order_payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL
--   order_payments_order_id_key UNIQUE (order_id)
--   order_payments_pkey PRIMARY KEY (id)
--   order_payments_provider_check CHECK ((provider = ANY (ARRAY['mercadopago'::text, 'pagbank'::text, 'infinitepay'::text, 'manual_pix'::text])))
--   order_payments_provider_provider_payment_id_key UNIQUE (provider, provider_payment_id)
--   order_payments_status_check CHECK ((status = ANY (ARRAY['creating'::text, 'pending'::text, 'awaiting_confirmation'::text, 'paid'::text, 'failed'::text, 'expired'::text])))
--   order_payments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE SET NULL
-- triggers:
--   CREATE TRIGGER payment_privacy_guard BEFORE INSERT OR UPDATE ON public.order_payments FOR EACH ROW EXECUTE FUNCTION _payment_privacy_guard()
-- policies:
--   online_payment_gate SELECT (EXISTS ( SELECT 1
--      FROM orders o
--     WHERE (o.id = order_payments.order_id))) / 
--   order_payments_staff SELECT has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text, 'CASHIER'::text]) / 

-- TABLE public.pdv_cash_movements acl={postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=ar/postgres}
-- colunas:
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--  tenant_id uuid NOT NULL,
--  session_id uuid NOT NULL,
--  kind text NOT NULL,
--  method text NOT NULL DEFAULT 'CASH'::text,
--  amount numeric(12,2) NOT NULL,
--  reason text,
--  order_id uuid,
--  return_id uuid,
--  created_by uuid NOT NULL,
--  approved_by uuid,
--  created_at timestamp with time zone NOT NULL DEFAULT now(),
--  client_key uuid
-- constraints:
--   pdv_cash_movements_amount_check CHECK ((abs(amount) <= (1000000)::numeric))
--   pdv_cash_movements_check CHECK (
--   CASE kind
--       WHEN 'OPENING'::text THEN (amount >= (0)::numeric)
--       WHEN 'ADJUSTMENT'::text THEN (amount <> (0)::numeric)
--       ELSE (amount > (0)::numeric)
--   END)
--   pdv_cash_movements_kind_check CHECK ((kind = ANY (ARRAY['OPENING'::text, 'SALE'::text, 'SUPPLY'::text, 'WITHDRAWAL'::text, 'REFUND'::text, 'ADJUSTMENT'::text])))
--   pdv_cash_movements_method_check CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT'::text, 'DEBIT'::text, 'VOUCHER'::text, 'OTHER'::text])))
--   pdv_cash_movements_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id)
--   pdv_cash_movements_pkey PRIMARY KEY (id)
--   pdv_cash_movements_reason_check CHECK (((reason IS NULL) OR (length(reason) <= 300)))
--   pdv_cash_movements_tenant_id_session_id_fkey FOREIGN KEY (tenant_id, session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
-- triggers:
--   CREATE TRIGGER pdv_cash_movements_no_truncate BEFORE TRUNCATE ON public.pdv_cash_movements FOR EACH STATEMENT EXECUTE FUNCTION _pdv_cash_movements_immutable()
--   CREATE TRIGGER pdv_cash_movements_no_update BEFORE DELETE OR UPDATE ON public.pdv_cash_movements FOR EACH ROW EXECUTE FUNCTION _pdv_cash_movements_immutable()
-- policies:
--   pdv_cash_movements_read SELECT ((pdv_cash_access(tenant_id) ->> 'view'::text))::boolean / 

-- TABLE public.pdv_sale_payments acl={postgres=arwdDxtm/postgres,authenticated=r/postgres}
-- colunas:
--   id uuid NOT NULL DEFAULT gen_random_uuid(),
--  tenant_id uuid NOT NULL,
--  order_id uuid NOT NULL,
--  cash_session_id uuid NOT NULL,
--  method text NOT NULL,
--  amount numeric(12,2) NOT NULL,
--  received_amount numeric(12,2),
--  change_amount numeric(12,2) NOT NULL DEFAULT 0,
--  reference text,
--  created_by uuid NOT NULL,
--  created_at timestamp with time zone NOT NULL DEFAULT now()
-- constraints:
--   pdv_sale_payments_amount_check CHECK (((amount > (0)::numeric) AND (amount < 'Infinity'::numeric)))
--   pdv_sale_payments_cash_session_id_fkey FOREIGN KEY (cash_session_id) REFERENCES pdv_cash_sessions(id)
--   pdv_sale_payments_change_amount_check CHECK (((change_amount >= (0)::numeric) AND (change_amount < 'Infinity'::numeric)))
--   pdv_sale_payments_check CHECK (((method = 'CASH'::text) OR ((received_amount IS NULL) AND (change_amount = (0)::numeric))))
--   pdv_sale_payments_check1 CHECK (
--   CASE
--       WHEN (received_amount IS NULL) THEN (change_amount = (0)::numeric)
--       ELSE (received_amount = (amount + change_amount))
--   END)
--   pdv_sale_payments_method_check CHECK ((method = ANY (ARRAY['CASH'::text, 'PIX'::text, 'CREDIT_CARD'::text, 'DEBIT_CARD'::text, 'OTHER'::text])))
--   pdv_sale_payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id)
--   pdv_sale_payments_pkey PRIMARY KEY (id)
--   pdv_sale_payments_reference_check CHECK ((length(reference) <= 120))
--   pdv_sale_payments_tenant_id_cash_session_id_fkey FOREIGN KEY (tenant_id, cash_session_id) REFERENCES pdv_cash_sessions(tenant_id, id)
-- triggers:
--   CREATE TRIGGER pdv_sale_payments_immutable BEFORE DELETE OR UPDATE ON public.pdv_sale_payments FOR EACH ROW EXECUTE FUNCTION _pdv_sale_payments_immutable()
-- policies:
--   pdv_sale_payments_read SELECT (EXISTS ( SELECT
--      FROM pdv_cash_sessions s
--     WHERE ((s.id = pdv_sale_payments.cash_session_id) AND (s.tenant_id = pdv_sale_payments.tenant_id)))) / 

-- TABLE public.store_payment_accounts acl={postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,authenticated=r/postgres}
-- colunas:
--   tenant_id uuid NOT NULL,
--  provider text NOT NULL,
--  status text NOT NULL DEFAULT 'disconnected'::text,
--  account_label text NOT NULL DEFAULT ''::text,
--  is_primary boolean NOT NULL DEFAULT false,
--  accepts_pix boolean NOT NULL DEFAULT true,
--  accepts_card boolean NOT NULL DEFAULT false,
--  connected_at timestamp with time zone,
--  connection_version bigint NOT NULL DEFAULT 0
-- constraints:
--   store_payment_accounts_account_label_check CHECK ((char_length(account_label) <= 80))
--   store_payment_accounts_check CHECK (((provider <> 'manual_pix'::text) OR (NOT accepts_card)))
--   store_payment_accounts_check1 CHECK (((NOT is_primary) OR (status = 'connected'::text)))
--   store_payment_accounts_pkey PRIMARY KEY (tenant_id, provider)
--   store_payment_accounts_provider_check CHECK ((provider = ANY (ARRAY['mercadopago'::text, 'pagbank'::text, 'infinitepay'::text, 'manual_pix'::text])))
--   store_payment_accounts_status_check CHECK ((status = ANY (ARRAY['connected'::text, 'disconnected'::text, 'error'::text])))
--   store_payment_accounts_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
-- triggers:
--   CREATE TRIGGER payment_disconnect_guard BEFORE UPDATE OF status ON public.store_payment_accounts FOR EACH ROW EXECUTE FUNCTION _payment_disconnect_guard()
-- policies:
--   entrega1_payment_accounts_owner ALL has_store_permission(tenant_id, 'view_finances'::text) / has_store_permission(tenant_id, 'view_finances'::text)
--   payment_accounts_staff SELECT has_tenant_scoped_role(tenant_id, ARRAY['OWNER'::text, 'MANAGER'::text]) / 

-- TABLE public.tenant_payment_settings acl={postgres=arwdDxtm/postgres,service_role=Dxtm/postgres,authenticated=r/postgres}
-- colunas:
--   tenant_id uuid NOT NULL,
--  pix_enabled boolean NOT NULL DEFAULT false,
--  pix_key_type character varying(8),
--  pix_key character varying(128),
--  pix_merchant_name character varying(25),
--  pix_merchant_city character varying(15),
--  updated_by uuid,
--  created_at timestamp with time zone NOT NULL DEFAULT now(),
--  updated_at timestamp with time zone NOT NULL DEFAULT now()
-- constraints:
--   tenant_payment_settings_enabled_complete CHECK (((NOT pix_enabled) OR ((pix_key IS NOT NULL) AND (pix_key_type IS NOT NULL) AND (pix_merchant_name IS NOT NULL) AND (pix_merchant_city IS NOT NULL))))
--   tenant_payment_settings_pix_key_type_check CHECK (((pix_key_type)::text = ANY ((ARRAY['CPF'::character varying, 'CNPJ'::character varying, 'EMAIL'::character varying, 'PHONE'::character varying, 'EVP'::character varying])::text[])))
--   tenant_payment_settings_pkey PRIMARY KEY (tenant_id)
--   tenant_payment_settings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   tenant_payment_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
-- triggers:
--   CREATE TRIGGER trg_tenant_payment_settings_updated_at BEFORE UPDATE ON public.tenant_payment_settings FOR EACH ROW EXECUTE FUNCTION set_updated_at()
-- policies:
--   entrega1_payment_settings_owner ALL has_store_permission(tenant_id, 'view_finances'::text) / has_store_permission(tenant_id, 'view_finances'::text)
--   tenant_payment_settings_owner_manager_select SELECT is_tenant_owner_or_manager(tenant_id) / 


-- ============================================================================
-- ANEXO E15 — GATILHOS VIVOS DE CANCELAMENTO DE PEDIDO E FUNÇÕES RELACIONADAS
-- Lido em 2026-12-13 (somente leitura) no STAGING xpplivujnumamospioto (após E6+E9+E10+E16+E17)
-- e comparado com PRODUÇÃO qjmhlbipmwobnuctzpft (ainda sem E6..E17).
-- md5_normalized = md5(replace(pg_get_functiondef(oid), E'\r','')); md5_raw = md5(pg_get_functiondef(oid));
-- has_cr = a definição contém CR (final de linha Windows). Várias funções em PRODUÇÃO têm CRLF:
-- qualquer patch guardado deve comparar o md5 NORMALIZADO e guardar o texto original exato (com \r).
-- tgenabled: O = habilitado (origem). Gatilhos internos (FK/RI) foram omitidos.
-- ============================================================================

-- ---------- A. RESUMO: o que acontece quando um pedido vira CANCELLED (leia antes de desenhar pdv_cancel_pix_sale) ----------
-- A venda PDV (pos_sale_v3, já neste arquivo) nasce com status='DELIVERED', origin='pos'.
--   * Estoque é baixado na criação das linhas por _insert_order_lines -> _carousel_insert_base (inventory_movements type 'VENDA',
--     reference_id = order id) e componentes de kit em carousel_kit_order_consumptions.
--   * Cupom é consumido por _coupon_consume (coupon_redemptions status 'APPLIED', UNIQUE(order_id)).
--   * Cliente: pos_sale_v3 soma customers.total_orders + 1 e ltv_amount + total quando p_customer_id não é nulo.
-- Ao mudar orders.status para 'CANCELLED' (UPDATE), os gatilhos fazem SOZINHOS:
--   1. trg_orders_promo_lifecycle -> _orders_promo_lifecycle: se o pedido deixa de ser válido (status='CANCELLED' OU payment_status='REFUNDED'),
--      chama _coupon_reverse_for_order(id,'ORDER_CANCELLED'|'ORDER_REFUNDED') (idempotente: só age em resgate 'APPLIED') e _promo_counter_adjust(id,-1).
--      Tentar voltar de cancelado/estornado para válido -> ORDER_REOPEN_FORBIDDEN.
--   2. carousel_cancel_components -> _carousel_cancel_components: devolve componentes de kit via _carousel_restock_components (idempotente por restored_at).
--   3. stock_order_reservation_lifecycle -> _stock_order_reservation_lifecycle: só libera stock_reservations ACTIVE. Venda PDV nasce DELIVERED,
--      e _stock_reserve_legacy_sale ignora pedidos DELIVERED/CANCELLED, então normalmente NÃO há reserva ACTIVE para venda PDV.
--   4. trg_orders_protect_columns -> _orders_protect_columns: CANCELLED é terminal (ORDER_CANCELLED_IS_FINAL); REFUNDED é terminal.
--   5. Demais gatilhos de status (auditoria, cozinha, entregador, salão, upsell, TV etc.) não mexem em estoque/cupom/cliente.
-- A DEVOLUÇÃO DO ESTOQUE BASE NÃO É GATILHO: _restock_order_items(order, actor) é chamado EXPLICITAMENTE por
--   update_order_status (cancelamento pela loja) e expire_unpaid_online_orders. Ele chama _carousel_restock_base (grava 'ESTORNO';
--   idempotente: se já existe 'ESTORNO' com reference_id = pedido, retorna 0) e _carousel_restock_components.
--   => Se a E15 só fizer UPDATE orders SET status='CANCELLED' numa venda PDV, o cupom é estornado pelo gatilho, os componentes de kit voltam,
--      mas o ESTOQUE BASE NÃO VOLTA. Para devolver, chame public._restock_order_items(p_order, ator) UMA vez (ela é idempotente pelo marcador ESTORNO).
--   => Não grave 'ESTORNO' manualmente antes: isso faria _restock_order_items não devolver nada depois.
-- TOTAL DO CLIENTE: nenhuma função viva (staging ou produção) DIMINUI customers.total_orders ou ltv_amount no cancelamento.
--   Não há gatilho em customers ligado a status de pedido. Se a E15 quiser estornar total_orders/ltv_amount de venda PIX cancelada,
--   isso é lógica NOVA da própria E15 (com guarda de idempotência própria, ex.: só na transição para CANCELLED feita pela RPC,
--   set_config('app.internal_customer_update','true',true) como faz pos_sale_v3, e nunca abaixo de zero). Não duplique estorno de cupom.
-- payment_status='REFUNDED' (update_order_payment_status) também dispara trg_orders_promo_lifecycle (estorno de cupom/promo), mas NÃO devolve estoque.
-- coupon_redemptions e stock_reservations não têm gatilhos próprios (só os internos de FK).

-- ---------- B. GATILHOS (não internos) por tabela ----------
--
-- TABLE public.orders: 36 gatilho(s) não interno(s) no staging
-- [aa_online_payment_transition_guard] enabled=O (habilitado) função=_online_payment_transition_guard() | IGUAL em produção
CREATE TRIGGER aa_online_payment_transition_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('status');
-- [ab_online_payment_flag_guard] enabled=O (habilitado) função=_online_payment_transition_guard() | IGUAL em produção
CREATE TRIGGER ab_online_payment_flag_guard BEFORE UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _online_payment_transition_guard('payment');
-- [carousel_cancel_components] enabled=O (habilitado) função=_carousel_cancel_components() | IGUAL em produção
CREATE TRIGGER carousel_cancel_components AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _carousel_cancel_components();
-- [delivery_order_tracking] enabled=O (habilitado) função=_delivery_dispute_tracking_signal() | IGUAL em produção
CREATE TRIGGER delivery_order_tracking AFTER UPDATE OF status, delivered_at ON public.orders FOR EACH ROW EXECUTE FUNCTION _delivery_dispute_tracking_signal();
-- [garcom_v3_order_total_guard] enabled=O (habilitado) função=_garcom_v3_order_total_guard() | IGUAL em produção
CREATE TRIGGER garcom_v3_order_total_guard BEFORE INSERT OR UPDATE OF tenant_id, tab_id, fulfillment_type, subtotal, status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_order_total_guard();
-- [garcom_v3_order_tracking] enabled=O (habilitado) função=_garcom_v3_tracking_signal() | IGUAL em produção
CREATE TRIGGER garcom_v3_order_tracking AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _garcom_v3_tracking_signal();
-- [guard_online_payment_status] enabled=O (habilitado) função=guard_online_payment_status() | IGUAL em produção
CREATE TRIGGER guard_online_payment_status BEFORE UPDATE OF payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_online_payment_status();
-- [legal_customer_checkout] enabled=O (habilitado) função=_legal_business_gate() | IGUAL em produção
CREATE TRIGGER legal_customer_checkout BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _legal_business_gate();
-- [online_payment_received_kitchen] enabled=O (habilitado) função=_orders_kitchen_signal() | IGUAL em produção
CREATE TRIGGER online_payment_received_kitchen AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _orders_kitchen_signal();
-- [online_payment_received_notify] enabled=O (habilitado) função=_pr_b_notify() | IGUAL em produção
CREATE TRIGGER online_payment_received_notify AFTER UPDATE OF awaiting_online_payment, payment_status ON public.orders FOR EACH ROW WHEN ((old.awaiting_online_payment AND (NOT new.awaiting_online_payment))) EXECUTE FUNCTION _pr_b_notify();
-- [orders_cancel_driver_offers] enabled=O (habilitado) função=_orders_cancel_driver_offers() | IGUAL em produção
CREATE TRIGGER orders_cancel_driver_offers AFTER UPDATE OF status, driver_id, awaiting_online_payment ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_cancel_driver_offers();
-- [orders_dine_in_guard] enabled=O (habilitado) função=_orders_dine_in_guard() | IGUAL em produção
CREATE TRIGGER orders_dine_in_guard BEFORE INSERT ON public.orders FOR EACH ROW WHEN ((((new.fulfillment_type)::text = 'DINE_IN'::text) AND (new.tab_id IS NOT NULL))) EXECUTE FUNCTION _orders_dine_in_guard();
-- [orders_module_enabled_guard] enabled=O (habilitado) função=guard_order_module_enabled() | IGUAL em produção
CREATE TRIGGER orders_module_enabled_guard BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_order_module_enabled();
-- [orders_release_driver] enabled=O (habilitado) função=_orders_release_driver() | IGUAL em produção
CREATE TRIGGER orders_release_driver AFTER UPDATE OF status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_release_driver();
-- [orders_set_waiter] enabled=O (habilitado) função=_orders_set_waiter() | IGUAL em produção
CREATE TRIGGER orders_set_waiter BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_set_waiter();
-- [pr_b_orders_notify] enabled=O (habilitado) função=_pr_b_notify() | IGUAL em produção
CREATE TRIGGER pr_b_orders_notify AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _pr_b_notify();
-- [salon_delivery_code_order_guard] enabled=O (habilitado) função=_salon_delivery_code_order_guard() | IGUAL em produção
CREATE TRIGGER salon_delivery_code_order_guard BEFORE UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_delivery_code_order_guard();
-- [salon_order_create_delivery_code] enabled=O (habilitado) função=_salon_order_create_delivery_code() | IGUAL em produção
CREATE TRIGGER salon_order_create_delivery_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_create_delivery_code();
-- [salon_order_pickup_call] enabled=O (habilitado) função=_salon_order_pickup_call() | IGUAL em produção
CREATE TRIGGER salon_order_pickup_call AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_order_pickup_call();
-- [salon_order_seat] enabled=O (habilitado) função=_salon_record_seat() | IGUAL em produção
CREATE TRIGGER salon_order_seat AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _salon_record_seat();
-- [stock_order_reservation_lifecycle] enabled=O (habilitado) função=_stock_order_reservation_lifecycle() | IGUAL em produção
CREATE TRIGGER stock_order_reservation_lifecycle AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _stock_order_reservation_lifecycle();
-- [trg_orders_a_fee_split] enabled=O (habilitado) função=_orders_fee_split() | IGUAL em produção
CREATE TRIGGER trg_orders_a_fee_split BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_fee_split();
-- [trg_orders_audit_changes] enabled=O (habilitado) função=_orders_audit_changes() | IGUAL em produção
CREATE TRIGGER trg_orders_audit_changes AFTER UPDATE OF status, payment_status, driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_audit_changes();
-- [trg_orders_before_delete_guard] enabled=O (habilitado) função=_orders_before_delete_guard() | IGUAL em produção
CREATE TRIGGER trg_orders_before_delete_guard BEFORE DELETE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_before_delete_guard();
-- [trg_orders_block_anonymous] enabled=O (habilitado) função=_block_anonymous_writes() | IGUAL em produção
CREATE TRIGGER trg_orders_block_anonymous BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes();
-- [trg_orders_create_handoff_code] enabled=O (habilitado) função=_orders_create_handoff_code() | IGUAL em produção
CREATE TRIGGER trg_orders_create_handoff_code AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_create_handoff_code();
-- [trg_orders_kitchen_signal] enabled=O (habilitado) função=_orders_kitchen_signal() | IGUAL em produção
CREATE TRIGGER trg_orders_kitchen_signal AFTER INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_kitchen_signal();
-- [trg_orders_pickup_arrival_ins] enabled=O (habilitado) função=_orders_pickup_arrival_sync() | IGUAL em produção
CREATE TRIGGER trg_orders_pickup_arrival_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync();
-- [trg_orders_pickup_arrival_upd] enabled=O (habilitado) função=_orders_pickup_arrival_sync() | IGUAL em produção
CREATE TRIGGER trg_orders_pickup_arrival_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_pickup_arrival_sync();
-- [trg_orders_promo_lifecycle] enabled=O (habilitado) função=_orders_promo_lifecycle() | IGUAL em produção
CREATE TRIGGER trg_orders_promo_lifecycle AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN ((((old.status)::text IS DISTINCT FROM (new.status)::text) OR ((old.payment_status)::text IS DISTINCT FROM (new.payment_status)::text))) EXECUTE FUNCTION _orders_promo_lifecycle();
-- [trg_orders_protect_columns] enabled=O (habilitado) função=_orders_protect_columns() | IGUAL em produção
CREATE TRIGGER trg_orders_protect_columns BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_protect_columns();
-- [trg_orders_total_consistency] enabled=O (habilitado) função=_orders_total_consistency_check() | IGUAL em produção
CREATE TRIGGER trg_orders_total_consistency BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION _orders_total_consistency_check();
-- [trg_totem_arrival_payment_approved] enabled=O (habilitado) função=_orders_pickup_arrival_sync() | IGUAL em produção
CREATE TRIGGER trg_totem_arrival_payment_approved AFTER UPDATE OF payment_status ON public.orders FOR EACH ROW WHEN (((new.totem_device_id IS NOT NULL) AND ((new.payment_status)::text = 'PAID'::text))) EXECUTE FUNCTION _orders_pickup_arrival_sync();
-- [tv_refresh_orders] enabled=O (habilitado) função=_tv_notify_refresh() | IGUAL em produção
CREATE TRIGGER tv_refresh_orders AFTER UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION _tv_notify_refresh();
-- [upsell_order_changed] enabled=O (habilitado) função=_upsell_order_changed() | IGUAL em produção
CREATE TRIGGER upsell_order_changed AFTER INSERT OR UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _upsell_order_changed();
-- [zz_totem_payment_transition_guard] enabled=O (habilitado) função=_totem_payment_transition_guard() | IGUAL em produção
CREATE TRIGGER zz_totem_payment_transition_guard BEFORE UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION _totem_payment_transition_guard();
--
-- TABLE public.order_items: 5 gatilho(s) não interno(s) no staging
-- [carousel_order_guard] enabled=O (habilitado) função=_carousel_order_guard() | IGUAL em produção
CREATE TRIGGER carousel_order_guard BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _carousel_order_guard();
-- [order_item_dine_in_station] enabled=O (habilitado) função=_dine_in_station_before_order_item() | IGUAL em produção
CREATE TRIGGER order_item_dine_in_station BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _dine_in_station_before_order_item();
-- [order_item_product_options_snapshot] enabled=O (habilitado) função=_product_option_snapshot_after_order_item() | IGUAL em produção
CREATE TRIGGER order_item_product_options_snapshot AFTER INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION _product_option_snapshot_after_order_item();
-- [pdv_sale_cost] enabled=O (habilitado) função=_pdv_sale_cost() | AUSENTE em produção
CREATE TRIGGER pdv_sale_cost BEFORE INSERT ON public.order_items FOR EACH ROW WHEN ((new.product_id IS NOT NULL)) EXECUTE FUNCTION _pdv_sale_cost();
-- [trg_order_items_protect] enabled=O (habilitado) função=_order_items_protect() | IGUAL em produção
CREATE TRIGGER trg_order_items_protect BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION _order_items_protect();
--
-- TABLE public.coupon_redemptions: 0 gatilho(s) não interno(s) no staging
--   (nenhum)
--
-- TABLE public.stock_reservations: 0 gatilho(s) não interno(s) no staging
--   (nenhum)
--
-- TABLE public.inventory_movements: 3 gatilho(s) não interno(s) no staging
-- [stock_movement_append_only] enabled=O (habilitado) função=_stock_reject_movement_mutation() | IGUAL em produção
CREATE TRIGGER stock_movement_append_only BEFORE DELETE OR UPDATE ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_reject_movement_mutation();
-- [stock_movement_prepare] enabled=O (habilitado) função=_stock_prepare_movement() | IGUAL em produção
CREATE TRIGGER stock_movement_prepare BEFORE INSERT ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_prepare_movement();
-- [stock_reserve_legacy_sale] enabled=O (habilitado) função=_stock_reserve_legacy_sale() | IGUAL em produção
CREATE TRIGGER stock_reserve_legacy_sale AFTER INSERT ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_reserve_legacy_sale();
--
-- TABLE public.customers: 6 gatilho(s) não interno(s) no staging
-- [customer_crm_protect_app_customer_fields] enabled=O (habilitado) função=_customer_crm_protect_app_customer_fields() | IGUAL em produção
CREATE TRIGGER customer_crm_protect_app_customer_fields BEFORE DELETE OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION _customer_crm_protect_app_customer_fields();
-- [customer_crm_seed_profile] enabled=O (habilitado) função=_customer_crm_seed_profile() | IGUAL em produção
CREATE TRIGGER customer_crm_seed_profile AFTER INSERT ON public.customers FOR EACH ROW EXECUTE FUNCTION _customer_crm_seed_profile();
-- [legal_customer_registration] enabled=O (habilitado) função=_legal_business_gate() | IGUAL em produção
CREATE TRIGGER legal_customer_registration BEFORE INSERT OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION _legal_business_gate();
-- [payment_customer_row_erasure] enabled=O (habilitado) função=_payment_customer_erasure() | IGUAL em produção
CREATE TRIGGER payment_customer_row_erasure BEFORE DELETE OR UPDATE OF user_id ON public.customers FOR EACH ROW EXECUTE FUNCTION _payment_customer_erasure();
-- [trg_check_customer_self_update] enabled=O (habilitado) função=check_customer_self_update() | IGUAL em produção
CREATE TRIGGER trg_check_customer_self_update BEFORE UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION check_customer_self_update();
-- [trg_customers_block_anonymous] enabled=O (habilitado) função=_block_anonymous_writes() | IGUAL em produção
CREATE TRIGGER trg_customers_block_anonymous BEFORE INSERT OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION _block_anonymous_writes();

-- ---------- C. COMPARAÇÃO STAGING x PRODUÇÃO DAS FUNÇÕES ----------
-- função | staging md5_normalized | staging md5_raw | staging has_cr | produção md5_normalized | produção md5_raw | produção has_cr | comparação | acl staging
-- _block_anonymous_writes() | 878aad462026a7a4cfcdc8116863d890 | 878aad462026a7a4cfcdc8116863d890 | false | 878aad462026a7a4cfcdc8116863d890 | 878aad462026a7a4cfcdc8116863d890 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _carousel_cancel_components() | 2d97e457f586d6671bac9685a74a1443 | 2d97e457f586d6671bac9685a74a1443 | false | 2d97e457f586d6671bac9685a74a1443 | 2d97e457f586d6671bac9685a74a1443 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _carousel_insert_base(uuid,uuid,jsonb,numeric,numeric,text) | 22639ad594da83710889248c7f1172d2 | 22639ad594da83710889248c7f1172d2 | false | 22639ad594da83710889248c7f1172d2 | 22639ad594da83710889248c7f1172d2 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _carousel_order_guard() | 82ed606efe99898ba41648fedd4fa539 | 82ed606efe99898ba41648fedd4fa539 | false | 82ed606efe99898ba41648fedd4fa539 | 82ed606efe99898ba41648fedd4fa539 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _carousel_restock_base(uuid,text) | 0e0450e15343cfe2ab646d21d43eb72d | 0e0450e15343cfe2ab646d21d43eb72d | false | 0e0450e15343cfe2ab646d21d43eb72d | 0e0450e15343cfe2ab646d21d43eb72d | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _carousel_restock_components(uuid,text) | b17061e201f8348f6cf7e3473abc89b1 | b17061e201f8348f6cf7e3473abc89b1 | false | b17061e201f8348f6cf7e3473abc89b1 | b17061e201f8348f6cf7e3473abc89b1 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _checkout_core(text,text,text,text,jsonb,text,text,text,text,jsonb,text,uuid,uuid,text,boolean) | 92f2f695fb33803f2262de9e1895aa35 | 92f2f695fb33803f2262de9e1895aa35 | false | 92f2f695fb33803f2262de9e1895aa35 | 92f2f695fb33803f2262de9e1895aa35 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _coupon_consume(uuid,uuid,uuid,uuid,numeric,text,uuid) | 22b70d940f55f8bab0395bf0e4a72927 | 22b70d940f55f8bab0395bf0e4a72927 | false | 22b70d940f55f8bab0395bf0e4a72927 | d7e1938626d90d7f54569c7b17129624 | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _coupon_reverse_for_order(uuid,text) | 3e0f7d19a41ac07ca6732f63731d4751 | 3e0f7d19a41ac07ca6732f63731d4751 | false | 3e0f7d19a41ac07ca6732f63731d4751 | cd2133b543b3e759d165a3c391ebb2ac | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _customer_crm_protect_app_customer_fields() | 34ac3649d5e4f01805509994498a8a68 | 34ac3649d5e4f01805509994498a8a68 | false | 34ac3649d5e4f01805509994498a8a68 | 34ac3649d5e4f01805509994498a8a68 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _customer_crm_seed_profile() | e6ba04109f5203e4cc3894c628547e2d | e6ba04109f5203e4cc3894c628547e2d | false | e6ba04109f5203e4cc3894c628547e2d | e6ba04109f5203e4cc3894c628547e2d | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _delivery_dispute_tracking_signal() | d80a35137049ee5f202934d52acfbe07 | d80a35137049ee5f202934d52acfbe07 | false | d80a35137049ee5f202934d52acfbe07 | d80a35137049ee5f202934d52acfbe07 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _dine_in_station_before_order_item() | e1fcdb743e3f8cb75fd83227314fa9c4 | e1fcdb743e3f8cb75fd83227314fa9c4 | false | e1fcdb743e3f8cb75fd83227314fa9c4 | e1fcdb743e3f8cb75fd83227314fa9c4 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _garcom_v3_order_total_guard() | 4fd85d42453eaa25d250f53d97cb1f90 | 4fd85d42453eaa25d250f53d97cb1f90 | false | 4fd85d42453eaa25d250f53d97cb1f90 | 4fd85d42453eaa25d250f53d97cb1f90 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _garcom_v3_tracking_signal() | 0ccce3ff52389a55fadd5888008bc27f | 0ccce3ff52389a55fadd5888008bc27f | false | 0ccce3ff52389a55fadd5888008bc27f | 0ccce3ff52389a55fadd5888008bc27f | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _insert_order_lines(uuid,uuid,jsonb,numeric,numeric,text) | a7d9575a9527dfebe1c49f956b7a5d81 | a7d9575a9527dfebe1c49f956b7a5d81 | false | a7d9575a9527dfebe1c49f956b7a5d81 | a7d9575a9527dfebe1c49f956b7a5d81 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _legal_business_gate() | b78d5ae71a6cef5c243bbd58934037af | b78d5ae71a6cef5c243bbd58934037af | false | b78d5ae71a6cef5c243bbd58934037af | b78d5ae71a6cef5c243bbd58934037af | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _online_payment_transition_guard() | eb91e74f9ffef51c2f86973044ffdc00 | eb91e74f9ffef51c2f86973044ffdc00 | false | eb91e74f9ffef51c2f86973044ffdc00 | eb91e74f9ffef51c2f86973044ffdc00 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _order_items_protect() | 38514fc72adffb029c8aa7ba2423fd3d | 38514fc72adffb029c8aa7ba2423fd3d | false | 38514fc72adffb029c8aa7ba2423fd3d | 896828da10b2aa95e61ef89f4d86408a | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_audit_changes() | fa0105ce9a61ee811fccb1175eafb144 | fa0105ce9a61ee811fccb1175eafb144 | false | fa0105ce9a61ee811fccb1175eafb144 | 5308e14309a851e1dee89e89a2d3ce11 | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_before_delete_guard() | 7329497736578a535dd72c64f1504063 | 7329497736578a535dd72c64f1504063 | false | 7329497736578a535dd72c64f1504063 | 7329497736578a535dd72c64f1504063 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_cancel_driver_offers() | dc19aa7021146a1ea576550bb1188892 | dc19aa7021146a1ea576550bb1188892 | false | dc19aa7021146a1ea576550bb1188892 | dc19aa7021146a1ea576550bb1188892 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_create_handoff_code() | 26546f46d6d8ce022d691dd3c19fb102 | 26546f46d6d8ce022d691dd3c19fb102 | false | 26546f46d6d8ce022d691dd3c19fb102 | 26546f46d6d8ce022d691dd3c19fb102 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_dine_in_guard() | 1d6db39a88d74bb52388abab74c2719d | 1d6db39a88d74bb52388abab74c2719d | false | 1d6db39a88d74bb52388abab74c2719d | 1d6db39a88d74bb52388abab74c2719d | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_fee_split() | 81ac8a3e27cfad675f12a0daa5be8e65 | 81ac8a3e27cfad675f12a0daa5be8e65 | false | 81ac8a3e27cfad675f12a0daa5be8e65 | 81ac8a3e27cfad675f12a0daa5be8e65 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_kitchen_signal() | fe779a8a814409aa5b1ed397bef264a0 | fe779a8a814409aa5b1ed397bef264a0 | false | fe779a8a814409aa5b1ed397bef264a0 | fe779a8a814409aa5b1ed397bef264a0 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_pickup_arrival_sync() | b309cbc0a7641940474ce5fd8e94e235 | b309cbc0a7641940474ce5fd8e94e235 | false | b309cbc0a7641940474ce5fd8e94e235 | b309cbc0a7641940474ce5fd8e94e235 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_promo_lifecycle() | 8dc1c6b87d45e763a41c95b126df536b | 8dc1c6b87d45e763a41c95b126df536b | false | 8dc1c6b87d45e763a41c95b126df536b | fd864cf2b765c13927cd4d1292328ac9 | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_protect_columns() | 9a73dbdf8b1121704de901a214129407 | 9a73dbdf8b1121704de901a214129407 | false | 9a73dbdf8b1121704de901a214129407 | 9a73dbdf8b1121704de901a214129407 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_release_driver() | 6c1aeb82e2b4f548cfd5422bc10cb8f7 | 6c1aeb82e2b4f548cfd5422bc10cb8f7 | false | 6c1aeb82e2b4f548cfd5422bc10cb8f7 | 6c1aeb82e2b4f548cfd5422bc10cb8f7 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_set_waiter() | 425941ff44d21fdf0941cf7e0d1c99c9 | 425941ff44d21fdf0941cf7e0d1c99c9 | false | 425941ff44d21fdf0941cf7e0d1c99c9 | 425941ff44d21fdf0941cf7e0d1c99c9 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _orders_total_consistency_check() | e9c9f1559c2c5411fd78b2c7cde1a3f4 | e9c9f1559c2c5411fd78b2c7cde1a3f4 | false | e9c9f1559c2c5411fd78b2c7cde1a3f4 | 87b66a031ddb2eca7b690688686cd771 | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _payment_customer_erasure() | 2c854f9d250b6d5819b562d7b7e0adcb | 2c854f9d250b6d5819b562d7b7e0adcb | false | 2c854f9d250b6d5819b562d7b7e0adcb | 2c854f9d250b6d5819b562d7b7e0adcb | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _pdv_sale_cost() | 14ac4667573aa673ed06c87c3c873544 | 14ac4667573aa673ed06c87c3c873544 | false | ausente | ausente | ausente | AUSENTE em produção | {postgres=X/postgres}
-- _pr_b_notify() | 32dbcc27cf30050803fe791e0310df1a | 32dbcc27cf30050803fe791e0310df1a | false | 32dbcc27cf30050803fe791e0310df1a | 32dbcc27cf30050803fe791e0310df1a | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _product_option_snapshot_after_order_item() | c0b8655bd4f802b6c3e46cfa35d4c16f | c0b8655bd4f802b6c3e46cfa35d4c16f | false | c0b8655bd4f802b6c3e46cfa35d4c16f | c0b8655bd4f802b6c3e46cfa35d4c16f | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _promo_counter_adjust(uuid,integer) | f4007d4a7e045883dd8bf712f39d1385 | f4007d4a7e045883dd8bf712f39d1385 | false | f4007d4a7e045883dd8bf712f39d1385 | 089c888e3a8423c749dbba593b3fe637 | true | IGUAL (normalizado) | {postgres=X/postgres}
-- _restock_order_items(uuid,text) | 83fbc1a4a6fec657fea10d228e88d7a9 | 83fbc1a4a6fec657fea10d228e88d7a9 | false | 83fbc1a4a6fec657fea10d228e88d7a9 | 83fbc1a4a6fec657fea10d228e88d7a9 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _salon_delivery_code_order_guard() | 7840604f98c374c474620cdec8585b07 | 7840604f98c374c474620cdec8585b07 | false | 7840604f98c374c474620cdec8585b07 | 7840604f98c374c474620cdec8585b07 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _salon_order_create_delivery_code() | 587eac61ba110e34b4fb52223ab759d9 | 587eac61ba110e34b4fb52223ab759d9 | false | 587eac61ba110e34b4fb52223ab759d9 | 587eac61ba110e34b4fb52223ab759d9 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _salon_order_pickup_call() | 86bc9a6eb29ee98347021a0c6a10a4cd | 86bc9a6eb29ee98347021a0c6a10a4cd | false | 86bc9a6eb29ee98347021a0c6a10a4cd | 86bc9a6eb29ee98347021a0c6a10a4cd | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _salon_record_seat() | bd1aa038ca17cd8912779a8218003b06 | bd1aa038ca17cd8912779a8218003b06 | false | bd1aa038ca17cd8912779a8218003b06 | bd1aa038ca17cd8912779a8218003b06 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _stock_default_location(uuid) | d10a91e88faa124ebe67ed99bc69ea0a | d10a91e88faa124ebe67ed99bc69ea0a | false | d10a91e88faa124ebe67ed99bc69ea0a | d10a91e88faa124ebe67ed99bc69ea0a | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _stock_order_reservation_lifecycle() | 5d72f5424ff4d9cccd98036c8541f816 | 5d72f5424ff4d9cccd98036c8541f816 | false | 5d72f5424ff4d9cccd98036c8541f816 | 5d72f5424ff4d9cccd98036c8541f816 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _stock_prepare_movement() | ce960015ebd73251867a1d2af3c5f681 | ce960015ebd73251867a1d2af3c5f681 | false | ce960015ebd73251867a1d2af3c5f681 | ce960015ebd73251867a1d2af3c5f681 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _stock_reject_movement_mutation() | 1d3aeb0f2a1d8c51189992aaa966d4f9 | 1d3aeb0f2a1d8c51189992aaa966d4f9 | false | 1d3aeb0f2a1d8c51189992aaa966d4f9 | 1d3aeb0f2a1d8c51189992aaa966d4f9 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _stock_reserve_legacy_sale() | c48aee3f71688edd577007b99cd635c2 | c48aee3f71688edd577007b99cd635c2 | false | c48aee3f71688edd577007b99cd635c2 | c48aee3f71688edd577007b99cd635c2 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _totem_payment_transition_guard() | 4d8bd23d795176b5ab15721b46ac8d78 | 4d8bd23d795176b5ab15721b46ac8d78 | false | 4d8bd23d795176b5ab15721b46ac8d78 | 4d8bd23d795176b5ab15721b46ac8d78 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _tv_notify_refresh() | 1f62908789263777a284637ef4c74a69 | 1f62908789263777a284637ef4c74a69 | false | 1f62908789263777a284637ef4c74a69 | 1f62908789263777a284637ef4c74a69 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- _upsell_order_changed() | 5f28f75c9179d064c9e372580d3005df | 5f28f75c9179d064c9e372580d3005df | false | 5f28f75c9179d064c9e372580d3005df | 5f28f75c9179d064c9e372580d3005df | false | IGUAL (normalizado) | {postgres=X/postgres}
-- cancel_totem_payment(text,uuid) | 8b3276067003fdf69e33a5fcef4a33ab | 8b3276067003fdf69e33a5fcef4a33ab | false | 8b3276067003fdf69e33a5fcef4a33ab | 8b3276067003fdf69e33a5fcef4a33ab | false | IGUAL (normalizado) | {postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- check_customer_self_update() | c3b028a2340e999311f7bb29f9037252 | c3b028a2340e999311f7bb29f9037252 | false | c3b028a2340e999311f7bb29f9037252 | c3b028a2340e999311f7bb29f9037252 | false | IGUAL (normalizado) | NULL (padrão: EXECUTE para PUBLIC)
-- expire_unpaid_online_orders() | 892cd8e0440aa66cf93d99abb4037d50 | 892cd8e0440aa66cf93d99abb4037d50 | false | 892cd8e0440aa66cf93d99abb4037d50 | 892cd8e0440aa66cf93d99abb4037d50 | false | IGUAL (normalizado) | {postgres=X/postgres,service_role=X/postgres}
-- guard_online_payment_status() | 4ffa4bf986afe16cbface95f161a946f | 4ffa4bf986afe16cbface95f161a946f | false | 4ffa4bf986afe16cbface95f161a946f | 4ffa4bf986afe16cbface95f161a946f | false | IGUAL (normalizado) | {postgres=X/postgres}
-- guard_order_module_enabled() | 860ebc620a38724614f2328492a578a0 | 860ebc620a38724614f2328492a578a0 | false | 860ebc620a38724614f2328492a578a0 | 860ebc620a38724614f2328492a578a0 | false | IGUAL (normalizado) | {postgres=X/postgres}
-- kitchen_set_order_status(uuid,text) | fa82a74972d688d39101d2b5362e11c3 | fa82a74972d688d39101d2b5362e11c3 | false | fa82a74972d688d39101d2b5362e11c3 | fa82a74972d688d39101d2b5362e11c3 | false | IGUAL (normalizado) | {postgres=X/postgres,authenticated=X/postgres}
-- pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text) | 2ad622d8e99c97c013b66456b480ae55 | 2ad622d8e99c97c013b66456b480ae55 | false | ausente | ausente | ausente | AUSENTE em produção | {postgres=X/postgres,authenticated=X/postgres}
-- process_pos_sale_atomic(uuid,jsonb,text,text,text,uuid,text,uuid,text) | 039b03f37f8bed5831b2ca77a131b8e6 | 039b03f37f8bed5831b2ca77a131b8e6 | false | 039b03f37f8bed5831b2ca77a131b8e6 | 039b03f37f8bed5831b2ca77a131b8e6 | false | IGUAL (normalizado) | {postgres=X/postgres,authenticated=X/postgres}
-- update_order_payment_status(uuid,text,text) | 5cdcc5487d38f20dbd2ccecbe046e999 | 5cdcc5487d38f20dbd2ccecbe046e999 | false | 5cdcc5487d38f20dbd2ccecbe046e999 | b34cdc9c33788b252ca85d01ce93bae6 | true | IGUAL (normalizado) | {postgres=X/postgres,authenticated=X/postgres}
-- update_order_status(uuid,text,text) | 4a04d1e35705618824ca72528f1768b4 | 4a04d1e35705618824ca72528f1768b4 | false | 4a04d1e35705618824ca72528f1768b4 | 4a04d1e35705618824ca72528f1768b4 | false | IGUAL (normalizado) | {postgres=X/postgres,authenticated=X/postgres}
-- Diferenças encontradas: apenas pos_sale_v3 e _pdv_sale_cost (E6) e o gatilho order_items.pdv_sale_cost existem só no staging (produção ainda sem E6).
-- Todas as demais funções e gatilhos deste anexo são IGUAIS entre staging e produção pelo md5 normalizado.

-- ---------- D. DEFINIÇÕES VIVAS (STAGING) DAS FUNÇÕES ----------

-- _block_anonymous_writes() md5_normalized=878aad462026a7a4cfcdc8116863d890 md5_raw=878aad462026a7a4cfcdc8116863d890 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=878aad462026a7a4cfcdc8116863d890 prod_md5_raw=878aad462026a7a4cfcdc8116863d890 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._block_anonymous_writes()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
    IF COALESCE((auth.jwt() ->> 'is_anonymous')::boolean, false) THEN
        RAISE EXCEPTION 'ANONYMOUS_FORBIDDEN: entre com sua conta para continuar.' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$function$;

-- _carousel_cancel_components() md5_normalized=2d97e457f586d6671bac9685a74a1443 md5_raw=2d97e457f586d6671bac9685a74a1443 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=2d97e457f586d6671bac9685a74a1443 prod_md5_raw=2d97e457f586d6671bac9685a74a1443 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._carousel_cancel_components()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.status='CANCELLED' AND OLD.status IS DISTINCT FROM NEW.status THEN
  PERFORM public._carousel_restock_components(NEW.id,'Sistema');
 END IF;
 RETURN NEW;
END $function$;

-- _carousel_insert_base(uuid,uuid,jsonb,numeric,numeric,text) md5_normalized=22639ad594da83710889248c7f1172d2 md5_raw=22639ad594da83710889248c7f1172d2 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=22639ad594da83710889248c7f1172d2 prod_md5_raw=22639ad594da83710889248c7f1172d2 prod_has_cr=false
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
$function$;

-- _carousel_order_guard() md5_normalized=82ed606efe99898ba41648fedd4fa539 md5_raw=82ed606efe99898ba41648fedd4fa539 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=82ed606efe99898ba41648fedd4fa539 prod_md5_raw=82ed606efe99898ba41648fedd4fa539 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._carousel_order_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE tenant uuid;
BEGIN
 SELECT tenant_id INTO tenant FROM public.orders WHERE id=NEW.order_id;
 IF EXISTS(SELECT 1 FROM public.products WHERE id=NEW.product_id AND tenant_id=tenant AND carousel_only)
 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(COALESCE(NULLIF(current_setting('app.carousel_plan',true),'')::jsonb,'[]')) x
 WHERE (x->>'product')::uuid=NEW.product_id) THEN RAISE EXCEPTION 'CAMPAIGN_SOURCE_REQUIRED'; END IF;
 RETURN NEW;
END $function$;

-- _carousel_restock_base(uuid,text) md5_normalized=0e0450e15343cfe2ab646d21d43eb72d md5_raw=0e0450e15343cfe2ab646d21d43eb72d has_cr=false acl={postgres=X/postgres} prod_md5_normalized=0e0450e15343cfe2ab646d21d43eb72d prod_md5_raw=0e0450e15343cfe2ab646d21d43eb72d prod_has_cr=false
CREATE OR REPLACE FUNCTION public._carousel_restock_base(p_order_id uuid, p_actor text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_tenant UUID;
    v_item RECORD;
    v_prev numeric(14,3);
    v_count INT := 0;
BEGIN
    SELECT tenant_id INTO v_tenant FROM public.orders WHERE id = p_order_id;
    IF EXISTS (SELECT 1 FROM public.inventory_movements
               WHERE reference_id = p_order_id::text AND type = 'ESTORNO' AND tenant_id = v_tenant) THEN
        RETURN 0; -- já devolvido
    END IF;
    FOR v_item IN
        SELECT oi.product_id, oi.product_name, sum(oi.quantity) AS qty
        FROM public.order_items oi
        WHERE oi.order_id = p_order_id AND oi.product_id IS NOT NULL
        GROUP BY oi.product_id, oi.product_name
        ORDER BY oi.product_id
    LOOP
        SELECT stock_quantity INTO v_prev FROM public.products
        WHERE id = v_item.product_id AND tenant_id = v_tenant FOR UPDATE;
        IF NOT FOUND THEN
            CONTINUE; -- produto removido ou de outro tenant: nada a devolver
        END IF;
        UPDATE public.products SET stock_quantity = v_prev + v_item.qty, updated_at = now()
        WHERE id = v_item.product_id AND tenant_id = v_tenant;
        INSERT INTO public.inventory_movements (tenant_id, product_id, product_name, quantity, type, reference_id,
                                                reason, previous_stock, new_stock, created_by_name)
        VALUES (v_tenant, v_item.product_id, v_item.product_name, v_item.qty, 'ESTORNO', p_order_id::text,
                'Devolução de estoque por cancelamento do pedido', v_prev, v_prev + v_item.qty, COALESCE(p_actor, 'Sistema'));
        v_count := v_count + 1;
    END LOOP;
    RETURN v_count;
END;
$function$;

-- _carousel_restock_components(uuid,text) md5_normalized=b17061e201f8348f6cf7e3473abc89b1 md5_raw=b17061e201f8348f6cf7e3473abc89b1 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=b17061e201f8348f6cf7e3473abc89b1 prod_md5_raw=b17061e201f8348f6cf7e3473abc89b1 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._carousel_restock_components(p_order_id uuid, p_actor text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE tenant uuid; component record; previous numeric; restored integer:=0;
BEGIN
 -- Serialize both cancellation paths and repeated restock calls on the same order.
 SELECT tenant_id INTO tenant FROM public.orders WHERE id=p_order_id FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 FOR component IN SELECT * FROM public.carousel_kit_order_consumptions
 WHERE tenant_id=tenant AND order_id=p_order_id AND restored_at IS NULL ORDER BY product_id FOR UPDATE LOOP
  SELECT stock_quantity INTO STRICT previous FROM public.products
  WHERE tenant_id=tenant AND id=component.product_id FOR UPDATE;
  UPDATE public.products SET stock_quantity=previous+component.quantity,updated_at=now()
  WHERE tenant_id=tenant AND id=component.product_id;
  -- Do not use ESTORNO: the legacy writer uses any ESTORNO as its whole-order marker.
  INSERT INTO public.inventory_movements(tenant_id,product_id,product_name,quantity,type,reference_id,reason,previous_stock,new_stock,created_by_name)
  SELECT tenant,id,name,component.quantity,'CANCEL_RELEASE',p_order_id::text,
   'Devolução de componentes de kit promocional',previous,previous+component.quantity,COALESCE(p_actor,'Sistema')
  FROM public.products WHERE tenant_id=tenant AND id=component.product_id;
  UPDATE public.carousel_kit_order_consumptions SET restored_at=now()
  WHERE order_id=p_order_id AND product_id=component.product_id;
  restored:=restored+1;
 END LOOP;
 RETURN restored;
END $function$;

-- _checkout_core(text,text,text,text,jsonb,text,text,text,text,jsonb,text,uuid,uuid,text,boolean) md5_normalized=92f2f695fb33803f2262de9e1895aa35 md5_raw=92f2f695fb33803f2262de9e1895aa35 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=92f2f695fb33803f2262de9e1895aa35 prod_md5_raw=92f2f695fb33803f2262de9e1895aa35 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._checkout_core(p_tenant_slug text, p_customer_name text, p_customer_phone text, p_delivery_address text, p_address_details jsonb, p_payment_method text, p_fulfillment_type text, p_notes text, p_origin text, p_items jsonb, p_coupon_code text, p_idempotency_key uuid, p_card_id uuid, p_customer_email_fallback text DEFAULT NULL::text, p_online_payment boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_email TEXT;
    v_phone TEXT;
    v_address TEXT;
    v_tenant RECORD;
    v_existing UUID;
    v_lines JSONB := '[]'::jsonb;
    v_line RECORD;
    v_subtotal NUMERIC := 0;
    v_base NUMERIC := 0;
    v_delivery_fee NUMERIC := 0;
    v_discount NUMERIC := 0;
    v_total NUMERIC;
    v_coupon RECORD;
    v_coupon_id UUID;
    v_coupon_code TEXT;
    v_customer_id UUID;
    v_order_id UUID;
    v_items_out JSONB;
    v_card RECORD;
    v_attr_campaign UUID;
    v_attr_card UUID;
BEGIN
    -- 1. Identidade: somente auth.uid() (não existe checkout anônimo)
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: é necessário estar conectado para finalizar o pedido.' USING ERRCODE = '42501';
    END IF;
    -- 2. Rate limit por usuário
    IF NOT public._rate_limit_hit('checkout', public._sha256_hex(v_user_id::text), NULL, 10, 60) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitas tentativas de pedido; aguarde um minuto.';
    END IF;
    -- Dados do cliente (mesmas regras da 009)
    IF p_customer_name IS NULL OR btrim(p_customer_name) = '' OR length(btrim(p_customer_name)) > 120 THEN
        RAISE EXCEPTION 'INVALID_CUSTOMER: o nome do cliente é obrigatório (até 120 caracteres).';
    END IF;
    v_phone := regexp_replace(COALESCE(p_customer_phone, ''), '[^0-9]', '', 'g');
    IF length(v_phone) < 10 OR length(v_phone) > 15 THEN
        RAISE EXCEPTION 'INVALID_PHONE: número de WhatsApp inválido. Informe um número com DDD.';
    END IF;
    IF p_fulfillment_type IS NULL OR p_fulfillment_type NOT IN ('DELIVERY','PICKUP') THEN
        RAISE EXCEPTION 'INVALID_FULFILLMENT: tipo de entrega "%" inválido. Valores aceitos: DELIVERY, PICKUP.', p_fulfillment_type;
    END IF;
    IF p_payment_method IS NULL OR p_payment_method NOT IN ('PIX','CREDIT_CARD','DEBIT_CARD','CASH') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_METHOD: forma de pagamento "%" inválida.', p_payment_method;
    END IF;
    v_address := btrim(COALESCE(p_delivery_address, ''));
    IF length(v_address) > 500 OR length(COALESCE(p_notes, '')) > 500 THEN
        RAISE EXCEPTION 'INVALID_INPUT: endereço ou observação com mais de 500 caracteres.';
    END IF;
    IF p_fulfillment_type = 'DELIVERY' AND v_address = '' THEN
        RAISE EXCEPTION 'ADDRESS_REQUIRED: endereço de entrega é obrigatório para DELIVERY.';
    ELSIF v_address = '' THEN
        v_address := 'Retirada no Balcão';
    END IF;
    SELECT email INTO v_email FROM auth.users WHERE id = v_user_id;
    v_email := COALESCE(NULLIF(btrim(v_email), ''), NULLIF(btrim(p_customer_email_fallback), ''));

    -- 3. Tenant ACTIVE pelo slug e loja aberta
    SELECT t.id, s.is_open, COALESCE(s.min_order_value, 0) AS min_order_value, COALESCE(s.delivery_fee, 0) AS delivery_fee,
           s.free_delivery_threshold, s.default_prep_time_minutes
    INTO v_tenant
    FROM public.tenants t LEFT JOIN public.tenant_settings s ON s.tenant_id = t.id
    WHERE t.slug = p_tenant_slug AND t.status = 'ACTIVE';
    IF v_tenant.id IS NULL THEN
        RAISE EXCEPTION 'STORE_UNAVAILABLE: estabelecimento não encontrado ou indisponível para pedidos.';
    END IF;
    IF v_tenant.is_open IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'STORE_CLOSED: a loja está fechada no momento.';
    END IF;

    -- 4. Idempotência
    IF p_idempotency_key IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(v_tenant.id::text || ':' || p_idempotency_key::text, 0));
        SELECT o.id INTO v_existing FROM public.orders o WHERE o.tenant_id = v_tenant.id AND o.idempotency_key = p_idempotency_key;
        IF v_existing IS NOT NULL THEN
            IF NOT EXISTS (SELECT 1 FROM public.orders o JOIN public.customers c ON c.id = o.customer_id
                           WHERE o.id = v_existing AND c.user_id = v_user_id) THEN
                RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: chave de idempotência já utilizada.';
            END IF;
            RETURN public._checkout_order_summary(v_existing, true);
        END IF;
    END IF;

    -- 5–8. Itens, lock em ordem de id, preço autoritativo e estoque
    FOR v_line IN SELECT * FROM public._price_items(v_tenant.id, p_items, true) LOOP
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

    IF v_tenant.min_order_value > 0 AND v_subtotal < v_tenant.min_order_value THEN
        RAISE EXCEPTION 'MIN_ORDER_NOT_MET: valor mínimo do pedido é R$ % (subtotal R$ %).', v_tenant.min_order_value, v_subtotal;
    END IF;

    -- 9. Taxa de entrega (regra da 009)
    IF p_fulfillment_type = 'DELIVERY' THEN
        -- 1700: taxa fixa da plataforma; cliente paga a parte dele (3,50). Frete grátis da loja = cliente 0.
        v_delivery_fee := public._delivery_fee_customer_part(v_tenant.delivery_fee);
        IF v_tenant.free_delivery_threshold IS NOT NULL AND v_subtotal >= v_tenant.free_delivery_threshold THEN
            v_delivery_fee := 0;
        END IF;
    END IF;

    -- 10. Cliente pelo vínculo customers.user_id (modelo 009, anti-takeover)
    SELECT id INTO v_customer_id FROM public.customers WHERE tenant_id = v_tenant.id AND user_id = v_user_id;

    -- 12a. Cupom: trava e calcula (base = itens não promocionais)
    IF public.normalize_coupon_code(p_coupon_code) IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public._coupon_lock_and_quote(v_tenant.id, p_coupon_code, v_customer_id, v_base, false);
        v_discount := v_coupon.r_discount;
        v_coupon_id := v_coupon.r_coupon_id;
        v_coupon_code := v_coupon.r_code;
    END IF;

    -- N5: atribuição a card (não financeira). Card de outro tenant, invisível ou inexistente é ignorado.
    IF p_card_id IS NOT NULL THEN
        SELECT c.id, c.campaign_id INTO v_card FROM public.campaign_cards c
        WHERE c.id = p_card_id AND c.tenant_id = v_tenant.id;
        IF v_card.id IS NOT NULL AND public._campaign_card_visible_at(v_card.id, now()) THEN
            v_attr_campaign := v_card.campaign_id;
            v_attr_card := v_card.id;
        END IF;
    END IF;

    v_total := v_subtotal - v_discount + v_delivery_fee;

    PERFORM set_config('app.internal_customer_update', 'true', true);
    IF v_customer_id IS NULL THEN
        INSERT INTO public.customers (tenant_id, user_id, name, phone, email, origin, total_orders, ltv_amount,
                                      first_order_date, last_order_date)
        VALUES (v_tenant.id, v_user_id, btrim(p_customer_name), v_phone, v_email,
                -- customers.origin tem CHECK próprio (001): origens fora da lista viram 'direct'
                CASE WHEN p_origin IN ('qr_code','whatsapp','instagram','direct','marketplace','google','indicacao','direto','outros')
                     THEN p_origin ELSE 'direct' END, 1, v_total,
                CURRENT_DATE, CURRENT_DATE)
        RETURNING id INTO v_customer_id;
    ELSE
        UPDATE public.customers
        SET total_orders = total_orders + 1, ltv_amount = ltv_amount + v_total, last_order_date = CURRENT_DATE,
            name = COALESCE(NULLIF(btrim(p_customer_name), ''), name), phone = v_phone, email = COALESCE(v_email, email),
            updated_at = now()
        WHERE id = v_customer_id AND user_id = v_user_id;
    END IF;
    PERFORM set_config('app.internal_customer_update', 'false', true);

    -- 11. Pedido
    INSERT INTO public.orders (tenant_id, customer_id, customer_name, customer_phone, customer_email, delivery_address,
                               address_details, subtotal, delivery_fee, discount, total_amount, payment_method, payment_status,
                               fulfillment_type, status, notes, origin, prep_time_minutes, idempotency_key, coupon_id, coupon_code
                               , campaign_id, card_id, attribution_source, awaiting_online_payment)
    VALUES (v_tenant.id, v_customer_id, btrim(p_customer_name), v_phone, v_email, v_address, p_address_details,
            v_subtotal, v_delivery_fee, v_discount, v_total, p_payment_method,
            CASE WHEN p_payment_method = 'PIX' THEN 'PENDING' ELSE 'PAYMENT_ON_DELIVERY' END,
            p_fulfillment_type, 'PENDING', NULLIF(btrim(COALESCE(p_notes, '')), ''), COALESCE(p_origin, 'direct'),
            v_tenant.default_prep_time_minutes, p_idempotency_key, v_coupon_id, v_coupon_code
            , v_attr_campaign, v_attr_card,
            CASE WHEN v_attr_card IS NOT NULL THEN 'CARD' WHEN v_coupon_id IS NOT NULL THEN 'COUPON' ELSE 'DIRECT' END, coalesce(p_online_payment,false) OR p_payment_method='PIX')
    RETURNING id INTO v_order_id;

    v_items_out := public._insert_order_lines(v_order_id, v_tenant.id, v_lines, v_discount, v_base, 'Sistema (checkout)');

    -- 12b. Consumo do cupom (contador com guarda + histórico)
    IF v_coupon_id IS NOT NULL THEN
        PERFORM public._coupon_consume(v_tenant.id, v_coupon_id, v_order_id, v_customer_id, v_discount, 'ONLINE', NULL);
    END IF;

    -- 15. Histórico
    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (v_order_id, 'PENDING', 'Pedido confirmado com sucesso pelo checkout online', 'Checkout Público');
    IF v_attr_card IS NOT NULL THEN
        PERFORM public._record_server_campaign_event(v_order_id, 'PURCHASE');
    END IF;

    RETURN public._checkout_order_summary(v_order_id, false);
END;
$function$;

-- _coupon_consume(uuid,uuid,uuid,uuid,numeric,text,uuid) md5_normalized=22b70d940f55f8bab0395bf0e4a72927 md5_raw=22b70d940f55f8bab0395bf0e4a72927 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=22b70d940f55f8bab0395bf0e4a72927 prod_md5_raw=d7e1938626d90d7f54569c7b17129624 prod_has_cr=true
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
$function$;

-- _coupon_reverse_for_order(uuid,text) md5_normalized=3e0f7d19a41ac07ca6732f63731d4751 md5_raw=3e0f7d19a41ac07ca6732f63731d4751 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=3e0f7d19a41ac07ca6732f63731d4751 prod_md5_raw=cd2133b543b3e759d165a3c391ebb2ac prod_has_cr=true
CREATE OR REPLACE FUNCTION public._coupon_reverse_for_order(p_order_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_coupon UUID;
BEGIN
    UPDATE public.coupon_redemptions
    SET status = 'REVERSED', reversed_at = now(), reversal_reason = p_reason
    WHERE order_id = p_order_id AND status = 'APPLIED'
    RETURNING coupon_id INTO v_coupon;
    IF v_coupon IS NULL THEN
        RETURN; -- nada aplicado ou já estornado
    END IF;
    UPDATE public.coupons SET times_used = times_used - 1 WHERE id = v_coupon AND times_used > 0;
END;
$function$;

-- _customer_crm_protect_app_customer_fields() md5_normalized=34ac3649d5e4f01805509994498a8a68 md5_raw=34ac3649d5e4f01805509994498a8a68 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=34ac3649d5e4f01805509994498a8a68 prod_md5_raw=34ac3649d5e4f01805509994498a8a68 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._customer_crm_protect_app_customer_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    IF pg_catalog.current_setting('app.internal_customer_update', true) = 'true' THEN
        IF TG_OP = 'DELETE' THEN
            RETURN OLD;
        END IF;
        RETURN NEW;
    END IF;
    IF TG_OP = 'DELETE' THEN
        IF EXISTS (
            SELECT 1
            FROM public.tenant_users tu
            WHERE tu.user_id = auth.uid()
              AND tu.tenant_id = OLD.tenant_id
              AND tu.status = 'ACTIVE'
              AND tu.role_id IN ('OWNER', 'MANAGER')
        ) THEN
            RAISE EXCEPTION 'Clientes não podem ser excluídos pelo lojista; remova-os somente da lista da loja.'
                USING ERRCODE = '42501';
        END IF;
        RETURN OLD;
    END IF;
    IF OLD.user_id IS NOT NULL
       AND auth.uid() IS NOT NULL
       AND auth.uid() <> OLD.user_id
       AND EXISTS (
           SELECT 1
           FROM public.tenant_users tu
           WHERE tu.user_id = auth.uid()
             AND tu.tenant_id = OLD.tenant_id
             AND tu.status = 'ACTIVE'
             AND tu.role_id IN ('OWNER', 'MANAGER')
       )
       AND (
           NEW.name IS DISTINCT FROM OLD.name
           OR NEW.phone IS DISTINCT FROM OLD.phone
           OR NEW.email IS DISTINCT FROM OLD.email
           OR NEW.cpf IS DISTINCT FROM OLD.cpf
           OR NEW.user_id IS DISTINCT FROM OLD.user_id
           OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
           OR NEW.id IS DISTINCT FROM OLD.id
       ) THEN
        RAISE EXCEPTION 'Dados da conta de clientes registrados no app só podem ser alterados pelo próprio cliente.'
            USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$function$;

-- _customer_crm_seed_profile() md5_normalized=e6ba04109f5203e4cc3894c628547e2d md5_raw=e6ba04109f5203e4cc3894c628547e2d has_cr=false acl={postgres=X/postgres} prod_md5_normalized=e6ba04109f5203e4cc3894c628547e2d prod_md5_raw=e6ba04109f5203e4cc3894c628547e2d prod_has_cr=false
CREATE OR REPLACE FUNCTION public._customer_crm_seed_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    INSERT INTO public.customer_crm_profiles (tenant_id, customer_id)
    VALUES (NEW.tenant_id, NEW.id)
    ON CONFLICT (tenant_id, customer_id) DO NOTHING;
    RETURN NEW;
END;
$function$;

-- _delivery_dispute_tracking_signal() md5_normalized=d80a35137049ee5f202934d52acfbe07 md5_raw=d80a35137049ee5f202934d52acfbe07 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=d80a35137049ee5f202934d52acfbe07 prod_md5_raw=d80a35137049ee5f202934d52acfbe07 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._delivery_dispute_tracking_signal()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tenant uuid; v_tab uuid;
BEGIN
 IF TG_TABLE_NAME='orders' THEN
  IF NEW.fulfillment_type<>'DINE_IN' OR NEW.tab_id IS NULL THEN RETURN NEW; END IF;
  v_tenant:=NEW.tenant_id; v_tab:=NEW.tab_id;
 ELSE
  SELECT o.tenant_id,o.tab_id INTO v_tenant,v_tab FROM public.orders o WHERE o.id=NEW.order_id AND o.tenant_id=NEW.tenant_id;
 END IF;
 IF v_tab IS NOT NULL THEN
  INSERT INTO public.dining_tracking_revisions(tenant_id,tab_id,revision) VALUES(v_tenant,v_tab,clock_timestamp())
  ON CONFLICT(tab_id) DO UPDATE SET revision=EXCLUDED.revision;
 END IF;
 RETURN NEW;
END $function$;

-- _dine_in_station_before_order_item() md5_normalized=e1fcdb743e3f8cb75fd83227314fa9c4 md5_raw=e1fcdb743e3f8cb75fd83227314fa9c4 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=e1fcdb743e3f8cb75fd83227314fa9c4 prod_md5_raw=e1fcdb743e3f8cb75fd83227314fa9c4 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._dine_in_station_before_order_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  SELECT c.station INTO NEW.station
  FROM public.products p
  LEFT JOIN public.categories c ON c.id = p.category_id AND c.tenant_id = p.tenant_id
  WHERE p.id = NEW.product_id;
  RETURN NEW;
END;
$function$;

-- _garcom_v3_order_total_guard() md5_normalized=4fd85d42453eaa25d250f53d97cb1f90 md5_raw=4fd85d42453eaa25d250f53d97cb1f90 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=4fd85d42453eaa25d250f53d97cb1f90 prod_md5_raw=4fd85d42453eaa25d250f53d97cb1f90 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._garcom_v3_order_total_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tab public.dining_tabs;
BEGIN
 IF TG_OP='UPDATE' AND OLD.fulfillment_type='DINE_IN' AND OLD.tab_id IS NOT NULL
  AND (NEW.tenant_id,NEW.tab_id,NEW.fulfillment_type) IS DISTINCT FROM (OLD.tenant_id,OLD.tab_id,OLD.fulfillment_type) AND NOT (NEW.tenant_id=OLD.tenant_id AND NEW.fulfillment_type=OLD.fulfillment_type AND public._salon_transfer_allowed(OLD.tenant_id,OLD.tab_id,NEW.tab_id)) THEN
  RAISE EXCEPTION 'INVALID_INPUT: pedido de mesa não pode trocar de comanda.';
 END IF;
 IF NEW.fulfillment_type<>'DINE_IN' OR NEW.tab_id IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO v_tab FROM public.dining_tabs tb WHERE tb.id=NEW.tab_id AND tb.tenant_id=NEW.tenant_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'TAB_NOT_FOUND: comanda não encontrada.'; END IF;
 IF TG_OP='INSERT' THEN
  IF v_tab.status<>'OPEN' THEN RAISE EXCEPTION 'TAB_PAYMENT_IN_PROGRESS: a conta foi solicitada; chame um atendente.'; END IF;
 ELSIF (NEW.subtotal,NEW.status='CANCELLED') IS DISTINCT FROM (OLD.subtotal,OLD.status='CANCELLED') THEN
  IF v_tab.status IN ('CLOSED','CANCELLED','AWAITING_PAYMENT') OR EXISTS(SELECT 1 FROM public.tab_pix_charges c WHERE c.tab_id=v_tab.id AND c.tenant_id=v_tab.tenant_id AND c.status IN ('creating','pending')) THEN
   RAISE EXCEPTION 'TAB_PAYMENT_IN_PROGRESS: cancele a cobrança antes de alterar o total.';
  END IF;
 END IF;
 RETURN NEW;
END;
$function$;

-- _garcom_v3_tracking_signal() md5_normalized=0ccce3ff52389a55fadd5888008bc27f md5_raw=0ccce3ff52389a55fadd5888008bc27f has_cr=false acl={postgres=X/postgres} prod_md5_normalized=0ccce3ff52389a55fadd5888008bc27f prod_md5_raw=0ccce3ff52389a55fadd5888008bc27f prod_has_cr=false
CREATE OR REPLACE FUNCTION public._garcom_v3_tracking_signal()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF TG_TABLE_NAME='dining_tabs' THEN
  INSERT INTO public.dining_tracking_revisions(tenant_id,tab_id,revision) VALUES(NEW.tenant_id,NEW.id,clock_timestamp()) ON CONFLICT(tab_id) DO UPDATE SET revision=EXCLUDED.revision;
 ELSE
  INSERT INTO public.dining_tracking_revisions(tenant_id,tab_id,revision)
   SELECT tb.tenant_id,tb.id,clock_timestamp() FROM public.dining_tabs tb WHERE tb.tenant_id=NEW.tenant_id AND tb.status IN ('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT')
   ON CONFLICT(tab_id) DO UPDATE SET revision=EXCLUDED.revision;
 END IF;
 RETURN NEW;
END;
$function$;

-- _insert_order_lines(uuid,uuid,jsonb,numeric,numeric,text) md5_normalized=a7d9575a9527dfebe1c49f956b7a5d81 md5_raw=a7d9575a9527dfebe1c49f956b7a5d81 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=a7d9575a9527dfebe1c49f956b7a5d81 prod_md5_raw=a7d9575a9527dfebe1c49f956b7a5d81 prod_has_cr=false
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
END $function$;

-- _legal_business_gate() md5_normalized=b78d5ae71a6cef5c243bbd58934037af md5_raw=b78d5ae71a6cef5c243bbd58934037af has_cr=false acl={postgres=X/postgres} prod_md5_normalized=b78d5ae71a6cef5c243bbd58934037af prod_md5_raw=b78d5ae71a6cef5c243bbd58934037af prod_has_cr=false
CREATE OR REPLACE FUNCTION public._legal_business_gate()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF auth.uid() IS NOT NULL THEN
   IF TG_TABLE_NAME = 'tenants' THEN
     PERFORM public._require_current_legal('owner');
   ELSIF TG_TABLE_NAME = 'customers' THEN
     IF NEW.user_id = auth.uid() THEN PERFORM public._require_current_legal('customer'); END IF;
   ELSIF TG_TABLE_NAME = 'orders' THEN
     IF EXISTS(SELECT 1 FROM public.customers c WHERE c.id = NEW.customer_id AND c.tenant_id = NEW.tenant_id AND c.user_id = auth.uid())
     THEN PERFORM public._require_current_legal('customer'); END IF;
   END IF;
 END IF;
 RETURN NEW;
END; $function$;

-- _online_payment_transition_guard() md5_normalized=eb91e74f9ffef51c2f86973044ffdc00 md5_raw=eb91e74f9ffef51c2f86973044ffdc00 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=eb91e74f9ffef51c2f86973044ffdc00 prod_md5_raw=eb91e74f9ffef51c2f86973044ffdc00 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._online_payment_transition_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF current_setting('dc.totem_approve_order', true) IS NOT DISTINCT FROM OLD.id::text
    AND OLD.totem_device_id IS NOT NULL
    AND NEW.totem_device_id IS NOT DISTINCT FROM OLD.totem_device_id
    AND NEW.tenant_id IS NOT DISTINCT FROM OLD.tenant_id
    AND NEW.payment_status='PAID'
    AND NEW.status IN ('CONFIRMED','PREPARING','READY') THEN
   NEW.awaiting_online_payment := false;
   RETURN NEW;
 END IF;
 IF TG_ARGV[0]='status' AND (OLD.awaiting_online_payment OR NEW.awaiting_online_payment) THEN
   IF NEW.status<>'CANCELLED' THEN
     IF OLD.totem_device_id IS NOT NULL THEN
       RAISE EXCEPTION 'TOTEM_PAYMENT_REQUIRED' USING ERRCODE='42501';
     END IF;
     RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
   END IF;
   IF current_setting('role',true) NOT IN ('service_role','none') AND NOT EXISTS(
     SELECT 1 FROM public.customers c WHERE c.id=OLD.customer_id AND c.tenant_id=OLD.tenant_id AND c.user_id=auth.uid()) THEN
     RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
   END IF;
 END IF;
 IF OLD.awaiting_online_payment AND NEW.payment_status='PAID' THEN
   IF OLD.status='CANCELLED' THEN RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501'; END IF;
   -- Provider charges already require service_role via guard_online_payment_status.
   -- Legacy manual PIX may be confirmed only by an active OWNER/MANAGER.
   IF current_setting('role',true) NOT IN ('service_role','none')
     AND NOT (public._pr_b_staff(OLD.tenant_id,ARRAY['OWNER','MANAGER']) AND (
 (OLD.payment_method='PIX' AND NOT EXISTS(SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id))
 OR EXISTS(SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id AND p.tenant_id=OLD.tenant_id
 AND p.provider IN ('manual_pix','infinitepay') AND p.status='paid'))) THEN
     RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
   END IF;
   NEW.awaiting_online_payment:=false;
 ELSIF OLD.awaiting_online_payment AND NOT NEW.awaiting_online_payment THEN
   RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
 ELSIF NEW.awaiting_online_payment IS DISTINCT FROM OLD.awaiting_online_payment
   AND current_setting('role',true) NOT IN ('service_role','none') THEN
   RAISE EXCEPTION 'PAYMENT_REQUIRED' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $function$;

-- _order_items_protect() md5_normalized=38514fc72adffb029c8aa7ba2423fd3d md5_raw=38514fc72adffb029c8aa7ba2423fd3d has_cr=false acl={postgres=X/postgres} prod_md5_normalized=38514fc72adffb029c8aa7ba2423fd3d prod_md5_raw=896828da10b2aa95e61ef89f4d86408a prod_has_cr=true
CREATE OR REPLACE FUNCTION public._order_items_protect()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_old JSONB := to_jsonb(OLD);
    v_new JSONB := to_jsonb(NEW);
    v_key TEXT;
BEGIN
    -- offer_id/card_id (N5) podem ser anulados por ON DELETE SET NULL; nada mais muda.
    FOREACH v_key IN ARRAY ARRAY['offer_id','card_id'] LOOP
        IF v_new ? v_key AND (v_new -> v_key) = 'null'::jsonb THEN
            v_old := v_old - v_key;
            v_new := v_new - v_key;
        END IF;
    END LOOP;
    IF v_old IS DISTINCT FROM v_new THEN
        RAISE EXCEPTION 'ORDER_ITEM_IMMUTABLE: itens de pedido não podem ser alterados após a criação.' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$function$;

-- _orders_audit_changes() md5_normalized=fa0105ce9a61ee811fccb1175eafb144 md5_raw=fa0105ce9a61ee811fccb1175eafb144 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=fa0105ce9a61ee811fccb1175eafb144 prod_md5_raw=5308e14309a851e1dee89e89a2d3ce11 prod_has_cr=true
CREATE OR REPLACE FUNCTION public._orders_audit_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status THEN
        PERFORM public.log_audit_event('ORDER_STATUS_CHANGED', 'orders',
            'Pedido #' || NEW.order_number || ': status ' || OLD.status || ' -> ' || NEW.status,
            NEW.id::text, OLD.status, NEW.status, NEW.tenant_id);
    END IF;
    IF OLD.payment_status IS DISTINCT FROM NEW.payment_status THEN
        PERFORM public.log_audit_event('ORDER_PAYMENT_STATUS_CHANGED', 'orders',
            'Pedido #' || NEW.order_number || ': pagamento ' || OLD.payment_status || ' -> ' || NEW.payment_status,
            NEW.id::text, OLD.payment_status, NEW.payment_status, NEW.tenant_id);
    END IF;
    IF OLD.driver_id IS DISTINCT FROM NEW.driver_id THEN
        PERFORM public.log_audit_event('ORDER_DRIVER_CHANGED', 'orders',
            'Pedido #' || NEW.order_number || ': entregador alterado',
            NEW.id::text, OLD.driver_id::text, NEW.driver_id::text, NEW.tenant_id);
    END IF;
    RETURN NULL;
END;
$function$;

-- _orders_before_delete_guard() md5_normalized=7329497736578a535dd72c64f1504063 md5_raw=7329497736578a535dd72c64f1504063 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=7329497736578a535dd72c64f1504063 prod_md5_raw=7329497736578a535dd72c64f1504063 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_before_delete_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RAISE EXCEPTION 'ORDER_DELETE_FORBIDDEN: pedidos devem ser arquivados, nunca excluídos.' USING ERRCODE = '42501';
END;
$function$;

-- _orders_cancel_driver_offers() md5_normalized=dc19aa7021146a1ea576550bb1188892 md5_raw=dc19aa7021146a1ea576550bb1188892 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=dc19aa7021146a1ea576550bb1188892 prod_md5_raw=dc19aa7021146a1ea576550bb1188892 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_cancel_driver_offers()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.status<>'READY' OR NEW.driver_id IS NOT NULL OR NEW.awaiting_online_payment THEN
  UPDATE public.order_driver_offers SET status='CANCELLED',responded_at=clock_timestamp() WHERE order_id=NEW.id AND status='OFFERED';
 END IF;
 RETURN NULL;
END $function$;

-- _orders_create_handoff_code() md5_normalized=26546f46d6d8ce022d691dd3c19fb102 md5_raw=26546f46d6d8ce022d691dd3c19fb102 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=26546f46d6d8ce022d691dd3c19fb102 prod_md5_raw=26546f46d6d8ce022d691dd3c19fb102 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_create_handoff_code()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    IF NEW.fulfillment_type = 'DELIVERY' THEN
        INSERT INTO public.order_handoff_codes (order_id, tenant_id, pickup_code)
        VALUES (NEW.id, NEW.tenant_id, public._handoff_code()) ON CONFLICT (order_id) DO NOTHING;
    END IF;
    RETURN NULL;
END;
$function$;

-- _orders_dine_in_guard() md5_normalized=1d6db39a88d74bb52388abab74c2719d md5_raw=1d6db39a88d74bb52388abab74c2719d has_cr=false acl={postgres=X/postgres} prod_md5_normalized=1d6db39a88d74bb52388abab74c2719d prod_md5_raw=1d6db39a88d74bb52388abab74c2719d prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_dine_in_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_table uuid;
BEGIN
  IF auth.uid() IS NULL OR public._tenant_role_of_caller(NEW.tenant_id) IS NOT NULL THEN RETURN NEW; END IF;
  SELECT tb.table_id INTO v_table FROM public.dining_tabs tb WHERE tb.id = NEW.tab_id AND tb.tenant_id = NEW.tenant_id;
  IF public._qr_paused(NEW.tenant_id, v_table) THEN
    RAISE EXCEPTION 'QR_PAUSED: o pedido pelo QR está pausado. Chame um atendente.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.tab_pix_charges c
             WHERE c.tab_id = NEW.tab_id AND c.tenant_id = NEW.tenant_id AND c.status IN ('creating','pending')
               AND (c.expires_at IS NULL OR c.expires_at > now())) THEN
    RAISE EXCEPTION 'TAB_PAYMENT_IN_PROGRESS: a conta está em pagamento. Chame um atendente para novos pedidos.';
  END IF;
  RETURN NEW;
END;
$function$;

-- _orders_fee_split() md5_normalized=81ac8a3e27cfad675f12a0daa5be8e65 md5_raw=81ac8a3e27cfad675f12a0daa5be8e65 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=81ac8a3e27cfad675f12a0daa5be8e65 prod_md5_raw=81ac8a3e27cfad675f12a0daa5be8e65 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_fee_split()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE v_pol jsonb := public._delivery_fee_policy();
BEGIN
    IF NEW.fulfillment_type = 'DELIVERY' THEN
        NEW.driver_payout := (v_pol ->> 'driver_payout')::numeric;
        NEW.store_delivery_share := GREATEST(0, (v_pol ->> 'total')::numeric - COALESCE(NEW.delivery_fee, 0));
    ELSE
        NEW.driver_payout := 0;
        NEW.store_delivery_share := 0;
    END IF;
    RETURN NEW;
END;
$function$;

-- _orders_kitchen_signal() md5_normalized=fe779a8a814409aa5b1ed397bef264a0 md5_raw=fe779a8a814409aa5b1ed397bef264a0 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=fe779a8a814409aa5b1ed397bef264a0 prod_md5_raw=fe779a8a814409aa5b1ed397bef264a0 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_kitchen_signal()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    INSERT INTO public.kitchen_order_signals (order_id, tenant_id, status, updated_at)
    VALUES (NEW.id, NEW.tenant_id, NEW.status, now())
    ON CONFLICT (order_id) DO UPDATE SET status = EXCLUDED.status, updated_at = EXCLUDED.updated_at;
    RETURN NULL;
END;
$function$;

-- _orders_pickup_arrival_sync() md5_normalized=b309cbc0a7641940474ce5fd8e94e235 md5_raw=b309cbc0a7641940474ce5fd8e94e235 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=b309cbc0a7641940474ce5fd8e94e235 prod_md5_raw=b309cbc0a7641940474ce5fd8e94e235 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_pickup_arrival_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.fulfillment_type='PICKUP' AND NEW.status NOT IN ('DELIVERED','CANCELLED')
    AND (NEW.totem_device_id IS NULL OR (NEW.payment_status='PAID' AND NEW.status IN ('CONFIRMED','PREPARING','READY'))) THEN
   INSERT INTO public.pickup_arrivals(order_id,tenant_id,pickup_code)
   VALUES(NEW.id,NEW.tenant_id,public._new_pickup_code(NEW.tenant_id))
   ON CONFLICT(order_id) DO NOTHING;
 END IF;
 IF TG_OP='UPDATE' AND NEW.status IN ('DELIVERED','CANCELLED') AND OLD.status IS DISTINCT FROM NEW.status THEN
   UPDATE public.pickup_arrivals SET closed_at=coalesce(closed_at,now()) WHERE order_id=NEW.id;
 END IF;
 RETURN NULL;
END $function$;

-- _orders_promo_lifecycle() md5_normalized=8dc1c6b87d45e763a41c95b126df536b md5_raw=8dc1c6b87d45e763a41c95b126df536b has_cr=false acl={postgres=X/postgres} prod_md5_normalized=8dc1c6b87d45e763a41c95b126df536b prod_md5_raw=fd864cf2b765c13927cd4d1292328ac9 prod_has_cr=true
CREATE OR REPLACE FUNCTION public._orders_promo_lifecycle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_old_valid BOOLEAN := OLD.status <> 'CANCELLED' AND OLD.payment_status <> 'REFUNDED';
    v_new_valid BOOLEAN := NEW.status <> 'CANCELLED' AND NEW.payment_status <> 'REFUNDED';
BEGIN
    IF v_old_valid AND NOT v_new_valid THEN
        PERFORM public._coupon_reverse_for_order(NEW.id,
            CASE WHEN NEW.status = 'CANCELLED' THEN 'ORDER_CANCELLED' ELSE 'ORDER_REFUNDED' END);
        PERFORM public._promo_counter_adjust(NEW.id, -1);
    ELSIF NOT v_old_valid AND v_new_valid THEN
        RAISE EXCEPTION 'ORDER_REOPEN_FORBIDDEN: pedido cancelado/estornado não pode voltar a ser válido.' USING ERRCODE = '42501';
    END IF;
    RETURN NULL;
END;
$function$;

-- _orders_protect_columns() md5_normalized=9a73dbdf8b1121704de901a214129407 md5_raw=9a73dbdf8b1121704de901a214129407 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=9a73dbdf8b1121704de901a214129407 prod_md5_raw=9a73dbdf8b1121704de901a214129407 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_protect_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
    v_mutable TEXT[] := ARRAY['awaiting_online_payment','status','payment_status','driver_id','notes','updated_at','driver_accepted_at','picked_up_at','delivered_at','delivered_by','archived_at','archived_by'];
    -- Referências que FKs com ON DELETE SET NULL podem anular (ex.: exclusão de cliente, campanha).
    -- Só a transição para NULL é aceita; trocar por outro valor continua proibido.
    v_nullable_refs TEXT[] := ARRAY['customer_id','coupon_id','campaign_id','card_id','offer_id'];
    v_old JSONB := to_jsonb(OLD) - v_mutable;
    v_new JSONB := to_jsonb(NEW) - v_mutable;
    v_key TEXT;
BEGIN
    IF NEW.tenant_id=OLD.tenant_id AND NEW.fulfillment_type=OLD.fulfillment_type AND NEW.tab_id IS DISTINCT FROM OLD.tab_id AND public._salon_transfer_allowed(OLD.tenant_id,OLD.tab_id,NEW.tab_id) THEN v_old:=v_old-'tab_id'-'round_no'; v_new:=v_new-'tab_id'-'round_no'; END IF; FOREACH v_key IN ARRAY v_nullable_refs LOOP
        IF v_new ? v_key AND (v_new -> v_key) = 'null'::jsonb THEN
            v_old := v_old - v_key;
            v_new := v_new - v_key;
        END IF;
    END LOOP;
    v_key := NULL;
    IF v_old IS DISTINCT FROM v_new THEN
        SELECT k INTO v_key FROM jsonb_object_keys(v_old || v_new) k
        WHERE (v_old -> k) IS DISTINCT FROM (v_new -> k) LIMIT 1;
        RAISE EXCEPTION 'ORDER_FIELD_IMMUTABLE: o campo "%" do pedido é protegido e não pode ser alterado após a criação.', v_key
            USING ERRCODE = '42501';
    END IF;
    -- F5: pedido cancelado é terminal
    IF OLD.status = 'CANCELLED' AND NEW.status IS DISTINCT FROM 'CANCELLED' THEN
        RAISE EXCEPTION 'ORDER_CANCELLED_IS_FINAL: pedido cancelado não pode ser reaberto.' USING ERRCODE = '42501';
    END IF;
    -- REFUNDED é terminal
    IF OLD.payment_status = 'REFUNDED' AND NEW.payment_status IS DISTINCT FROM 'REFUNDED' THEN
        RAISE EXCEPTION 'ORDER_REFUND_IS_FINAL: pagamento estornado não pode voltar a outro status.' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$function$;

-- _orders_release_driver() md5_normalized=6c1aeb82e2b4f548cfd5422bc10cb8f7 md5_raw=6c1aeb82e2b4f548cfd5422bc10cb8f7 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=6c1aeb82e2b4f548cfd5422bc10cb8f7 prod_md5_raw=6c1aeb82e2b4f548cfd5422bc10cb8f7 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_release_driver()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF OLD.driver_id IS NOT NULL AND (
       (NEW.status IN ('CANCELLED','DELIVERED') AND OLD.status IS DISTINCT FROM NEW.status)
       OR NEW.driver_id IS DISTINCT FROM OLD.driver_id) THEN
    PERFORM public._release_driver_if_idle(OLD.tenant_id, OLD.driver_id);
  END IF;
  RETURN NULL;
END $function$;

-- _orders_set_waiter() md5_normalized=425941ff44d21fdf0941cf7e0d1c99c9 md5_raw=425941ff44d21fdf0941cf7e0d1c99c9 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=425941ff44d21fdf0941cf7e0d1c99c9 prod_md5_raw=425941ff44d21fdf0941cf7e0d1c99c9 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._orders_set_waiter()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.fulfillment_type = 'DINE_IN' AND auth.uid() IS NOT NULL AND NEW.tenant_id IS NOT NULL
     AND public._tenant_role_of_caller(NEW.tenant_id) IN ('WAITER', 'OWNER', 'MANAGER', 'CASHIER') THEN
    NEW.waiter_id := auth.uid();
  ELSE
    NEW.waiter_id := NULL;
  END IF;
  RETURN NEW;
END;
$function$;

-- _orders_total_consistency_check() md5_normalized=e9c9f1559c2c5411fd78b2c7cde1a3f4 md5_raw=e9c9f1559c2c5411fd78b2c7cde1a3f4 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=e9c9f1559c2c5411fd78b2c7cde1a3f4 prod_md5_raw=87b66a031ddb2eca7b690688686cd771 prod_has_cr=true
CREATE OR REPLACE FUNCTION public._orders_total_consistency_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    IF NEW.total_amount <> NEW.subtotal - NEW.discount + NEW.delivery_fee
       OR NEW.total_amount < 0 OR NEW.discount < 0 OR NEW.subtotal < 0 OR NEW.delivery_fee < 0 THEN
        RAISE EXCEPTION 'ORDER_TOTAL_INCONSISTENT: total % <> subtotal % - desconto % + entrega %',
            NEW.total_amount, NEW.subtotal, NEW.discount, NEW.delivery_fee;
    END IF;
    RETURN NEW;
END;
$function$;

-- _payment_customer_erasure() md5_normalized=2c854f9d250b6d5819b562d7b7e0adcb md5_raw=2c854f9d250b6d5819b562d7b7e0adcb has_cr=false acl={postgres=X/postgres} prod_md5_normalized=2c854f9d250b6d5819b562d7b7e0adcb prod_md5_raw=2c854f9d250b6d5819b562d7b7e0adcb prod_has_cr=false
CREATE OR REPLACE FUNCTION public._payment_customer_erasure()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF TG_TABLE_SCHEMA='auth' THEN
  PERFORM public._erase_customer_payment_links(OLD.id); RETURN OLD;
 ELSIF TG_TABLE_NAME='customers' THEN
  IF TG_OP='DELETE' OR (OLD.user_id IS NOT NULL AND NEW.user_id IS DISTINCT FROM OLD.user_id) THEN
   PERFORM 1 FROM public.orders o WHERE o.customer_id=OLD.id AND o.tenant_id=OLD.tenant_id ORDER BY o.id FOR UPDATE;
   INSERT INTO private.payment_erased_orders(order_id) SELECT o.id FROM public.orders o WHERE o.customer_id=OLD.id AND o.tenant_id=OLD.tenant_id ON CONFLICT DO NOTHING;
   UPDATE public.order_payments p SET order_id=NULL,provider_payment_id=NULL,anonymized_at=now()
    FROM public.orders o WHERE p.order_id=o.id AND o.customer_id=OLD.id AND o.tenant_id=OLD.tenant_id AND p.anonymized_at IS NULL;
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
 ELSE
  IF NEW.status='PROCESSED' AND NEW.user_id IS NOT NULL THEN PERFORM public._erase_customer_payment_links(NEW.user_id); END IF;
  RETURN NEW;
 END IF;
END; $function$;

-- _pdv_sale_cost() md5_normalized=14ac4667573aa673ed06c87c3c873544 md5_raw=14ac4667573aa673ed06c87c3c873544 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=ausente prod_md5_raw=ausente prod_has_cr=ausente
CREATE OR REPLACE FUNCTION public._pdv_sale_cost()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    SELECT p.cost_price INTO NEW.unit_cost
      FROM public.orders o JOIN public.products p ON p.tenant_id=o.tenant_id
     WHERE o.id=NEW.order_id AND o.cash_session_id IS NOT NULL AND o.origin='pos'
       AND p.id=NEW.product_id;
    RETURN NEW;
EXCEPTION WHEN numeric_value_out_of_range THEN
    RAISE EXCEPTION 'INVALID_COST: custo do produto fora do limite para a venda.';
END $function$;

-- _pr_b_notify() md5_normalized=32dbcc27cf30050803fe791e0310df1a md5_raw=32dbcc27cf30050803fe791e0310df1a has_cr=false acl={postgres=X/postgres} prod_md5_normalized=32dbcc27cf30050803fe791e0310df1a prod_md5_raw=32dbcc27cf30050803fe791e0310df1a prod_has_cr=false
CREATE OR REPLACE FUNCTION public._pr_b_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF TG_TABLE_NAME='orders' THEN
 IF NEW.awaiting_online_payment OR NEW.status='CANCELLED' THEN RETURN NULL; END IF;
 IF EXISTS(SELECT 1 FROM public.owner_notifications WHERE kind='ORDER_NEW' AND ref_id=NEW.id) THEN RETURN NULL; END IF;
 INSERT INTO public.owner_notifications(tenant_id,kind,ref_id,title) VALUES(NEW.tenant_id,'ORDER_NEW',NEW.id,'Novo pedido');
 ELSIF TG_TABLE_NAME='drivers' THEN
 IF NEW.approval_status='PENDING' AND (TG_OP='INSERT' OR OLD.approval_status IS DISTINCT FROM NEW.approval_status) THEN
 INSERT INTO public.owner_notifications(tenant_id,kind,ref_id,title) VALUES(NEW.tenant_id,'DRIVER_JOIN_REQUEST',NEW.id,'Solicitação de entregador'); END IF;
 ELSIF NEW.sender_role='DRIVER' THEN
 INSERT INTO public.owner_notifications(tenant_id,kind,ref_id,title) VALUES(NEW.tenant_id,'ORDER_MESSAGE',NEW.order_id,'Mensagem do entregador');
 END IF;
 RETURN NULL;
END; $function$;

-- _product_option_snapshot_after_order_item() md5_normalized=c0b8655bd4f802b6c3e46cfa35d4c16f md5_raw=c0b8655bd4f802b6c3e46cfa35d4c16f has_cr=false acl={postgres=X/postgres} prod_md5_normalized=c0b8655bd4f802b6c3e46cfa35d4c16f prod_md5_raw=c0b8655bd4f802b6c3e46cfa35d4c16f prod_has_cr=false
CREATE OR REPLACE FUNCTION public._product_option_snapshot_after_order_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_items jsonb;
  v_line jsonb;
  v_selection jsonb;
  v_tenant uuid;
  v_used jsonb := '[]'::jsonb;
  v_signature text;
BEGIN
  v_items := NULLIF(current_setting('app.product_option_items', true), '')::jsonb;
  IF v_items IS NULL THEN RETURN NEW; END IF;
  v_used := COALESCE(NULLIF(current_setting('app.product_option_used', true), '')::jsonb, '[]'::jsonb);
  SELECT e.value,
         NEW.product_id::text || ':' || COALESCE(e.value->>'campaignItemId','catalog') || ':' || public._normalize_product_option_selections(e.value -> 'options')::text
  INTO v_line, v_signature
  FROM jsonb_array_elements(v_items) AS e(value)
  WHERE e.value ->> 'productId' = NEW.product_id::text
    AND jsonb_array_length(COALESCE(e.value -> 'options', '[]'::jsonb)) > 0
    AND NOT (v_used @> jsonb_build_array(
      NEW.product_id::text || ':' || COALESCE(e.value->>'campaignItemId','catalog') || ':' || public._normalize_product_option_selections(e.value -> 'options')::text
    ))
    AND NEW.unit_price = (
      SELECT CASE WHEN e.value->>'source'='campaign' THEN (SELECT unit_price FROM public._carousel_terms((SELECT tenant_id FROM public.orders WHERE id=NEW.order_id),(e.value->>'campaignItemId')::uuid,NEW.product_id,0,now(),false)) ELSE price.unit_price END + public._product_option_selection_price(
        (SELECT o.tenant_id FROM public.orders o WHERE o.id = NEW.order_id),
        NEW.product_id, e.value -> 'options'
      )::numeric / 100
      FROM public._effective_product_price(
        (SELECT o.tenant_id FROM public.orders o WHERE o.id = NEW.order_id),
        NEW.product_id, now()
      ) price
    )
  ORDER BY public._normalize_product_option_selections(e.value -> 'options')::text
  LIMIT 1;
  IF v_line IS NULL OR jsonb_typeof(v_line -> 'options') <> 'array' THEN RETURN NEW; END IF;
  SELECT o.tenant_id INTO v_tenant FROM public.orders o WHERE o.id = NEW.order_id;
  FOR v_selection IN SELECT s FROM jsonb_array_elements(v_line -> 'options') s LOOP
    INSERT INTO public.order_item_options (
      tenant_id, order_item_id, group_id, option_id, group_name_snapshot, option_name_snapshot,
      qty, unit_price_cents, fraction
    )
    SELECT v_tenant, NEW.id, g.id, o.id, g.name, o.name,
           (v_selection ->> 'qty')::integer, o.extra_price_cents,
           NULLIF(v_selection ->> 'fraction', '')::numeric
    FROM public.product_options o
    JOIN public.product_option_groups g ON g.id = o.group_id AND g.tenant_id = o.tenant_id
    WHERE o.tenant_id = v_tenant AND g.id = (v_selection ->> 'group_id')::uuid
      AND o.id = (v_selection ->> 'option_id')::uuid;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'ADICIONAL_INDISPONIVEL: A opção mudou durante a criação do pedido.';
    END IF;
  END LOOP;
  PERFORM set_config('app.product_option_used', (v_used || jsonb_build_array(v_signature))::text, true);
  RETURN NEW;
END;
$function$;

-- _promo_counter_adjust(uuid,integer) md5_normalized=f4007d4a7e045883dd8bf712f39d1385 md5_raw=f4007d4a7e045883dd8bf712f39d1385 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=f4007d4a7e045883dd8bf712f39d1385 prod_md5_raw=089c888e3a8423c749dbba593b3fe637 prod_has_cr=true
CREATE OR REPLACE FUNCTION public._promo_counter_adjust(p_order_id uuid, p_direction integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    r RECORD;
BEGIN
    IF p_direction NOT IN (1, -1) THEN
        RAISE EXCEPTION 'INVALID_DIRECTION';
    END IF;
    FOR r IN SELECT card_id AS id, sum(quantity)::int AS q FROM public.order_items
             WHERE order_id = p_order_id AND card_id IS NOT NULL AND item_kind IN ('CUSTOM','CARD_PRODUCT')
             GROUP BY card_id ORDER BY card_id LOOP
        IF p_direction = 1 THEN
            UPDATE public.campaign_cards SET custom_times_used = custom_times_used + r.q
            WHERE id = r.id AND (custom_usage_limit IS NULL OR custom_times_used + r.q <= custom_usage_limit);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'PROMO_EXHAUSTED: limite de uso da promoção atingido.';
            END IF;
        ELSE
            UPDATE public.campaign_cards SET custom_times_used = GREATEST(custom_times_used - r.q, 0) WHERE id = r.id;
        END IF;
    END LOOP;
    FOR r IN SELECT offer_id AS id, sum(quantity)::int AS q FROM public.order_items
             WHERE order_id = p_order_id AND offer_id IS NOT NULL AND item_kind = 'OFFER'
             GROUP BY offer_id ORDER BY offer_id LOOP
        IF p_direction = 1 THEN
            UPDATE public.offers SET promo_times_used = promo_times_used + r.q
            WHERE id = r.id AND (promo_usage_limit IS NULL OR promo_times_used + r.q <= promo_usage_limit);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'PROMO_EXHAUSTED: limite de uso da promoção atingido.';
            END IF;
        ELSE
            UPDATE public.offers SET promo_times_used = GREATEST(promo_times_used - r.q, 0) WHERE id = r.id;
        END IF;
    END LOOP;
END;
$function$;

-- _restock_order_items(uuid,text) md5_normalized=83fbc1a4a6fec657fea10d228e88d7a9 md5_raw=83fbc1a4a6fec657fea10d228e88d7a9 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=83fbc1a4a6fec657fea10d228e88d7a9 prod_md5_raw=83fbc1a4a6fec657fea10d228e88d7a9 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._restock_order_items(p_order_id uuid, p_actor text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE restored integer;
BEGIN
 PERFORM 1 FROM public.orders WHERE id=p_order_id FOR UPDATE;
 restored:=public._carousel_restock_base(p_order_id,p_actor);
 RETURN restored+public._carousel_restock_components(p_order_id,p_actor);
END $function$;

-- _salon_delivery_code_order_guard() md5_normalized=7840604f98c374c474620cdec8585b07 md5_raw=7840604f98c374c474620cdec8585b07 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=7840604f98c374c474620cdec8585b07 prod_md5_raw=7840604f98c374c474620cdec8585b07 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._salon_delivery_code_order_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.fulfillment_type='DINE_IN' AND NEW.status='DELIVERED' AND OLD.status IS DISTINCT FROM 'DELIVERED'
  AND EXISTS(SELECT 1 FROM public.salon_order_delivery_codes c WHERE c.order_id=NEW.id AND c.tenant_id=NEW.tenant_id AND c.confirmed_at IS NULL) THEN
  RAISE EXCEPTION 'DELIVERY_CODE_REQUIRED: informe o código de 4 dígitos do cliente para confirmar a entrega.';
 END IF;
 RETURN NEW;
END $function$;

-- _salon_order_create_delivery_code() md5_normalized=587eac61ba110e34b4fb52223ab759d9 md5_raw=587eac61ba110e34b4fb52223ab759d9 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=587eac61ba110e34b4fb52223ab759d9 prod_md5_raw=587eac61ba110e34b4fb52223ab759d9 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._salon_order_create_delivery_code()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_code text; v_start integer; v_try integer; v_available boolean:=false;
BEGIN
 IF NEW.fulfillment_type<>'DINE_IN' OR NEW.tab_id IS NULL OR NOT public._salon_delivery_code_required(NEW.tenant_id) THEN
  RETURN NEW;
 END IF;
 -- Apenas os geradores de código compartilham este lock. Não cria inversão de
 -- locks de contas/mesas com submit_round e as operações de união/separação.
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('salon-delivery-code:'||NEW.tenant_id::text,0));
 v_start:=(('x'||encode(extensions.gen_random_bytes(2),'hex'))::bit(16)::int & 65535)%9000;
 FOR v_try IN 0..8999 LOOP
  v_code:=(1000+(v_start+v_try)%9000)::text;
  IF NOT EXISTS(
   SELECT 1 FROM public.salon_order_delivery_codes c JOIN public.orders o ON o.id=c.order_id AND o.tenant_id=c.tenant_id
   WHERE c.tenant_id=NEW.tenant_id AND c.customer_code=v_code
    AND (c.tab_id=NEW.tab_id OR (c.confirmed_at IS NULL AND o.status NOT IN ('DELIVERED','CANCELLED')))
  ) THEN v_available:=true; EXIT; END IF;
 END LOOP;
 IF NOT v_available THEN RAISE EXCEPTION 'DELIVERY_CODE_CAPACITY: não há código de entrega disponível. Chame o responsável da loja.'; END IF;
 INSERT INTO public.salon_order_delivery_codes(order_id,tenant_id,tab_id,code_hash,customer_code)
 VALUES(NEW.id,NEW.tenant_id,NEW.tab_id,public._sha256_hex(NEW.id::text||':'||v_code),v_code);
 RETURN NEW;
END $function$;

-- _salon_order_pickup_call() md5_normalized=86bc9a6eb29ee98347021a0c6a10a4cd md5_raw=86bc9a6eb29ee98347021a0c6a10a4cd has_cr=false acl={postgres=X/postgres} prod_md5_normalized=86bc9a6eb29ee98347021a0c6a10a4cd prod_md5_raw=86bc9a6eb29ee98347021a0c6a10a4cd prod_has_cr=false
CREATE OR REPLACE FUNCTION public._salon_order_pickup_call()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.fulfillment_type<>'DINE_IN' OR NEW.tab_id IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND NEW.status=OLD.status THEN RETURN NEW; END IF;
 IF NEW.status IN ('READY','OUT_FOR_DELIVERY') THEN
  INSERT INTO public.waiter_calls(tenant_id,tab_id,type,order_id)
  VALUES(NEW.tenant_id,NEW.tab_id,'CALL',NEW.id)
  ON CONFLICT(order_id) WHERE order_id IS NOT NULL AND status='OPEN' DO NOTHING;
 ELSIF NEW.status IN ('DELIVERED','CANCELLED','PREPARING') THEN
  UPDATE public.waiter_calls SET status=CASE WHEN NEW.status='DELIVERED' THEN 'HANDLED' ELSE 'CANCELLED' END,
   handled_by=auth.uid(),handled_at=now()
  WHERE tenant_id=NEW.tenant_id AND tab_id=NEW.tab_id AND order_id=NEW.id AND status='OPEN';
 END IF;
 RETURN NEW;
END $function$;

-- _salon_record_seat() md5_normalized=bd1aa038ca17cd8912779a8218003b06 md5_raw=bd1aa038ca17cd8912779a8218003b06 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=bd1aa038ca17cd8912779a8218003b06 prod_md5_raw=bd1aa038ca17cd8912779a8218003b06 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._salon_record_seat()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF TG_TABLE_NAME='tab_sessions' THEN
  INSERT INTO public._salon_session_seats(session_id,tenant_id,table_id) SELECT NEW.id,NEW.tenant_id,t.table_id FROM public.dining_tabs t WHERE t.id=NEW.tab_id AND t.tenant_id=NEW.tenant_id;
 ELSIF NEW.fulfillment_type='DINE_IN' THEN
  INSERT INTO public._salon_order_seats(order_id,tenant_id,table_id)
  SELECT NEW.id,NEW.tenant_id,COALESCE((SELECT s.table_id FROM public._salon_session_seats s WHERE s.session_id=NEW.ordered_by_session_id AND s.tenant_id=NEW.tenant_id),t.table_id)
  FROM public.dining_tabs t WHERE t.id=NEW.tab_id AND t.tenant_id=NEW.tenant_id;
 END IF;
 RETURN NEW;
END $function$;

-- _stock_default_location(uuid) md5_normalized=d10a91e88faa124ebe67ed99bc69ea0a md5_raw=d10a91e88faa124ebe67ed99bc69ea0a has_cr=false acl={postgres=X/postgres} prod_md5_normalized=d10a91e88faa124ebe67ed99bc69ea0a prod_md5_raw=d10a91e88faa124ebe67ed99bc69ea0a prod_has_cr=false
CREATE OR REPLACE FUNCTION public._stock_default_location(p_tenant_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT id FROM public.stock_locations
    WHERE tenant_id = p_tenant_id AND is_default AND active
    LIMIT 1
$function$;

-- _stock_order_reservation_lifecycle() md5_normalized=5d72f5424ff4d9cccd98036c8541f816 md5_raw=5d72f5424ff4d9cccd98036c8541f816 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=5d72f5424ff4d9cccd98036c8541f816 prod_md5_raw=5d72f5424ff4d9cccd98036c8541f816 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._stock_order_reservation_lifecycle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_item record;
    v_product public.products%ROWTYPE;
    v_reservation public.stock_reservations%ROWTYPE;
    v_location uuid;
    v_actor text;
    v_restore numeric(14,3);
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status = 'CONFIRMED' AND OLD.status = 'PENDING' THEN
        v_location := public._stock_default_location(NEW.tenant_id);
        SELECT COALESCE(NULLIF(name, ''), email, 'Equipe') INTO v_actor
        FROM public.users WHERE id = auth.uid();
        FOR v_item IN SELECT oi.id, oi.product_id, oi.quantity, p.name, p.stock_unit
            FROM public.order_items oi
            JOIN public.products p ON p.id = oi.product_id AND p.tenant_id = NEW.tenant_id
            WHERE oi.order_id = NEW.id
            ORDER BY oi.product_id
        LOOP
            IF EXISTS (SELECT 1 FROM public.stock_reservations
                       WHERE order_item_id = v_item.id AND status = 'ACTIVE') THEN
                CONTINUE;
            END IF;
            SELECT * INTO v_product FROM public.products
            WHERE id = v_item.product_id AND tenant_id = NEW.tenant_id FOR UPDATE;
            IF v_product.stock_quantity < v_item.quantity THEN
                RAISE EXCEPTION 'OUT_OF_STOCK: produto "%"; disponível %, solicitado %',
                    v_product.name, v_product.stock_quantity, trim_scale(v_item.quantity);
            END IF;
            UPDATE public.products
            SET stock_quantity = stock_quantity - v_item.quantity, updated_at = now()
            WHERE id = v_item.product_id AND tenant_id = NEW.tenant_id;
            INSERT INTO public.inventory_movements
                (tenant_id, product_id, product_name, quantity, type, reference_id, order_id, reason,
                 previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id)
            VALUES (NEW.tenant_id, v_item.product_id, v_product.name, -v_item.quantity,
                    'RESERVATION', NEW.id::text, NEW.id, 'Reserva atômica na aceitação do pedido',
                    v_product.stock_quantity, v_product.stock_quantity - v_item.quantity,
                    COALESCE(v_actor, 'Sistema'), v_location, v_product.stock_unit, auth.uid());
            INSERT INTO public.stock_reservations
                (tenant_id, order_id, order_item_id, product_id, location_id, quantity, unit, status, closed_at)
            VALUES (NEW.tenant_id, NEW.id, v_item.id, v_item.product_id, v_location,
                    v_item.quantity, v_product.stock_unit, 'ACTIVE', NULL)
            ON CONFLICT (order_item_id) DO UPDATE
                SET status = 'ACTIVE', quantity = EXCLUDED.quantity, closed_at = NULL,
                    location_id = EXCLUDED.location_id, created_at = now()
                WHERE public.stock_reservations.status = 'RELEASED';
        END LOOP;
    ELSIF NEW.status IS DISTINCT FROM OLD.status AND NEW.status = 'CANCELLED' THEN
        FOR v_reservation IN SELECT * FROM public.stock_reservations
            WHERE tenant_id = NEW.tenant_id AND order_id = NEW.id AND status = 'ACTIVE'
            FOR UPDATE
        LOOP
            SELECT * INTO v_product FROM public.products
            WHERE id = v_reservation.product_id AND tenant_id = NEW.tenant_id FOR UPDATE;
            v_restore := CASE WHEN EXISTS (
                SELECT 1 FROM public.inventory_movements e
                WHERE e.tenant_id = NEW.tenant_id AND e.reference_id = NEW.id::text
                  AND e.type = 'ESTORNO' AND e.created_at < v_reservation.created_at
            ) THEN v_reservation.quantity ELSE 0 END;
            IF v_restore > 0 THEN
                UPDATE public.products SET stock_quantity = stock_quantity + v_restore, updated_at = now()
                WHERE id = v_reservation.product_id AND tenant_id = NEW.tenant_id;
            END IF;
            INSERT INTO public.inventory_movements
                (tenant_id, product_id, product_name, quantity, type, reference_id, order_id, reason,
                 previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id)
            VALUES (NEW.tenant_id, v_reservation.product_id, v_product.name, v_restore,
                    'CANCEL_RELEASE', NEW.id::text, NEW.id, 'Reserva liberada pelo cancelamento do pedido',
                    v_product.stock_quantity, v_product.stock_quantity + v_restore, 'Sistema',
                    v_reservation.location_id, v_reservation.unit, auth.uid());
            UPDATE public.stock_reservations SET status = 'RELEASED', closed_at = now()
            WHERE id = v_reservation.id;
        END LOOP;
    ELSIF NEW.status IS DISTINCT FROM OLD.status AND NEW.status = 'DELIVERED' THEN
        FOR v_reservation IN SELECT * FROM public.stock_reservations
            WHERE tenant_id = NEW.tenant_id AND order_id = NEW.id AND status = 'ACTIVE'
            FOR UPDATE
        LOOP
            SELECT * INTO v_product FROM public.products
            WHERE id = v_reservation.product_id AND tenant_id = NEW.tenant_id;
            INSERT INTO public.inventory_movements
                (tenant_id, product_id, product_name, quantity, type, reference_id, order_id, reason,
                 previous_stock, new_stock, created_by_name, location_id, unit, actor_user_id)
            VALUES (NEW.tenant_id, v_reservation.product_id, v_product.name, 0,
                    'SALE', NEW.id::text, NEW.id, 'Reserva convertida em venda na conclusão do pedido',
                    v_product.stock_quantity, v_product.stock_quantity, 'Sistema',
                    v_reservation.location_id, v_reservation.unit, auth.uid());
            UPDATE public.stock_reservations SET status = 'CONVERTED', closed_at = now()
            WHERE id = v_reservation.id;
        END LOOP;
    END IF;
    RETURN NEW;
END
$function$;

-- _stock_prepare_movement() md5_normalized=ce960015ebd73251867a1d2af3c5f681 md5_raw=ce960015ebd73251867a1d2af3c5f681 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=ce960015ebd73251867a1d2af3c5f681 prod_md5_raw=ce960015ebd73251867a1d2af3c5f681 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._stock_prepare_movement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_product public.products%ROWTYPE;
BEGIN
    SELECT * INTO v_product FROM public.products
    WHERE id = NEW.product_id AND tenant_id = NEW.tenant_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'STOCK_PRODUCT_NOT_FOUND';
    END IF;
    NEW.location_id := COALESCE(NEW.location_id, public._stock_default_location(NEW.tenant_id));
    NEW.unit := COALESCE(NULLIF(NEW.unit, 'un'), v_product.stock_unit);
    NEW.actor_user_id := COALESCE(NEW.actor_user_id, auth.uid());
    IF NEW.order_id IS NULL AND NEW.type IN ('VENDA', 'ESTORNO', 'SALE', 'CANCEL_RELEASE') THEN
        SELECT o.id INTO NEW.order_id FROM public.orders o
        WHERE o.tenant_id = NEW.tenant_id AND o.id::text = NEW.reference_id;
    END IF;
    IF NEW.type IN ('LOSS', 'DAMAGE', 'EXPIRY', 'PERDA') AND length(btrim(COALESCE(NEW.reason, ''))) = 0 THEN
        RAISE EXCEPTION 'STOCK_REASON_REQUIRED';
    END IF;
    IF v_product.track_lots AND NEW.type IN ('RECEIPT', 'LOSS', 'DAMAGE', 'EXPIRY', 'PERDA')
       AND NEW.lot_id IS NULL THEN
        RAISE EXCEPTION 'STOCK_LOT_REQUIRED';
    END IF;
    IF NEW.location_id IS NULL THEN
        RAISE EXCEPTION 'STOCK_DEFAULT_LOCATION_NOT_FOUND';
    END IF;
    RETURN NEW;
END
$function$;

-- _stock_reject_movement_mutation() md5_normalized=1d3aeb0f2a1d8c51189992aaa966d4f9 md5_raw=1d3aeb0f2a1d8c51189992aaa966d4f9 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=1d3aeb0f2a1d8c51189992aaa966d4f9 prod_md5_raw=1d3aeb0f2a1d8c51189992aaa966d4f9 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._stock_reject_movement_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    RAISE EXCEPTION 'STOCK_LEDGER_APPEND_ONLY: corrections require a reversal movement';
END
$function$;

-- _stock_reserve_legacy_sale() md5_normalized=c48aee3f71688edd577007b99cd635c2 md5_raw=c48aee3f71688edd577007b99cd635c2 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=c48aee3f71688edd577007b99cd635c2 prod_md5_raw=c48aee3f71688edd577007b99cd635c2 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._stock_reserve_legacy_sale()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_order_id uuid;
    v_order_status text;
    v_default_location uuid;
BEGIN
    IF NEW.type NOT IN ('VENDA', 'SALE') THEN
        RETURN NEW;
    END IF;
    BEGIN
        v_order_id := COALESCE(NEW.order_id, NULLIF(NEW.reference_id, '')::uuid);
    EXCEPTION WHEN invalid_text_representation THEN
        RETURN NEW;
    END;
    SELECT status INTO v_order_status FROM public.orders
    WHERE id = v_order_id AND tenant_id = NEW.tenant_id;
    IF v_order_status IS NULL OR v_order_status IN ('DELIVERED', 'CANCELLED') THEN
        RETURN NEW;
    END IF;
    v_default_location := COALESCE(NEW.location_id, public._stock_default_location(NEW.tenant_id));
    INSERT INTO public.stock_reservations
        (tenant_id, order_id, order_item_id, product_id, location_id, quantity, unit)
    SELECT NEW.tenant_id, v_order_id, oi.id, oi.product_id, v_default_location, oi.quantity, p.stock_unit
    FROM public.order_items oi
    JOIN public.products p ON p.id = oi.product_id AND p.tenant_id = NEW.tenant_id
    WHERE oi.order_id = v_order_id AND oi.product_id = NEW.product_id
    ON CONFLICT (order_item_id) DO NOTHING;
    RETURN NEW;
END
$function$;

-- _totem_payment_transition_guard() md5_normalized=4d8bd23d795176b5ab15721b46ac8d78 md5_raw=4d8bd23d795176b5ab15721b46ac8d78 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=4d8bd23d795176b5ab15721b46ac8d78 prod_md5_raw=4d8bd23d795176b5ab15721b46ac8d78 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._totem_payment_transition_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF OLD.totem_device_id IS NOT NULL AND NEW.payment_status IS DISTINCT FROM OLD.payment_status
    AND NEW.payment_status='PAID'
    AND current_setting('dc.totem_approve_order',true) IS DISTINCT FROM OLD.id::text THEN
   RAISE EXCEPTION 'TOTEM_PAYMENT_FORBIDDEN: use o fluxo de aprovação do servidor.' USING ERRCODE='42501';
 END IF;
 IF OLD.totem_device_id IS NOT NULL AND OLD.payment_status<>'PAID' AND NEW.status NOT IN ('PENDING','CANCELLED')
    AND current_setting('dc.totem_approve_order',true) IS DISTINCT FROM OLD.id::text THEN
   RAISE EXCEPTION 'TOTEM_PAYMENT_REQUIRED' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $function$;

-- _tv_notify_refresh() md5_normalized=1f62908789263777a284637ef4c74a69 md5_raw=1f62908789263777a284637ef4c74a69 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=1f62908789263777a284637ef4c74a69 prod_md5_raw=1f62908789263777a284637ef4c74a69 prod_has_cr=false
CREATE OR REPLACE FUNCTION public._tv_notify_refresh()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE tenant uuid; device record; revoked_device uuid;
BEGIN
 tenant:=CASE WHEN TG_OP='DELETE' THEN OLD.tenant_id ELSE NEW.tenant_id END;
 IF TG_TABLE_NAME='tv_devices' THEN revoked_device:=NEW.id; END IF;
 FOR device IN SELECT token_hash FROM public.tv_devices WHERE tenant_id=tenant AND (revoked_at IS NULL OR id=revoked_device) LOOP
  PERFORM realtime.send('{}'::jsonb,'refresh','tv-'||device.token_hash,false);
 END LOOP;
 RETURN NULL;
END $function$;

-- _upsell_order_changed() md5_normalized=5f28f75c9179d064c9e372580d3005df md5_raw=5f28f75c9179d064c9e372580d3005df has_cr=false acl={postgres=X/postgres} prod_md5_normalized=5f28f75c9179d064c9e372580d3005df prod_md5_raw=5f28f75c9179d064c9e372580d3005df prod_has_cr=false
CREATE OR REPLACE FUNCTION public._upsell_order_changed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF public._upsell_completed(NEW.status,NEW.payment_status) OR
    (TG_OP='UPDATE' AND public._upsell_completed(OLD.status,OLD.payment_status)) THEN
  IF EXISTS(SELECT 1 FROM public.upsell_settings WHERE tenant_id=NEW.tenant_id AND enabled) OR
     EXISTS(SELECT 1 FROM public.upsell_rank_cache WHERE tenant_id=NEW.tenant_id) THEN
   INSERT INTO public.upsell_rank_cache(tenant_id,dirty) VALUES(NEW.tenant_id,true)
   ON CONFLICT(tenant_id) DO UPDATE SET dirty=true;
  END IF;
 END IF;
 RETURN NEW;
END $function$;

-- cancel_totem_payment(text,uuid) md5_normalized=8b3276067003fdf69e33a5fcef4a33ab md5_raw=8b3276067003fdf69e33a5fcef4a33ab has_cr=false acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres} prod_md5_normalized=8b3276067003fdf69e33a5fcef4a33ab prod_md5_raw=8b3276067003fdf69e33a5fcef4a33ab prod_has_cr=false
CREATE OR REPLACE FUNCTION public.cancel_totem_payment(p_token text, p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_device uuid;v_tenant uuid;v_label text;v_row public.totem_payment_attempts%ROWTYPE;
BEGIN
 SELECT d.o_device,d.o_tenant,d.o_label INTO v_device,v_tenant,v_label FROM public._totem_device_ok(p_token) d;
 PERFORM 1 FROM public.orders WHERE id=p_order_id AND tenant_id=v_tenant AND totem_device_id=v_device FOR UPDATE;
 SELECT * INTO v_row FROM public.totem_payment_attempts
 WHERE order_id=p_order_id AND device_id=v_device AND tenant_id=v_tenant FOR UPDATE;
 IF v_row.id IS NULL THEN RAISE EXCEPTION 'TOTEM_ORDER_NOT_FOUND' USING ERRCODE='42501'; END IF;
 IF v_row.status='approved' THEN RAISE EXCEPTION 'TOTEM_ALREADY_PAID' USING ERRCODE='42501'; END IF;
 UPDATE public.totem_payment_attempts SET status='cancelled',updated_at=now() WHERE id=v_row.id AND status='awaiting';
 UPDATE public.orders SET status='CANCELLED',updated_at=now() WHERE id=p_order_id AND payment_status<>'PAID' AND status<>'CANCELLED';
 RETURN jsonb_build_object('ok',true);
END $function$;

-- check_customer_self_update() md5_normalized=c3b028a2340e999311f7bb29f9037252 md5_raw=c3b028a2340e999311f7bb29f9037252 has_cr=false acl=NULL prod_md5_normalized=c3b028a2340e999311f7bb29f9037252 prod_md5_raw=c3b028a2340e999311f7bb29f9037252 prod_has_cr=false
CREATE OR REPLACE FUNCTION public.check_customer_self_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_is_internal_checkout BOOLEAN;
BEGIN
    -- Verifica se a atualização foi disparada pelo contexto interno autorizado do process_checkout_atomic
    v_is_internal_checkout := (current_setting('app.internal_customer_update', true) = 'true');

    -- Contexto A: Atualização interna do checkout
    IF v_is_internal_checkout THEN
        -- No checkout interno, id, tenant_id e user_id ainda devem permanecer estritamente consistentes
        IF NEW.id <> OLD.id OR NEW.tenant_id <> OLD.tenant_id THEN
            RAISE EXCEPTION 'Operação interna inválida: id e tenant_id do cliente não podem ser alterados.';
        END IF;
        -- Se o customer já tinha user_id vinculado, não pode ser reassociado a outro user_id
        IF OLD.user_id IS NOT NULL AND NEW.user_id IS DISTINCT FROM OLD.user_id THEN
            RAISE EXCEPTION 'Operação interna inválida: cliente já vinculado a outro usuário.';
        END IF;
        -- Não permite alterar origin no checkout para clientes já existentes
        IF NEW.origin IS DISTINCT FROM OLD.origin THEN
            RAISE EXCEPTION 'Operação interna inválida: origin do cliente não pode ser alterado após criação.';
        END IF;
        RETURN NEW;
    END IF;

    -- Contexto B: Alteração direta de perfil pelo próprio cliente via API (auth.uid() = OLD.user_id)
    -- Garante que o cliente NÃO consiga alterar: id, tenant_id, user_id, total_orders, ltv_amount, datas, origin e updated_at
    IF auth.uid() IS NOT NULL AND OLD.user_id = auth.uid() AND NOT public.has_tenant_role(auth.uid(), OLD.tenant_id, ARRAY['OWNER', 'MANAGER']) THEN
        IF NEW.id <> OLD.id OR 
           NEW.tenant_id <> OLD.tenant_id OR 
           NEW.user_id IS DISTINCT FROM OLD.user_id OR 
           NEW.total_orders <> OLD.total_orders OR 
           NEW.ltv_amount <> OLD.ltv_amount OR 
           NEW.first_order_date IS DISTINCT FROM OLD.first_order_date OR 
           NEW.last_order_date IS DISTINCT FROM OLD.last_order_date OR 
           NEW.created_at <> OLD.created_at OR
           NEW.updated_at IS DISTINCT FROM OLD.updated_at OR
           NEW.origin IS DISTINCT FROM OLD.origin THEN
            RAISE EXCEPTION 'Apenas informações pessoais permitidas (nome, telefone e e-mail) podem ser atualizadas pelo cliente.';
        END IF;
    END IF;
    RETURN NEW;
END;
$function$;

-- expire_unpaid_online_orders() md5_normalized=892cd8e0440aa66cf93d99abb4037d50 md5_raw=892cd8e0440aa66cf93d99abb4037d50 has_cr=false acl={postgres=X/postgres,service_role=X/postgres} prod_md5_normalized=892cd8e0440aa66cf93d99abb4037d50 prod_md5_raw=892cd8e0440aa66cf93d99abb4037d50 prod_has_cr=false
CREATE OR REPLACE FUNCTION public.expire_unpaid_online_orders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE o public.orders; n integer:=0;
BEGIN
 FOR o IN SELECT * FROM public.orders x WHERE x.awaiting_online_payment
 AND x.status NOT IN ('CANCELLED','DELIVERED') AND x.payment_status NOT IN ('PAID','REFUNDED')
 AND NOT EXISTS(SELECT 1 FROM public.order_payments p WHERE p.order_id=x.id AND p.status='paid')
 AND (x.created_at<now()-interval '60 minutes' OR EXISTS(
 SELECT 1 FROM public.order_payments p WHERE p.order_id=x.id AND p.status IN ('failed','expired')))
 ORDER BY x.id FOR UPDATE SKIP LOCKED LOOP
   UPDATE public.orders SET status='CANCELLED',notes=concat_ws(' | ',nullif(notes,''),'Pagamento não concluído'),updated_at=now() WHERE id=o.id;
   PERFORM public._restock_order_items(o.id,'Sistema');
   INSERT INTO public.order_status_history(order_id,status,note,changed_by) VALUES(o.id,'CANCELLED','Pagamento não concluído','Sistema');
   PERFORM public.log_audit_event('ONLINE_PAYMENT_EXPIRED','orders','Pagamento não concluído',o.id::text,o.status,'CANCELLED',o.tenant_id);
   n:=n+1;
 END LOOP;
 RETURN n;
END $function$;

-- guard_online_payment_status() md5_normalized=4ffa4bf986afe16cbface95f161a946f md5_raw=4ffa4bf986afe16cbface95f161a946f has_cr=false acl={postgres=X/postgres} prod_md5_normalized=4ffa4bf986afe16cbface95f161a946f prod_md5_raw=4ffa4bf986afe16cbface95f161a946f prod_has_cr=false
CREATE OR REPLACE FUNCTION public.guard_online_payment_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.payment_status IS DISTINCT FROM OLD.payment_status AND EXISTS(
  SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id) THEN
  IF current_setting('role',true) IS DISTINCT FROM 'service_role' AND NOT (
 NEW.payment_status='PAID' AND public._pr_b_staff(OLD.tenant_id,ARRAY['OWNER','MANAGER']) AND EXISTS(
 SELECT 1 FROM public.order_payments p WHERE p.order_id=OLD.id AND p.tenant_id=OLD.tenant_id
 AND p.provider IN ('manual_pix','infinitepay') AND p.status='paid' AND p.paid_at IS NOT NULL)) THEN
   RAISE EXCEPTION 'Use a confirmação segura do pagamento.' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END; $function$;

-- guard_order_module_enabled() md5_normalized=860ebc620a38724614f2328492a578a0 md5_raw=860ebc620a38724614f2328492a578a0 has_cr=false acl={postgres=X/postgres} prod_md5_normalized=860ebc620a38724614f2328492a578a0 prod_md5_raw=860ebc620a38724614f2328492a578a0 prod_has_cr=false
CREATE OR REPLACE FUNCTION public.guard_order_module_enabled()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF TG_OP = 'UPDATE'
     AND NEW.fulfillment_type IS NOT DISTINCT FROM OLD.fulfillment_type
     AND NEW.origin IS NOT DISTINCT FROM OLD.origin THEN
    RETURN NEW;
  END IF;
  IF NEW.origin = 'pos' THEN
    PERFORM public.assert_tenant_module_enabled(NEW.tenant_id, 'pos');
  ELSIF NEW.fulfillment_type = 'DELIVERY' THEN
    PERFORM public.assert_tenant_module_enabled(NEW.tenant_id, 'delivery');
  ELSIF NEW.fulfillment_type = 'PICKUP' THEN
    PERFORM public.assert_tenant_module_enabled(NEW.tenant_id, 'pickup');
  ELSIF NEW.fulfillment_type = 'DINE_IN' THEN
    PERFORM public.assert_tenant_module_enabled(NEW.tenant_id, 'dine_in');
  END IF;
  RETURN NEW;
END;
$function$;

-- kitchen_set_order_status(uuid,text) md5_normalized=fa82a74972d688d39101d2b5362e11c3 md5_raw=fa82a74972d688d39101d2b5362e11c3 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5_normalized=fa82a74972d688d39101d2b5362e11c3 prod_md5_raw=fa82a74972d688d39101d2b5362e11c3 prod_has_cr=false
CREATE OR REPLACE FUNCTION public.kitchen_set_order_status(p_order_id uuid, p_to text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_o RECORD; v_t uuid; v_to text := upper(btrim(COALESCE(p_to, ''))); v_actor text; d public.kitchen_devices;
BEGIN
  PERFORM public._salon_lock_tenant((SELECT o.tenant_id FROM public.orders o WHERE o.id=p_order_id AND o.fulfillment_type='DINE_IN'));
    PERFORM public._assert_online_payment_ready(p_order_id);
    SELECT id, tenant_id, status INTO v_o FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501'; END IF;
    BEGIN
    PERFORM public._assert_online_payment_ready(p_order_id);
        v_t := public._kitchen_resolve_tenant(v_o.tenant_id);
    EXCEPTION WHEN others THEN
        IF SQLERRM LIKE 'KITCHEN_%' THEN RAISE; END IF;
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END;
    IF v_t <> v_o.tenant_id THEN RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501'; END IF;
    IF v_o.status = v_to THEN
        RETURN jsonb_build_object('order_id', p_order_id, 'previous_status', v_o.status, 'status', v_o.status, 'unchanged', true);
    END IF;
    IF NOT ((v_o.status, v_to) IN (('CONFIRMED','PREPARING'), ('PREPARING','READY'))) THEN
        RAISE EXCEPTION 'TRANSITION_FORBIDDEN: a cozinha não pode mudar o pedido de % para %.', v_o.status, v_to USING ERRCODE = '42501';
    END IF;
    IF COALESCE((auth.jwt() ->> 'is_anonymous')::boolean, false) THEN
        d := public._kitchen_device_of_caller(); v_actor := 'Cozinha — ' || d.name;
    ELSE
        SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') || ' (' || public._tenant_role_of_caller(v_t) || ') · Cozinha' INTO v_actor
        FROM public.users u WHERE u.id = auth.uid();
    END IF;
    UPDATE public.orders SET status = v_to, updated_at = now() WHERE id = p_order_id;
    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (p_order_id, v_to, CASE WHEN v_to = 'READY' THEN 'Pronto (Tela da Cozinha)' ELSE 'Em preparo (Tela da Cozinha)' END, COALESCE(v_actor, 'Cozinha'));
    RETURN jsonb_build_object('order_id', p_order_id, 'previous_status', v_o.status, 'status', v_to, 'unchanged', false);
END;
$function$;

-- pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text) md5_normalized=2ad622d8e99c97c013b66456b480ae55 md5_raw=2ad622d8e99c97c013b66456b480ae55 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5_normalized=ausente prod_md5_raw=ausente prod_has_cr=ausente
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
$function$;

-- process_pos_sale_atomic(uuid,jsonb,text,text,text,uuid,text,uuid,text) md5_normalized=039b03f37f8bed5831b2ca77a131b8e6 md5_raw=039b03f37f8bed5831b2ca77a131b8e6 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5_normalized=039b03f37f8bed5831b2ca77a131b8e6 prod_md5_raw=039b03f37f8bed5831b2ca77a131b8e6 prod_has_cr=false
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
$function$;

-- update_order_payment_status(uuid,text,text) md5_normalized=5cdcc5487d38f20dbd2ccecbe046e999 md5_raw=5cdcc5487d38f20dbd2ccecbe046e999 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5_normalized=5cdcc5487d38f20dbd2ccecbe046e999 prod_md5_raw=b34cdc9c33788b252ca85d01ce93bae6 prod_has_cr=true
CREATE OR REPLACE FUNCTION public.update_order_payment_status(p_order_id uuid, p_new_payment_status text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_order RECORD;
    v_role TEXT;
    v_new TEXT := upper(btrim(COALESCE(p_new_payment_status, '')));
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: autenticação necessária.' USING ERRCODE = '42501';
    END IF;
    IF v_new NOT IN ('PAID','REFUNDED') THEN
        RAISE EXCEPTION 'INVALID_PAYMENT_STATUS: só é possível marcar PAID ou REFUNDED.';
    END IF;
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;
    v_role := public._tenant_role_of_caller(v_order.tenant_id);
    IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','CASHIER') THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;
    IF v_new = 'PAID' THEN
        IF v_order.payment_status NOT IN ('PENDING','PAYMENT_ON_DELIVERY') THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: pagamento em % não pode ir para PAID.', v_order.payment_status;
        END IF;
        IF v_order.status = 'CANCELLED' THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: pedido cancelado não pode ser marcado como pago.';
        END IF;
    ELSE -- REFUNDED
        IF v_role NOT IN ('OWNER','MANAGER') THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: somente OWNER/MANAGER registram estorno.' USING ERRCODE = '42501';
        END IF;
        IF v_order.payment_status <> 'PAID' THEN
            RAISE EXCEPTION 'PAYMENT_TRANSITION_FORBIDDEN: só pagamento PAID pode ser estornado.';
        END IF;
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'NOTE_REQUIRED: informe o motivo do estorno.';
        END IF;
    END IF;
    UPDATE public.orders SET payment_status = v_new, updated_at = now() WHERE id = p_order_id;
    IF v_note IS NOT NULL THEN
        PERFORM public.log_audit_event('ORDER_PAYMENT_NOTE', 'orders', left(v_note, 500), p_order_id::text,
                                       v_order.payment_status, v_new, v_order.tenant_id);
    END IF;
    RETURN jsonb_build_object('order_id', p_order_id, 'previous_payment_status', v_order.payment_status,
                              'payment_status', v_new);
END;
$function$;

-- update_order_status(uuid,text,text) md5_normalized=4a04d1e35705618824ca72528f1768b4 md5_raw=4a04d1e35705618824ca72528f1768b4 has_cr=false acl={postgres=X/postgres,authenticated=X/postgres} prod_md5_normalized=4a04d1e35705618824ca72528f1768b4 prod_md5_raw=4a04d1e35705618824ca72528f1768b4 prod_has_cr=false
CREATE OR REPLACE FUNCTION public.update_order_status(p_order_id uuid, p_new_status text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_order RECORD;
    v_role TEXT;
    v_new TEXT := upper(btrim(COALESCE(p_new_status, '')));
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
    v_actor TEXT;
    v_ok BOOLEAN := false;
    v_restocked INT := 0;
BEGIN
  PERFORM public._salon_lock_tenant((SELECT o.tenant_id FROM public.orders o WHERE o.id=p_order_id AND o.fulfillment_type='DINE_IN'));
    PERFORM public._assert_online_payment_ready(p_order_id);
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: autenticação necessária.' USING ERRCODE = '42501';
    END IF;
    IF v_new NOT IN ('PENDING','CONFIRMED','PREPARING','READY','WAITING_FOR_DRIVER','OUT_FOR_DELIVERY','DELIVERED','CANCELLED') THEN
        RAISE EXCEPTION 'INVALID_STATUS: status "%" inválido.', p_new_status;
    END IF;
    IF v_note IS NOT NULL AND length(v_note) > 500 THEN
        RAISE EXCEPTION 'INVALID_NOTE: nota com mais de 500 caracteres.';
    END IF;

    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;

    IF v_new='OUT_FOR_DELIVERY' AND v_order.fulfillment_type='DELIVERY' THEN
        RAISE EXCEPTION 'PICKUP_CODE_REQUIRED: peça o código ao entregador e confirme a retirada.';
    END IF;
    v_role := public._tenant_role_of_caller(v_order.tenant_id);
    IF v_role='KITCHEN' THEN RETURN public.kitchen_set_order_status(p_order_id,v_new); END IF;
    IF NOT public.has_store_permission(v_order.tenant_id,CASE WHEN v_role='WAITER' THEN 'waiter' WHEN v_role='DELIVERY_MANAGER' THEN 'dispatch_orders' ELSE 'manage_orders' END) THEN
      RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE='42501';
    END IF;

    IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','OPERATOR','CASHIER','DELIVERY_MANAGER','WAITER') THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE = '42501';
    END IF;

    IF v_role='WAITER' AND (v_order.fulfillment_type<>'DINE_IN' OR NOT public._waiter_serves_tab(v_order.tab_id,auth.uid())) THEN
      RAISE EXCEPTION 'ORDER_NOT_FOUND: pedido não encontrado.' USING ERRCODE='42501';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='DELIVERED' AND v_order.status<>'OUT_FOR_DELIVERY' THEN
        RAISE EXCEPTION 'INVALID_STATE: Aguardando balcão. O pedido precisa ser servido antes da entrega.';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='DELIVERED' AND EXISTS(SELECT 1 FROM public.salon_order_delivery_codes c WHERE c.order_id=v_order.id AND c.confirmed_at IS NULL) THEN
        RAISE EXCEPTION 'DELIVERY_CODE_REQUIRED: informe o código de 4 dígitos do cliente para confirmar a entrega.';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='OUT_FOR_DELIVERY' AND v_role='WAITER' THEN
        RAISE EXCEPTION 'TRANSITION_FORBIDDEN: somente o balcão pode servir o pedido.' USING ERRCODE='42501';
    END IF;
    IF v_order.fulfillment_type='DINE_IN' AND v_new='OUT_FOR_DELIVERY' AND v_order.status<>'READY' THEN
        RAISE EXCEPTION 'INVALID_STATE: somente um pedido pronto pode ser servido pelo balcão.';
    END IF;
    IF v_order.status = 'CANCELLED' THEN
        RAISE EXCEPTION 'ORDER_CANCELLED_IS_FINAL: pedido cancelado não pode ser reaberto.' USING ERRCODE = '42501';
    END IF;
    IF v_order.status = v_new THEN
        RAISE EXCEPTION 'STATUS_UNCHANGED: o pedido já está em %.', v_new;
    END IF;

    IF v_new = 'CANCELLED' THEN
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'NOTE_REQUIRED: informe o motivo do cancelamento.';
        END IF;
        IF v_role IN ('OWNER','MANAGER') THEN
            v_ok := true;
        ELSIF v_role IN ('OPERATOR','CASHIER') AND v_order.status IN ('PENDING','CONFIRMED') THEN
            v_ok := true;
        END IF;
    ELSIF public._status_rank(v_new) > public._status_rank(v_order.status) THEN
        IF v_role IN ('OWNER','MANAGER') THEN
            v_ok := true;
        ELSIF v_role IN ('OPERATOR','CASHIER') THEN
            v_ok := (v_order.status, v_new) IN (('PENDING','CONFIRMED'), ('CONFIRMED','PREPARING'), ('PREPARING','READY'))
                 OR (v_order.status = 'READY' AND v_new = 'WAITING_FOR_DRIVER' AND v_order.fulfillment_type = 'DELIVERY')
                 OR (v_order.status = 'READY' AND v_new = 'DELIVERED' AND v_order.fulfillment_type = 'PICKUP')
                 OR (v_order.fulfillment_type='DINE_IN' AND (v_order.status,v_new) IN (('READY','OUT_FOR_DELIVERY'),('OUT_FOR_DELIVERY','DELIVERED')));
        ELSIF v_role='WAITER' THEN
            v_ok := v_order.fulfillment_type='DINE_IN' AND (v_order.status,v_new) IN (('READY','OUT_FOR_DELIVERY'),('OUT_FOR_DELIVERY','DELIVERED'));
        ELSIF v_role = 'DELIVERY_MANAGER' THEN
            v_ok := (v_order.status, v_new) IN (('WAITING_FOR_DRIVER','OUT_FOR_DELIVERY'), ('OUT_FOR_DELIVERY','DELIVERED'));
        END IF;
    END IF;
    -- retrocesso de status nunca é permitido

    IF NOT v_ok THEN
        RAISE EXCEPTION 'TRANSITION_FORBIDDEN: papel % não pode mudar o pedido de % para %.', v_role, v_order.status, v_new
            USING ERRCODE = '42501';
    END IF;

    -- 1600: entrega marcada pela loja sem código do cliente = override manual com motivo e auditoria.
    IF v_new = 'DELIVERED' AND v_order.fulfillment_type = 'DELIVERY' THEN
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'NOTE_REQUIRED: informe o motivo para concluir a entrega sem o código do cliente.';
        END IF;
        PERFORM public.log_audit_event('DELIVERY_OVERRIDE_NO_CODE', 'orders', 'Entrega concluída pela loja sem código: ' || v_note,
            p_order_id::text, v_order.status::text, 'DELIVERED', v_order.tenant_id);
    END IF;
    -- 2100: retirada com fila de chegada ativa: concluir sem o código do cliente = override com motivo e auditoria.
    IF v_new = 'DELIVERED' AND v_order.fulfillment_type = 'PICKUP'
       AND EXISTS (SELECT 1 FROM public.pickup_arrivals a WHERE a.order_id = p_order_id AND a.handed_over_at IS NULL) THEN
        IF v_note IS NULL THEN
            RAISE EXCEPTION 'PICKUP_CODE_REQUIRED: confirme a retirada com o código do cliente (ou informe o motivo).';
        END IF;
        PERFORM public.log_audit_event('PICKUP_OVERRIDE_NO_CODE', 'orders', 'Retirada concluída sem código: ' || v_note,
            p_order_id::text, v_order.status::text, 'DELIVERED', v_order.tenant_id);
    END IF;
    SELECT COALESCE(NULLIF(u.name, ''), u.email, 'Equipe') INTO v_actor FROM public.users u WHERE u.id = auth.uid();
    v_actor := COALESCE(v_actor, 'Equipe') || ' (' || v_role || ')';

    UPDATE public.orders SET status = v_new, updated_at = now(),
        delivered_at = CASE WHEN v_new = 'DELIVERED' THEN now() ELSE delivered_at END,
        picked_up_at = CASE WHEN v_new = 'OUT_FOR_DELIVERY' THEN COALESCE(picked_up_at, now()) ELSE picked_up_at END
    WHERE id = p_order_id;
    -- 1600: saída marcada pela loja também gera o código de entrega do cliente.
    IF v_new = 'OUT_FOR_DELIVERY' AND v_order.fulfillment_type='DELIVERY' THEN
        UPDATE public.order_handoff_codes SET pickup_confirmed_at = COALESCE(pickup_confirmed_at, now()),
               delivery_code = COALESCE(delivery_code, public._handoff_code()) WHERE order_id = p_order_id;
    END IF;

    IF v_new = 'CANCELLED' THEN
        v_restocked := public._restock_order_items(p_order_id, v_actor);
    END IF;

    INSERT INTO public.order_status_history (order_id, status, note, changed_by)
    VALUES (p_order_id, v_new, COALESCE(v_note, 'Status alterado para ' || v_new), v_actor);

    RETURN jsonb_build_object('order_id', p_order_id, 'previous_status', v_order.status, 'status', v_new,
                              'restocked_products', v_restocked);
END;
$function$;

-- ---------- E. COLUNAS/CONSTRAINTS DAS TABELAS DE ESTORNO (iguais em staging e produção) ----------
-- TABLE public.coupon_redemptions
--   id uuid NOT NULL DEFAULT gen_random_uuid()
--   tenant_id uuid NOT NULL
--   coupon_id uuid NOT NULL
--   order_id uuid NOT NULL
--   customer_id uuid
--   channel character varying(8) NOT NULL
--   applied_by uuid
--   discount_amount numeric(10,2) NOT NULL
--   status character varying(16) NOT NULL DEFAULT 'APPLIED'::character varying
--   applied_at timestamp with time zone NOT NULL DEFAULT now()
--   reversed_at timestamp with time zone
--   reversal_reason character varying(32)
--   reapplied_count integer NOT NULL DEFAULT 0
--   coupon_redemptions_applied_by_fkey FOREIGN KEY (applied_by) REFERENCES users(id) ON DELETE SET NULL
--   coupon_redemptions_channel_check CHECK (((channel)::text = ANY ((ARRAY['ONLINE'::character varying, 'POS'::character varying])::text[])))
--   coupon_redemptions_coupon_fk FOREIGN KEY (tenant_id, coupon_id) REFERENCES coupons(tenant_id, id)
--   coupon_redemptions_customer_fk FOREIGN KEY (tenant_id, customer_id) REFERENCES customers(tenant_id, id) ON DELETE SET NULL (customer_id)
--   coupon_redemptions_discount_amount_check CHECK ((discount_amount >= (0)::numeric))
--   coupon_redemptions_order_fk FOREIGN KEY (tenant_id, order_id) REFERENCES orders(tenant_id, id)
--   coupon_redemptions_order_key UNIQUE (order_id)
--   coupon_redemptions_pkey PRIMARY KEY (id)
--   coupon_redemptions_reapplied_count_check CHECK ((reapplied_count >= 0))
--   coupon_redemptions_reversal_reason_check CHECK (((reversal_reason IS NULL) OR ((reversal_reason)::text = ANY ((ARRAY['ORDER_CANCELLED'::character varying, 'ORDER_REFUNDED'::character varying])::text[]))))
--   coupon_redemptions_reversed_consistency CHECK ((((status)::text = 'REVERSED'::text) = (reversed_at IS NOT NULL)))
--   coupon_redemptions_status_check CHECK (((status)::text = ANY ((ARRAY['APPLIED'::character varying, 'REVERSED'::character varying])::text[])))
--   coupon_redemptions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
-- TABLE public.stock_reservations
--   id uuid NOT NULL DEFAULT gen_random_uuid()
--   tenant_id uuid NOT NULL
--   order_id uuid NOT NULL
--   order_item_id uuid NOT NULL
--   product_id uuid NOT NULL
--   location_id uuid NOT NULL
--   quantity numeric(14,3) NOT NULL
--   unit character varying(2) NOT NULL
--   status character varying(12) NOT NULL DEFAULT 'ACTIVE'::character varying
--   created_at timestamp with time zone NOT NULL DEFAULT now()
--   closed_at timestamp with time zone
--   stock_reservations_item_fk FOREIGN KEY (order_item_id) REFERENCES order_items(id) ON DELETE CASCADE
--   stock_reservations_location_fk FOREIGN KEY (tenant_id, location_id) REFERENCES stock_locations(tenant_id, id) ON DELETE RESTRICT
--   stock_reservations_order_fk FOREIGN KEY (tenant_id, order_id) REFERENCES orders(tenant_id, id) ON DELETE CASCADE
--   stock_reservations_order_item_id_key UNIQUE (order_item_id)
--   stock_reservations_pkey PRIMARY KEY (id)
--   stock_reservations_product_fk FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id) ON DELETE RESTRICT
--   stock_reservations_quantity_check CHECK ((quantity > (0)::numeric))
--   stock_reservations_status_check CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'RELEASED'::character varying, 'CONVERTED'::character varying])::text[])))
--   stock_reservations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
--   stock_reservations_unit_check CHECK (((unit)::text = ANY ((ARRAY['un'::character varying, 'kg'::character varying, 'g'::character varying, 'l'::character varying, 'ml'::character varying])::text[])))
-- TABLE public.inventory_movements
--   id uuid NOT NULL DEFAULT gen_random_uuid()
--   tenant_id uuid NOT NULL
--   product_id uuid NOT NULL
--   product_name character varying(255) NOT NULL
--   quantity numeric(14,3) NOT NULL
--   type character varying(32) NOT NULL
--   reference_id character varying(64)
--   reason text NOT NULL
--   previous_stock numeric(14,3) NOT NULL
--   new_stock numeric(14,3) NOT NULL
--   created_by_name character varying(255) NOT NULL
--   created_at timestamp with time zone NOT NULL DEFAULT now()
--   location_id uuid
--   unit character varying(2) NOT NULL DEFAULT 'un'::character varying
--   actor_user_id uuid
--   supplier_reference text
--   lot_id uuid
--   order_id uuid
-- TABLE public.carousel_kit_order_consumptions
--   tenant_id uuid NOT NULL
--   order_id uuid NOT NULL
--   product_id uuid NOT NULL
--   quantity integer NOT NULL
--   restored_at timestamp with time zone
--   carousel_kit_order_consumptions_pkey PRIMARY KEY (order_id, product_id)
--   carousel_kit_order_consumptions_quantity_check CHECK ((quantity > 0))
--   carousel_kit_order_consumptions_tenant_id_order_id_fkey FOREIGN KEY (tenant_id, order_id) REFERENCES orders(tenant_id, id)
--   carousel_kit_order_consumptions_tenant_id_product_id_fkey FOREIGN KEY (tenant_id, product_id) REFERENCES products(tenant_id, id)
-- FIM DO ANEXO E15
