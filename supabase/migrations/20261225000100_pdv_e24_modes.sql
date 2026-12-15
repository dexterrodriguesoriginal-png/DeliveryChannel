BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e29_restore') IS NULL OR to_regclass('private.pdv_settled_movements') IS NULL
 OR EXISTS(SELECT FROM unnest(ARRAY['dining_tab_tables', 'dining_tables', 'dining_tabs', 'order_items', 'order_payments', 'orders', 'pdv_cash_movements', 'pdv_cash_sessions', 'pdv_devices', 'pdv_registers', 'pdv_sale_payments', 'tab_events', 'tab_payments', 'tab_pix_charges', 'tab_sessions', 'tenant_modules', 'waiter_calls']) x WHERE to_regclass('public.'||x) IS NULL)
 OR EXISTS(SELECT FROM unnest(ARRAY['_dine_in_config(uuid)', '_dining_tabs_close_sessions()', '_garcom_v3_tab_guard()', '_online_payment_transition_guard()', '_pdv_cash_expected(uuid)', '_pdv_cash_lock(text,text)', '_pdv_cash_movements_immutable()', '_pdv_cash_session_json(uuid)', '_pdv_cash_settings(uuid)', '_pdv_consume(uuid,text,numeric,text,uuid)', '_pdv_device_by_token(text)', '_pdv_e17_card(pdv_cash_sessions)', '_pdv_operator_name(uuid,uuid)', '_pdv_sale_payments_immutable()', '_pdv_v2_enabled(uuid)', '_salon_lock_tenant(uuid)', '_salon_tab_for_table(uuid)', '_store_role_defaults(text)', '_store_user_permission(uuid,uuid,text)', '_tab_can_collect(uuid,uuid)', '_tab_total_cents(uuid,uuid)', '_table_active_tab(uuid,uuid)', '_tenant_role_of_caller(uuid)', 'cancel_tab_pix(uuid,uuid)', 'close_tab(uuid,jsonb)', 'confirm_order_payment(uuid,jsonb,uuid)', 'confirm_tab_pix(uuid,jsonb)', 'e23_channel(uuid,uuid,uuid,text,text)', 'get_dine_in_order_table_labels(uuid,uuid[])', 'get_tab_pix_charge(uuid,uuid)', 'guard_online_payment_status()', 'has_store_permission(uuid,text)', 'list_payments_to_confirm(uuid)', 'log_audit_event(character varying,character varying,text,character varying,text,text,uuid)', 'pdv_cash_movement(text,text,numeric,text,text,uuid,text)', 'pdv_cash_session_detail(uuid,uuid)', 'pdv_close_cash_session(text,jsonb,text,text)', 'pdv_grant_approval(text,text,numeric,text,text)', 'pdv_my_cash_summary(text)', 'pdv_pending_pix(text)', 'pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)', 'report_cash(uuid,timestamp with time zone,timestamp with time zone,jsonb)', 'report_sales(uuid,timestamp with time zone,timestamp with time zone,jsonb)', 'reserve_tab_pix(uuid,uuid)', 'reserve_tab_receipt(uuid,uuid,text)', 'reserve_tab_receipt(uuid,uuid)', 'staff_open_tab(uuid)', 'staff_submit_table_round(uuid,jsonb,uuid)', 'update_order_payment_status(uuid,text,text)', 'update_order_status(uuid,text,text)', 'pdv_cash_access(uuid)', 'report_profitability(uuid,timestamptz,timestamptz,jsonb)']) x WHERE to_regprocedure('public.'||x) IS NULL)
 OR to_regclass('private.pdv_e24_restore') IS NOT NULL OR to_regclass('public.pdv_tab_receipts') IS NOT NULL
 OR EXISTS(SELECT FROM pg_proc WHERE pronamespace::regnamespace::text||'.'||proname=ANY(ARRAY['private.e24_immutable', 'private.e24_bills', 'public.pdv_list_receivables', 'public.pdv_receipt', 'public.pdv_receipt_summary', 'private.e24_receive', 'public.pdv_receive_tab', 'public.pdv_receive_order', 'public.pdv_receipts_detail']))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;
