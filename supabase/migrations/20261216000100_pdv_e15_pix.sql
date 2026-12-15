BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e17_restore') IS NULL OR to_regclass('private.pdv_e16_restore') IS NULL
 OR to_regclass('private.pdv_e6_receipts') IS NULL OR to_regclass('public.order_payments') IS NULL
 OR to_regclass('public.pdv_sale_payments') IS NULL OR to_regclass('public.pdv_cash_movements') IS NULL
 OR to_regprocedure('public._pdv_cash_lock(text,text)') IS NULL OR to_regprocedure('public._pdv_v2_enabled(uuid)') IS NULL
 OR NOT EXISTS(SELECT FROM pg_trigger WHERE tgrelid=to_regclass('public.orders') AND tgname='trg_orders_promo_lifecycle' AND tgenabled IN ('O','A'))
 OR to_regprocedure('public._restock_order_items(uuid,text)') IS NULL
 OR to_regclass('private.pdv_e15_restore') IS NOT NULL OR to_regclass('private.pdv_pix_void') IS NOT NULL
 OR to_regclass('private.pdv_settled_movements') IS NOT NULL
 OR EXISTS(SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('pdv_pix_ready','pdv_cancel_pix_sale','pdv_pending_pix'))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: catálogo E15'; END IF;
END $$;

CREATE TABLE private.pdv_e15_restore(sig text PRIMARY KEY, original text, fingerprint text);
CREATE TABLE private.pdv_pix_void(order_id uuid PRIMARY KEY, session_id uuid NOT NULL, actor uuid NOT NULL,
 reason text NOT NULL, cancelled_at timestamptz DEFAULT now(), review_at timestamptz);
CREATE VIEW private.pdv_settled_movements AS
 SELECT m.* FROM public.pdv_cash_movements m
 WHERE NOT EXISTS (SELECT FROM public.orders o WHERE o.id=m.order_id AND m.kind='SALE' AND m.method='PIX'
 AND o.origin='pos' AND o.payment_method='PIX' AND (o.status='CANCELLED' OR o.payment_status='PENDING'));
REVOKE ALL ON private.pdv_e15_restore,private.pdv_pix_void,private.pdv_settled_movements FROM PUBLIC,anon,authenticated,service_role;

DO $$
DECLARE r record; src text; patched text;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('public._pdv_cash_expected(uuid)','89ffdb7eb606a8b12ab62dcb3878a6d7'),
 ('public._pdv_e17_card(public.pdv_cash_sessions)','6056f3255a353ae8d28da402bd086102'),
 ('public.pdv_cash_session_detail(uuid,uuid)','1b7df26f4b29336218e679be43faeef7'),
 ('public.pdv_my_cash_summary(text)','7841fafca082b5d9840678517c28aa55'),
 ('public.pdv_close_cash_session(text,jsonb,text,text)','5e7b97edf5148713bbd99e3cb9a3b0d4'),
 ('public.confirm_order_payment(uuid,jsonb,uuid)','36eac3065293ae0e3f075c69bb56d39c'),
 ('public.pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)','2ad622d8e99c97c013b66456b480ae55')
 ) v(sig,digest) LOOP
  src:=pg_get_functiondef(to_regprocedure(r.sig));
  patched:=replace(src,E'\r','');
  IF md5(patched) IS DISTINCT FROM r.digest THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',r.sig; END IF;
  INSERT INTO private.pdv_e15_restore VALUES(r.sig,src,NULL);
  CASE split_part(r.sig,'(',1)
  WHEN 'public.pos_sale_v3' THEN
   patched:=replace(patched,'IF v_paid <> v_total THEN',$p$IF jsonb_array_length(v_payments)>1 AND v_payments @> '[{"method":"PIX"}]' THEN
        RAISE EXCEPTION 'PIX_SPLIT_UNSUPPORTED: PIX exige pagamento integral.';
    END IF;
    IF v_paid <> v_total THEN$p$);
  WHEN 'public.pdv_close_cash_session' THEN
   patched:=replace(patched,'IF jsonb_typeof(p_counted)', $p$IF EXISTS(SELECT FROM public.orders WHERE cash_session_id=s.id AND origin='pos'
 AND payment_method='PIX' AND payment_status='PENDING' AND status<>'CANCELLED') THEN
  RAISE EXCEPTION 'PIX_PENDING: Há PIX aguardando pagamento neste caixa.';
 END IF;
 totals:=public._pdv_cash_expected(s.id);
 IF jsonb_typeof(p_counted)$p$);
  WHEN 'public.confirm_order_payment' THEN
   -- Keep provider checks intact. Only authenticated provider receipts can enter review.
   patched:=replace(patched,$a$v_order.status='CANCELLED' OR$a$,$p$(v_order.status='CANCELLED' AND
 (p_manual_user IS NOT NULL OR NOT EXISTS(SELECT FROM private.pdv_pix_void WHERE order_id=v_order_id))) OR$p$);
   patched:=replace(patched,'UPDATE public.orders SET payment_status=', $p$IF v_order.status='CANCELLED' THEN
  UPDATE private.pdv_pix_void SET review_at=now() WHERE order_id=v_order_id;
  RETURN;
 END IF;
 UPDATE public.orders SET payment_status=$p$);
  ELSE
   patched:=replace(patched,'public.pdv_cash_movements','private.pdv_settled_movements');
   patched:=replace(patched,$a$'counted',s.counted$a$,$p$'pix_reviews',(SELECT string_agg('#'||o.order_number::text, ', ' ORDER BY v.review_at DESC)
 FROM private.pdv_pix_void v JOIN public.orders o ON o.id=v.order_id WHERE v.session_id=s.id AND v.review_at IS NOT NULL),'counted',s.counted$p$);
  END CASE;
  IF md5(patched)=r.digest THEN RAISE EXCEPTION 'PRECONDITION_FAILED: patch %',r.sig; END IF;
  EXECUTE patched;
 END LOOP;
