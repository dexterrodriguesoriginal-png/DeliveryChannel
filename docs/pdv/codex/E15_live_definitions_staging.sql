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