CREATE TABLE private.pdv_e24_restore(signature text PRIMARY KEY, digest text NOT NULL);
REVOKE ALL ON private.pdv_e24_restore FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE public.pdv_tab_receipts(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL, session_id uuid NOT NULL, operator_id uuid NOT NULL,
 tab_id uuid UNIQUE, order_id uuid UNIQUE REFERENCES public.orders(id),
 total numeric(12,2) NOT NULL CHECK(total>0), service_fee numeric(12,2) NOT NULL,
 label text NOT NULL, payments jsonb NOT NULL, client_key uuid NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(num_nonnulls(tab_id,order_id)=1), UNIQUE(tenant_id,client_key),
 FOREIGN KEY(tenant_id,session_id) REFERENCES public.pdv_cash_sessions(tenant_id,id),
 FOREIGN KEY(tenant_id,tab_id) REFERENCES public.dining_tabs(tenant_id,id)
);
CREATE INDEX pdv_tab_receipts_session ON public.pdv_tab_receipts(session_id);
ALTER TABLE public.pdv_tab_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pdv_tab_receipts FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.pdv_tab_receipts TO authenticated;
CREATE POLICY receipt_read ON public.pdv_tab_receipts FOR SELECT TO authenticated
 USING ((public.pdv_cash_access(tenant_id)->>'view')::boolean);

CREATE FUNCTION private.e24_immutable() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN RAISE EXCEPTION 'IMMUTABLE'; END $$;
CREATE TRIGGER receipt_guard BEFORE UPDATE OR DELETE OR TRUNCATE ON public.pdv_tab_receipts
 FOR EACH STATEMENT EXECUTE FUNCTION private.e24_immutable();

CREATE FUNCTION private.e24_bills(t uuid, mode_key text, target uuid, q text)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 WITH bills AS (
 SELECT d.id,d.opened_at,d.status,d.guests,d.card_number,m.label,
   substring(btrim(u.name) from '^[[:alpha:]-]+') short_name,
   public._tab_total_cents(t,d.id)::bigint total,
   (SELECT coalesce(sum(o.subtotal),0)*100 FROM public.orders o WHERE o.tenant_id=t
     AND o.tab_id=d.id AND o.fulfillment_type='DINE_IN' AND o.status<>'CANCELLED') subtotal,
   EXISTS(SELECT FROM public.tab_pix_charges WHERE tenant_id=t AND tab_id=d.id AND status IN ('creating','pending')) pending,
   NULL::text agreed,d.mode channel
 FROM public.dining_tabs d JOIN public.dining_tables m ON m.tenant_id=t AND m.id=d.table_id
 LEFT JOIN public.users u ON u.id=d.waiter_id
 WHERE d.tenant_id=t AND (target IS NULL OR d.id=target)
 AND d.mode=CASE mode_key WHEN 'TABLE' THEN 'TABLE' WHEN 'TAB' THEN 'INDIVIDUAL' END
 AND d.status IN ('OPEN','BILL_REQUESTED','WAITER_AUTHORIZED','AWAITING_PAYMENT')
 UNION ALL
 SELECT o.id,o.created_at,o.status,NULL,o.order_number,'Pedido '||o.order_number,
 substring(btrim(o.customer_name) from '^[[:alpha:]-]+'),(o.total_amount*100)::bigint,o.subtotal*100,
 o.awaiting_online_payment,o.payment_method,o.fulfillment_type
 FROM public.orders o WHERE o.tenant_id=t AND (target IS NULL OR o.id=target)
 AND o.fulfillment_type=CASE mode_key WHEN 'ORDER' THEN 'PICKUP' WHEN 'DELIVERY' THEN 'DELIVERY' END
 AND o.origin<>'pos' AND o.status<>'CANCELLED'
 AND ((o.payment_status='PAYMENT_ON_DELIVERY' AND NOT o.awaiting_online_payment)
 OR (o.payment_status='PENDING' AND o.awaiting_online_payment))
 ), page AS (
 SELECT * FROM bills WHERE strpos(lower(concat_ws(' ',label,card_number,short_name)),lower(coalesce(btrim(q),'')))>0
 ORDER BY opened_at,id LIMIT 100
 )
 SELECT to_jsonb(b)||jsonb_build_object(
 'fee',CASE WHEN guests IS NULL THEN 0 ELSE total-subtotal END,
 'paid_pix',EXISTS(SELECT FROM public.tab_pix_charges c WHERE c.tenant_id=t AND c.tab_id=b.id
 AND b.guests IS NOT NULL AND c.status='paid' AND c.paid_at IS NOT NULL AND NOT c.needs_review AND c.amount_cents=b.total),
 'items',coalesce((SELECT jsonb_agg(jsonb_build_object('round',o.round_no,'name',i.product_name,
 'quantity',i.quantity,'amount',i.total_price*100) ORDER BY o.round_no,i.id)
 FROM public.orders o JOIN public.order_items i ON i.order_id=o.id WHERE o.tenant_id=t AND o.status<>'CANCELLED'
 AND ((b.guests IS NULL AND o.id=b.id) OR (b.guests IS NOT NULL AND o.tab_id=b.id AND o.fulfillment_type='DINE_IN'))),'[]'))
 FROM page b ORDER BY opened_at,id