END $$;

CREATE FUNCTION public.pdv_pix_ready(p_order uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE o public.orders;
BEGIN
 SELECT * INTO o FROM public.orders WHERE id=p_order AND origin='pos' AND cash_session_id IS NOT NULL;
 IF NOT FOUND OR o.status='CANCELLED' OR o.payment_status<>'PENDING' THEN RAISE EXCEPTION 'FORBIDDEN: Venda indisponível.'; END IF;
 IF NOT public._pdv_v2_enabled(o.tenant_id) THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV desativado.'; END IF;
 IF NOT (SELECT count(*)=1 AND bool_and(method='PIX' AND amount=o.total_amount AND tenant_id=o.tenant_id AND cash_session_id=o.cash_session_id)
 FROM public.pdv_sale_payments WHERE order_id=o.id) THEN
  RAISE EXCEPTION 'PIX_SPLIT_UNSUPPORTED: PIX exige pagamento integral.';
 END IF;
 RETURN true;
END $$;

CREATE FUNCTION public.pdv_cancel_pix_sale(p_device_token text,p_order uuid,p_reason text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,NULL);
 o public.orders; payment public.order_payments;
BEGIN
 SELECT * INTO o FROM public.orders WHERE id=p_order AND origin='pos' AND tenant_id=s.tenant_id
 AND cash_session_id=s.id AND operator_id=s.operator_id AND payment_method='PIX' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: Venda indisponível.'; END IF;
 SELECT * INTO payment FROM public.order_payments WHERE order_id=p_order FOR UPDATE;
 IF EXISTS(SELECT FROM private.pdv_pix_void WHERE order_id=p_order) THEN RETURN; END IF;
 IF o.payment_status<>'PENDING' OR payment.status='paid' THEN RAISE EXCEPTION 'PIX_ALREADY_PAID: PIX já recebido.'; END IF;
 PERFORM public.pdv_pix_ready(p_order);
 INSERT INTO private.pdv_pix_void(order_id,session_id,actor,reason) VALUES(p_order,s.id,s.operator_id,left(coalesce(p_reason,'Cancelado'),300));
 UPDATE public.orders SET status='CANCELLED',updated_at=now() WHERE id=p_order;
 PERFORM public._restock_order_items(p_order,'PDV');
 IF o.customer_id IS NOT NULL THEN
  PERFORM set_config('app.internal_customer_update','true',true);
  UPDATE public.customers SET total_orders=greatest(0,total_orders-1),ltv_amount=greatest(0,ltv_amount-o.total_amount),updated_at=now()
   WHERE id=o.customer_id AND tenant_id=s.tenant_id;
  PERFORM set_config('app.internal_customer_update','false',true);
 END IF;
END $$;

CREATE FUNCTION public.pdv_pending_pix(p_device_token text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,NULL);
BEGIN
 RETURN jsonb_build_object('reviews',(SELECT string_agg('#'||o.order_number::text, ', ' ORDER BY v.review_at DESC)
 FROM private.pdv_pix_void v JOIN public.orders o ON o.id=v.order_id JOIN public.pdv_cash_sessions c ON c.id=v.session_id
 WHERE c.tenant_id=s.tenant_id AND c.register_id=s.register_id AND v.review_at IS NOT NULL),
 'sale',(SELECT r.summary FROM public.orders o JOIN private.pdv_e6_receipts r ON r.order_id=o.id
 WHERE o.cash_session_id=s.id AND o.operator_id=s.operator_id AND o.origin='pos' AND o.payment_method='PIX'
 AND o.payment_status='PENDING' AND o.status<>'CANCELLED' ORDER BY o.id LIMIT 1));
END $$;
REVOKE ALL ON FUNCTION public.pdv_pix_ready(uuid),public.pdv_cancel_pix_sale(text,uuid,text),public.pdv_pending_pix(text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_pix_ready(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.pdv_cancel_pix_sale(text,uuid,text),public.pdv_pending_pix(text) TO authenticated;
UPDATE private.pdv_e15_restore SET fingerprint=(SELECT md5(string_agg(item,'|' ORDER BY item)) FROM (
 SELECT pg_get_functiondef(p.oid)||coalesce(p.proacl::text,'') item FROM pg_proc p
 WHERE p.pronamespace='public'::regnamespace AND (p.proname IN ('pdv_pix_ready','pdv_cancel_pix_sale','pdv_pending_pix')
 OR p.oid IN (SELECT to_regprocedure(sig) FROM private.pdv_e15_restore))
 UNION ALL SELECT pg_get_viewdef('private.pdv_settled_movements'::regclass)
 UNION ALL SELECT a.attrelid::text||a.attname||a.atttypid::text||a.attnotnull::text
 FROM pg_attribute a WHERE a.attrelid IN ('private.pdv_e15_restore'::regclass,'private.pdv_pix_void'::regclass)
 AND a.attnum>0 AND NOT a.attisdropped
 UNION ALL SELECT pg_get_constraintdef(oid) FROM pg_constraint
 WHERE conrelid IN ('private.pdv_e15_restore'::regclass,'private.pdv_pix_void'::regclass)
 UNION ALL SELECT sig||original FROM private.pdv_e15_restore
 UNION ALL SELECT relname||coalesce(relacl::text,'') FROM pg_class WHERE relnamespace='private'::regnamespace
 AND relname IN ('pdv_pix_void','pdv_e15_restore','pdv_settled_movements')
 ) items);
NOTIFY pgrst, 'reload schema';
COMMIT;