$$;

CREATE FUNCTION public.pdv_list_receivables(p_device_token text,p_mode text,p_query text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_sell');
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('TABLE','TAB','ORDER','DELIVERY') THEN RAISE EXCEPTION 'INVALID_MODE'; END IF;
 IF p_mode IN ('TABLE','TAB') AND public._store_user_permission(s.operator_id,s.tenant_id,'manage_tables') IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(b),'[]') FROM private.e24_bills(s.tenant_id,p_mode,NULL,p_query) b);
END $$;

CREATE FUNCTION public.pdv_receipt(p_device_token text,p_receipt uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_sell');
BEGIN
 RETURN (SELECT to_jsonb(r)-'client_key' FROM public.pdv_tab_receipts r WHERE r.id=p_receipt AND r.session_id=s.id AND r.tenant_id=s.tenant_id);
END $$;

CREATE FUNCTION public.pdv_receipt_summary(p_device_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_sell');
 blind boolean:=coalesce((public._pdv_cash_settings(s.tenant_id)->>'pdv_blind_close')::boolean,true);
BEGIN
 RETURN (SELECT jsonb_build_object('tabs',count(tab_id),'orders',count(order_id),
 'tab_total',CASE WHEN NOT blind THEN coalesce(sum(total) FILTER(WHERE tab_id IS NOT NULL),0) END,
 'order_total',CASE WHEN NOT blind THEN coalesce(sum(total) FILTER(WHERE order_id IS NOT NULL),0) END)
 FROM public.pdv_tab_receipts WHERE session_id=s.id AND tenant_id=s.tenant_id);
END $$;

CREATE FUNCTION private.e24_receive(token text,tid uuid,oid_arg uuid,parts jsonb,k uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(token,'pdv_sell');
 t uuid:=s.tenant_id; actor uuid:=s.operator_id;
 r public.pdv_tab_receipts; d public.dining_tabs; o public.orders;
 role_name text:=public._tenant_role_of_caller(t); cfg jsonb;
 b jsonb; p jsonb; normalized jsonb:='[]'; m text; a bigint; ch bigint; paid bigint:=0;
 reason_text text; fee numeric:=0;
BEGIN
 IF num_nonnulls(tid,oid_arg)<>1 OR k IS NULL THEN RAISE EXCEPTION 'INVALID_REQUEST'; END IF;
 IF tid IS NOT NULL AND public._store_user_permission(actor,t,'manage_tables') IS NOT TRUE THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
 IF jsonb_typeof(parts) IS DISTINCT FROM 'array' OR jsonb_array_length(parts) NOT BETWEEN 1 AND 32 THEN RAISE EXCEPTION 'INVALID_PAYMENT'; END IF;
 FOR p IN SELECT value FROM jsonb_array_elements(parts) LOOP
   m:=p->>'method'; a:=(p->>'amount_cents')::bigint; ch:=coalesce((p->>'change_given_cents')::bigint,0);
   IF m IS NULL OR m NOT IN ('CASH','DEBIT','CREDIT','PIX') OR a IS NULL OR a<=0 OR ch<0 OR (ch<>0 AND m<>'CASH')
   THEN RAISE EXCEPTION 'INVALID_PAYMENT'; END IF;
   paid:=paid+a;
   normalized:=normalized||jsonb_build_object('method',m,'amount_cents',a,'change_given_cents',ch);
 END LOOP;
 PERFORM pg_advisory_xact_lock(hashtextextended(t::text||k::text,0));
 SELECT * INTO r FROM public.pdv_tab_receipts WHERE tenant_id=t AND client_key=k;
 IF FOUND THEN
   IF (r.session_id,r.tab_id,r.order_id,r.payments) IS DISTINCT FROM (s.id,tid,oid_arg,normalized)
   THEN RAISE EXCEPTION 'CLIENT_KEY_CONFLICT'; END IF;
   RETURN to_jsonb(r)-'client_key';
 END IF;
 IF tid IS NOT NULL THEN
   PERFORM public._salon_lock_tenant(t);
   SELECT * INTO d FROM public.dining_tabs WHERE tenant_id=t AND id=tid FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'TAB_NOT_FOUND'; END IF;
   cfg:=public._dine_in_config(t);
   IF cfg IS NULL OR NOT coalesce(CASE role_name WHEN 'OWNER' THEN true WHEN 'WAITER' THEN public._tab_can_collect(tid,actor)
     ELSE role_name IN ('MANAGER','CASHIER') AND coalesce(cfg->'close_roles','["OWNER","MANAGER","CASHIER"]') ? role_name END,false)
   THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
   SELECT * INTO b FROM private.e24_bills(t,CASE d.mode WHEN 'TABLE' THEN 'TABLE' ELSE 'TAB' END,tid,NULL);
   IF b IS NULL THEN RAISE EXCEPTION 'TAB_CLOSED'; END IF;
   IF (b->>'pending')::boolean THEN RAISE EXCEPTION 'PIX_NOT_CONFIRMED'; END IF;
   IF EXISTS(SELECT FROM public.tab_payments WHERE tenant_id=t AND tab_id=tid) THEN RAISE EXCEPTION 'PAYMENT_ALREADY_RECORDED'; END IF;
   fee:=(b->>'fee')::numeric/100;
   reason_text:=CASE WHEN d.mode='TABLE' THEN 'Mesa '||(b->>'label')
   ELSE concat('Comanda ',coalesce(d.card_number::text,left(tid::text,8)),' · Mesa ',b->>'label') END;
 ELSE
   SELECT * INTO o FROM public.orders WHERE tenant_id=t AND id=oid_arg FOR UPDATE;
   IF NOT FOUND OR o.payment_status<>'PAYMENT_ON_DELIVERY' OR o.awaiting_online_payment OR o.origin='pos'
     OR o.fulfillment_type NOT IN ('DELIVERY','PICKUP') OR o.status='CANCELLED'
   THEN RAISE EXCEPTION 'ORDER_UNAVAILABLE'; END IF;
   b:=jsonb_build_object('total',o.total_amount*100);
   reason_text:='Pedido '||o.order_number;
 END IF;
 IF paid IS DISTINCT FROM (b->>'total')::numeric THEN RAISE EXCEPTION 'PAYMENT_TOTAL_MISMATCH'; END IF;
 FOR p IN SELECT value FROM jsonb_array_elements(normalized) LOOP
   m:=p->>'method';
   IF m='PIX' AND (tid IS NULL OR jsonb_array_length(parts)<>1 OR (b->>'paid_pix')::boolean IS NOT TRUE)
   THEN RAISE EXCEPTION 'PIX_NOT_CONFIRMED'; END IF;
   IF tid IS NOT NULL THEN
     INSERT INTO public.tab_payments(tenant_id,tab_id,method,amount_cents,change_given_cents,received_by)
     VALUES(t,tid,CASE m WHEN 'DEBIT' THEN 'DEBIT_CARD' WHEN 'CREDIT' THEN 'CREDIT_CARD' ELSE m END,
     (p->>'amount_cents')::integer,(p->>'change_given_cents')::integer,actor);
   END IF;
 END LOOP;
 IF tid IS NOT NULL THEN
   UPDATE public.dining_tabs SET status='CLOSED',closed_at=now(),closed_by=actor WHERE tenant_id=t AND id=tid;
   UPDATE public.waiter_calls SET status='HANDLED',handled_at=now(),handled_by=actor WHERE tenant_id=t AND tab_id=tid AND status='OPEN';
   INSERT INTO public.tab_events(tenant_id,tab_id,event_type,actor_id,details)
   VALUES(t,tid,'TAB_CLOSED',actor,jsonb_build_object('via','PDV','session_id',s.id,'total_cents',paid,'service_fee',fee));
 ELSE
   PERFORM public.update_order_payment_status(oid_arg,'PAID','PDV · sessão '||s.id);
 END IF;
 INSERT INTO public.pdv_tab_receipts(tenant_id,session_id,operator_id,tab_id,order_id,total,service_fee,label,payments,client_key)
 VALUES(t,s.id,actor,tid,oid_arg,paid::numeric/100,fee,reason_text,normalized,k) RETURNING * INTO r;
 INSERT INTO public.pdv_cash_movements(tenant_id,session_id,kind,method,amount,reason,order_id,created_by,client_key)
 SELECT t,s.id,'SALE',value->>'method',sum((value->>'amount_cents')::numeric)/100,reason_text,oid_arg,actor,
 md5('e24:'||k::text||':'||(value->>'method'))::uuid FROM jsonb_array_elements(normalized) GROUP BY value->>'method';
 RETURN to_jsonb(r)-'client_key';
END $$;

CREATE FUNCTION public.pdv_receive_tab(p_device_token text,p_tab uuid,p_payments jsonb,p_client_key uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT private.e24_receive($1,$2,NULL,$3,$4)
$$;
CREATE FUNCTION public.pdv_receive_order(p_device_token text,p_order uuid,p_payments jsonb,p_client_key uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT private.e24_receive($1,NULL,$2,$3,$4)
$$;

-- The existing detail RPC enforces the panel permission and tenant boundary.
CREATE FUNCTION public.pdv_receipts_detail(p_tenant uuid,p_session uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT public.pdv_cash_session_detail(p_tenant,p_session) || jsonb_build_object(
   'receipts',jsonb_build_object('tabs',count(tab_id),'orders',count(order_id),
   'tab_total',coalesce(sum(total) FILTER(WHERE tab_id IS NOT NULL),0),
   'order_total',coalesce(sum(total) FILTER(WHERE order_id IS NOT NULL),0)))
 FROM public.pdv_tab_receipts WHERE tenant_id=p_tenant AND session_id=p_session
$$;
REVOKE ALL ON FUNCTION private.e24_immutable FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.e24_bills FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.pdv_list_receivables FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_list_receivables TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_receipt FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_receipt TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_receipt_summary FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_receipt_summary TO authenticated;
REVOKE ALL ON FUNCTION private.e24_receive FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.pdv_receive_tab FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_receive_tab TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_receive_order FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_receive_order TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_receipts_detail FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_receipts_detail TO authenticated;
INSERT INTO private.pdv_e24_restore
 SELECT oid::regprocedure::text,md5(pg_get_functiondef(oid)||proacl::text)
 FROM pg_proc WHERE pronamespace::regnamespace::text||'.'||proname=ANY(ARRAY['private.e24_immutable', 'private.e24_bills', 'public.pdv_list_receivables', 'public.pdv_receipt', 'public.pdv_receipt_summary', 'private.e24_receive', 'public.pdv_receive_tab', 'public.pdv_receive_order', 'public.pdv_receipts_detail']);
NOTIFY pgrst,'reload schema';
COMMIT;
