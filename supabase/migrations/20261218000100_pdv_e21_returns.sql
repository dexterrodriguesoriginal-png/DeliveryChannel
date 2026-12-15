BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
 IF to_regclass('private.pdv_e6_receipts') IS NULL OR to_regclass('private.pdv_e16_restore') IS NULL
 OR to_regclass('private.pdv_e17_restore') IS NULL OR to_regclass('private.pdv_e15_restore') IS NULL
 OR to_regclass('public.pdv_scale_settings') IS NULL
 OR to_regprocedure('public._pdv_consume(uuid,text,numeric,text,uuid)') IS NULL
 OR to_regprocedure('public._pdv_cash_lock(text,text)') IS NULL
 OR EXISTS (SELECT FROM pg_type WHERE typnamespace IN ('public'::regnamespace,'private'::regnamespace)
 AND typname IN ('pdv_returns','pdv_return_items','pdv_e21_restore','pdv_return_receipts'))
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace IN ('public'::regnamespace,'private'::regnamespace)
 AND proname IN ('pdv_find_sale_for_return','pdv_list_returns','pdv_create_return','pdv_return_quote','pdv_own_return_session','pdv_prevent_double_return'))
 OR EXISTS (SELECT FROM pg_trigger WHERE tgname='pdv_prevent_double_return')
 OR EXISTS (SELECT FROM pg_constraint WHERE conname='pdv_cash_return_fk')
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: dependências ou objetos E21'; END IF;
END $$;

CREATE TABLE private.pdv_e21_restore(name text PRIMARY KEY, original text NOT NULL, fingerprint text);
CREATE TABLE public.pdv_returns(
 id uuid PRIMARY KEY, tenant_id uuid NOT NULL REFERENCES public.tenants,
 order_id uuid NOT NULL REFERENCES public.orders, session_id uuid NOT NULL REFERENCES public.pdv_cash_sessions,
 operator_id uuid NOT NULL, self_authorized boolean NOT NULL,
 kind text NOT NULL CHECK(kind IN ('RETURN','EXCHANGE')),
 reason text NOT NULL CHECK(length(reason) BETWEEN 3 AND 160 AND
 reason ~ '^(Arrependimento|Defeito|Produto errado|Troca|Vencido|Outro: .+)$' AND (reason='Troca')=(kind='EXCHANGE')),
 total_amount numeric(14,2) NOT NULL CHECK(total_amount>=0), refunds jsonb NOT NULL,
 approval_id uuid UNIQUE REFERENCES public.pdv_approvals, approved_by uuid NOT NULL,
 client_key uuid NOT NULL, request jsonb NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(tenant_id,client_key), CHECK(self_authorized=(approved_by=operator_id) AND self_authorized=(approval_id IS NULL))
);
CREATE INDEX pdv_returns_order_idx ON public.pdv_returns(order_id);
CREATE INDEX pdv_returns_session_idx ON public.pdv_returns(session_id,created_at);
CREATE TABLE public.pdv_return_items(
 return_id uuid REFERENCES public.pdv_returns, order_item_id uuid REFERENCES public.order_items,
 product_id uuid NOT NULL, quantity numeric(14,3) NOT NULL CHECK(quantity>0),
 amount numeric(14,2) NOT NULL CHECK(amount>=0), restocked boolean NOT NULL,
 damaged_reason text, PRIMARY KEY(return_id,order_item_id), CHECK(restocked=(damaged_reason IS NULL))
);
CREATE INDEX pdv_return_items_line_idx ON public.pdv_return_items(order_item_id);
ALTER TABLE public.pdv_cash_movements ADD CONSTRAINT pdv_cash_return_fk FOREIGN KEY(return_id) REFERENCES public.pdv_returns NOT VALID;
ALTER TABLE public.pdv_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pdv_return_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.pdv_e21_restore,public.pdv_returns,public.pdv_return_items FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.pdv_returns,public.pdv_return_items TO authenticated;
-- A política de sessões E17 é exclusiva da gestão. Verifique a sessão própria sem abri-la ao caixa.
CREATE FUNCTION private.pdv_own_return_session(t uuid,sid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT public._pdv_v2_enabled(t) AND public._store_user_permission(auth.uid(),t,'pdv_sell')
 AND EXISTS(SELECT FROM public.pdv_cash_sessions s WHERE s.id=sid AND s.tenant_id=t
 AND s.operator_id=auth.uid() AND s.status='OPEN')
$$;
REVOKE ALL ON FUNCTION private.pdv_own_return_session(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION private.pdv_own_return_session(uuid,uuid) TO authenticated;

-- Cancelar por inteiro após uma devolução somaria novamente estoque e abateria o cliente duas vezes.
CREATE FUNCTION private.pdv_prevent_double_return() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF EXISTS(SELECT FROM public.pdv_returns r WHERE r.order_id=OLD.id) THEN
  RAISE EXCEPTION 'RETURN_NOT_ALLOWED: venda com devolução. Devolva o saldo pelo F6.';
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.pdv_prevent_double_return() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER pdv_prevent_double_return BEFORE UPDATE OF status,payment_status ON public.orders
 FOR EACH ROW WHEN (OLD.origin='pos' AND ((NEW.status='CANCELLED' AND OLD.status IS DISTINCT FROM NEW.status)
 OR (NEW.payment_status='REFUNDED' AND OLD.payment_status IS DISTINCT FROM NEW.payment_status)))
 EXECUTE FUNCTION private.pdv_prevent_double_return();

CREATE POLICY pdv_returns_read ON public.pdv_returns FOR SELECT TO authenticated
 USING ((operator_id=auth.uid() AND private.pdv_own_return_session(tenant_id,session_id))
 OR (public.pdv_cash_access(tenant_id)->>'view')::boolean);
CREATE POLICY pdv_return_items_read ON public.pdv_return_items FOR SELECT TO authenticated
 USING (EXISTS(SELECT FROM public.pdv_returns r WHERE r.id=return_id));
CREATE TRIGGER immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON public.pdv_returns
 FOR EACH STATEMENT EXECUTE FUNCTION public._pdv_cash_movements_immutable();
CREATE TRIGGER immutable BEFORE UPDATE OR DELETE OR TRUNCATE ON public.pdv_return_items
 FOR EACH STATEMENT EXECUTE FUNCTION public._pdv_cash_movements_immutable();

CREATE VIEW private.pdv_return_receipts AS
 SELECT r.session_id,r.id,jsonb_build_object('id',r.id,'created_at',r.created_at,'number',o.order_number,
 'operator',public._pdv_operator_name(r.tenant_id,r.operator_id),'approver',public._pdv_operator_name(r.tenant_id,r.approved_by),
 'reason',r.reason,'total',r.total_amount,'refunds',r.refunds,'items',
 (SELECT jsonb_agg(jsonb_build_object('name',i.product_name,'quantity',a.quantity,'amount',a.amount,'restocked',a.restocked)
 ORDER BY i.id) FROM public.pdv_return_items a JOIN public.order_items i ON i.id=a.order_item_id WHERE a.return_id=r.id)) receipt
 FROM public.pdv_returns r JOIN public.orders o ON o.id=r.order_id;
REVOKE ALL ON private.pdv_return_receipts FROM PUBLIC,anon,authenticated,service_role;

DO $$
DECLARE f record; raw text; src text; patched text;
BEGIN
 FOR f IN SELECT * FROM (VALUES
 ('public.pdv_grant_approval(text,text,numeric,text,text)','6fedf7110059422c2c5daea6e5089122'),
 ('public._pdv_e17_card(public.pdv_cash_sessions)','b51e4e0bb0af8ea6d74fc137ba7d86f1'),
 ('public.pdv_cash_session_detail(uuid,uuid)','1b392929310b209cade2176d57fe84e6'),
 ('public._store_role_defaults(text)','62825f179d4b51a213f6dd815cbb2c97')) v(sig,digest)
 LOOP
  raw:=pg_get_functiondef(to_regprocedure(f.sig));
  src:=replace(raw,E'\r','');
  IF md5(src) IS DISTINCT FROM f.digest THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',f.sig; END IF;
  INSERT INTO private.pdv_e21_restore(name,original) VALUES(f.sig,raw);
  patched:=CASE split_part(f.sig,'(',1)
   WHEN 'public.pdv_grant_approval' THEN replace(replace(src,$a$CASE WHEN p_action=$a$,$a$CASE WHEN p_action='RETURN' THEN 'pdv_sell' WHEN p_action=$a$),
     $a$'WITHDRAWAL','CLOSE_DIFFERENCE'$a$,$a$'WITHDRAWAL','CLOSE_DIFFERENCE','RETURN'$a$)
   WHEN 'public._store_role_defaults' THEN replace(src,'''pdv_reconcile''','''pdv_reconcile'',''pdv_return''')
   WHEN 'public._pdv_e17_card' THEN replace(src,'''sale_count'',',$a$'return_count',(SELECT count(*) FROM public.pdv_returns WHERE session_id=s.id),
     'return_total',coalesce(sum(amount) FILTER(WHERE kind='REFUND'),0),'sale_count',$a$)
   ELSE replace(src,'''pix_reviews'',',$a$'returns',coalesce((SELECT jsonb_agg(receipt ORDER BY receipt->>'created_at' DESC)
   FROM private.pdv_return_receipts WHERE session_id=s.id),'[]'),'pix_reviews',$a$) END;
  IF patched=src THEN RAISE EXCEPTION 'PRECONDITION_FAILED: patch %',f.sig; END IF;
  EXECUTE patched;
 END LOOP;
 FOR f IN SELECT * FROM (VALUES
 ('pdv_approvals','pdv_approvals_action_check',$c$CHECK ((action = ANY (ARRAY['WITHDRAWAL'::text, 'CLOSE_DIFFERENCE'::text])))$c$,'RETURN'),
 ('store_role_permissions','store_role_permissions_permission_check',$c$CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text, 'pdv_reconcile'::text])))$c$,'pdv_return')) v(tbl,ck,expected,extra)
 LOOP
  SELECT pg_get_constraintdef(oid) INTO raw FROM pg_constraint WHERE conrelid=('public.'||f.tbl)::regclass AND conname=f.ck;
  IF raw IS DISTINCT FROM f.expected THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',f.ck; END IF;
  INSERT INTO private.pdv_e21_restore(name,original) VALUES(f.tbl,format('ALTER TABLE public.%I DROP CONSTRAINT %I, ADD CONSTRAINT %I %s',f.tbl,f.ck,f.ck,raw));
  EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT %I, ADD CONSTRAINT %I %s',f.tbl,f.ck,f.ck,
    replace(raw,']',format(', %L::text]',f.extra)));
 END LOOP;
END $$;

-- Diferenças de acumulados arredondados: o último item absorve os centavos do pedido.
CREATE FUNCTION private.pdv_return_quote(o public.orders) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE days integer; lines jsonb; payments jsonb;
BEGIN
 IF o.origin IS DISTINCT FROM 'pos' OR o.payment_status IS DISTINCT FROM 'PAID' OR o.status='CANCELLED'
 OR o.delivery_fee>0 OR o.cash_session_id IS NULL OR o.total_amount<0
 THEN RAISE EXCEPTION 'RETURN_NOT_ALLOWED: somente venda paga do PDV sem entrega.'; END IF;
 SELECT (config->>'pdv_return_days')::int INTO days FROM public.tenant_modules
 WHERE tenant_id=o.tenant_id AND module_key='pos' AND config->>'pdv_return_days' ~ '^[0-9]{1,5}$';
 IF o.created_at<now()-make_interval(days=>coalesce(days,30))
 THEN RAISE EXCEPTION 'RETURN_WINDOW_EXPIRED: prazo de devolução encerrado.'; END IF;
 WITH lines_of_sale AS (
 SELECT i.*,sum(total_price) OVER(ORDER BY id) running,sum(total_price) OVER() base,sum(discount_amount) OVER() allocated
 FROM public.order_items i WHERE order_id=o.id)
 SELECT jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name,'photo',to_jsonb(p)->>'image_url',
 'quantity',i.quantity,'returned',coalesce((SELECT sum(quantity) FROM public.pdv_return_items WHERE order_item_id=i.id),0),
 'allowed',coalesce(i.item_kind='PRODUCT' AND i.card_id IS NULL AND i.offer_id IS NULL AND p.id IS NOT NULL,false),
 'net',CASE WHEN allocated=o.discount AND base-allocated=o.total_amount THEN i.total_price-coalesce(i.discount_amount,0) ELSE coalesce(round(o.total_amount*running/nullif(base,0),2)-round(o.total_amount*(running-i.total_price)/nullif(base,0),2),0) END)
 ORDER BY i.id) INTO lines FROM lines_of_sale i LEFT JOIN public.products p ON p.id=i.product_id AND p.tenant_id=o.tenant_id;
 SELECT jsonb_object_agg(method,paid-coalesce((SELECT sum((refunds->>method)::numeric)
 FROM public.pdv_returns WHERE order_id=o.id),0)) INTO payments
 FROM (SELECT replace(method,'_CARD','') method,sum(amount) paid FROM public.pdv_sale_payments WHERE order_id=o.id AND tenant_id=o.tenant_id GROUP BY method) a;
 IF payments IS NULL OR lines IS NULL THEN RAISE EXCEPTION 'RETURN_NOT_ALLOWED: venda sem pagamentos ou itens.'; END IF;
 RETURN jsonb_build_object('id',o.id,'number',o.order_number,'created_at',o.created_at,'total',o.total_amount,
 'operator',public._pdv_operator_name(o.tenant_id,o.operator_id),'items',lines,'payments',payments,
 'self',public._store_user_permission(auth.uid(),o.tenant_id,'pdv_return'));
END $$;
REVOKE ALL ON FUNCTION private.pdv_return_quote(public.orders) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.pdv_find_sale_for_return(p_device_token text,p_query text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_sell'); o public.orders;
BEGIN
 SELECT * INTO o FROM public.orders WHERE tenant_id=s.tenant_id AND order_number::text=ltrim(btrim(p_query),'#0');
 IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: venda não encontrada.'; END IF;
 RETURN private.pdv_return_quote(o);
END $$;

CREATE FUNCTION public.pdv_list_returns(p_device_token text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_sell');
BEGIN
 RETURN coalesce((SELECT jsonb_agg(receipt ORDER BY receipt->>'created_at' DESC)
 FROM private.pdv_return_receipts WHERE session_id=s.id),'[]');
END $$;

CREATE FUNCTION public.pdv_create_return(p_device_token text,p_order uuid,p_items jsonb,p_reason text,p_kind text,
 p_refunds jsonb,p_approval_token text,p_client_key uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,'pdv_sell');
 o public.orders; previous public.pdv_returns; quote jsonb; line record; product public.products;
 rid uuid:=gen_random_uuid(); manager uuid; approval uuid; lot uuid; full_return boolean;
 payload jsonb:=jsonb_build_array(p_order,p_items,p_reason,p_kind,p_refunds);
 details jsonb:='[]'; val numeric; total numeric:=0; paid numeric:=0; payment record;
BEGIN
 IF p_client_key IS NULL THEN RAISE EXCEPTION 'INVALID_KEY: chave obrigatória.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_client_key::text,0));
 SELECT * INTO previous FROM public.pdv_returns WHERE tenant_id=s.tenant_id AND client_key=p_client_key;
 IF FOUND THEN
  IF previous.session_id<>s.id OR previous.request<>payload THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: operação diferente com a mesma chave.'; END IF;
  RETURN (SELECT receipt FROM private.pdv_return_receipts WHERE id=previous.id);
 END IF;
 SELECT * INTO o FROM public.orders WHERE tenant_id=s.tenant_id AND id=p_order FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'FORBIDDEN: venda indisponível.'; END IF;
 quote:=private.pdv_return_quote(o);
 IF p_reason IS NULL OR length(p_reason)>160 OR p_reason !~ '^(Arrependimento|Defeito|Produto errado|Troca|Vencido|Outro: [^[:space:]].*)$'
 OR p_kind IS DISTINCT FROM (CASE WHEN p_reason='Troca' THEN 'EXCHANGE' ELSE 'RETURN' END)
 THEN RAISE EXCEPTION 'INVALID_REASON: informe o motivo.'; END IF;
 IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_typeof(p_refunds) IS DISTINCT FROM 'object'
 THEN RAISE EXCEPTION 'INVALID_INPUT: confira os itens e formas.'; END IF;
 IF jsonb_array_length(p_items)=0 OR jsonb_array_length(p_items)<>(SELECT count(DISTINCT value->>'id') FROM jsonb_array_elements(p_items))
 THEN RAISE EXCEPTION 'INVALID_ITEMS: selecione itens sem repetir.'; END IF;
 FOR line IN
 SELECT i.id,i.product_id,i.product_name,i.quantity sold,x.quantity qty,coalesce(x.damaged,false) damaged,b.returned,b.net,b.allowed
 FROM jsonb_to_recordset(p_items) x(id text,quantity numeric,damaged boolean)
 JOIN jsonb_to_recordset(quote->'items') b(id text,returned numeric,net numeric,allowed boolean) USING(id)
 JOIN public.order_items i ON i.id::text=x.id ORDER BY i.product_id,i.id
 LOOP
  IF NOT line.allowed THEN RAISE EXCEPTION 'RETURN_NOT_ALLOWED: item composto ou indisponível.'; END IF;
  IF line.qty IS NULL OR line.qty<=0 OR round(line.qty,3)<>line.qty OR line.returned+line.qty>line.sold
  THEN RAISE EXCEPTION 'RETURN_EXCEEDS_SOLD: confira o saldo do item.'; END IF;
  val:=round(line.net*(line.returned+line.qty)/line.sold,2)-round(line.net*line.returned/line.sold,2);
  total:=total+val;
  details:=details||jsonb_build_object('id',line.id,'qty',line.qty,'amount',val,'damaged',line.damaged);
 END LOOP;
 IF jsonb_array_length(details)<>jsonb_array_length(p_items) THEN RAISE EXCEPTION 'INVALID_ITEMS: item de outra venda.'; END IF;
 FOR payment IN SELECT * FROM jsonb_each(p_refunds) LOOP
  IF jsonb_typeof(payment.value)<>'number' THEN RAISE EXCEPTION 'INVALID_AMOUNT: valor inválido.'; END IF;
  val:=payment.value::numeric;
  IF val<=0 OR round(val,2)<>val OR val>coalesce((quote->'payments'->>payment.key)::numeric,0)
  THEN RAISE EXCEPTION 'REFUND_EXCEEDS_PAID: confira o saldo por forma de pagamento.'; END IF;
  IF payment.key='CASH' AND val>(public._pdv_cash_expected(s.id)->>'CASH')::numeric
  THEN RAISE EXCEPTION 'REFUND_EXCEEDS_CASH: falta dinheiro no caixa para devolver. Use outra forma ou faça um suprimento.'; END IF;
  paid:=paid+val;
 END LOOP;
 IF total<>paid THEN RAISE EXCEPTION 'PAYMENT_TOTAL_MISMATCH: confira o total do reembolso.'; END IF;
 IF (quote->>'self')::boolean THEN manager:=s.operator_id;
 ELSE
  BEGIN
   manager:=public._pdv_consume(s.id,'RETURN',total,p_approval_token,rid);
  EXCEPTION WHEN raise_exception THEN
   IF split_part(SQLERRM,':',1) NOT IN ('APPROVAL_REQUIRED','APPROVAL_INVALID') THEN RAISE; END IF;
   -- Devolver erro estruturado mantém a auditoria da negação na transação.
   INSERT INTO public.pdv_approvals(tenant_id,session_id,action,amount,requested_by,result,device_id)
   VALUES(s.tenant_id,s.id,'RETURN',total,s.operator_id,'DENIED',(public._pdv_device_by_token(p_device_token)).id);
   RETURN jsonb_build_object('ok',false,'code',split_part(SQLERRM,':',1),'message',btrim(split_part(SQLERRM,':',2)));
  END;
  SELECT id INTO approval FROM public.pdv_approvals WHERE consumed_ref=rid AND session_id=s.id;
 END IF;
 INSERT INTO public.pdv_returns(id,tenant_id,order_id,session_id,operator_id,self_authorized,kind,reason,total_amount,refunds,approval_id,approved_by,client_key,request)
 VALUES(rid,s.tenant_id,o.id,s.id,s.operator_id,manager=s.operator_id,p_kind,p_reason,total,p_refunds,approval,manager,p_client_key,payload);
 FOR line IN SELECT i.product_id,i.product_name,x.* FROM jsonb_to_recordset(details) x(id uuid,qty numeric,amount numeric,damaged boolean)
 JOIN public.order_items i USING(id) ORDER BY i.product_id,i.id LOOP
  SELECT * INTO STRICT product FROM public.products WHERE id=line.product_id AND tenant_id=s.tenant_id FOR UPDATE;
  SELECT CASE WHEN count(DISTINCT lot_id)=1 THEN min(lot_id::text)::uuid END INTO lot
  FROM public.inventory_movements WHERE tenant_id=s.tenant_id AND product_id=product.id AND type='VENDA'
  AND (order_id=o.id OR reference_id=o.id::text) AND lot_id IS NOT NULL;
  IF line.damaged AND product.track_lots AND lot IS NULL THEN
   RAISE EXCEPTION 'RETURN_LOT_REQUIRED: lote original não identificado para o item avariado %.',line.product_name;
  END IF;
  INSERT INTO public.pdv_return_items VALUES(rid,line.id,product.id,line.qty,line.amount,NOT line.damaged,CASE WHEN line.damaged THEN p_reason END);
  IF NOT line.damaged THEN
   UPDATE public.products SET stock_quantity=stock_quantity+line.qty,updated_at=now() WHERE id=product.id AND tenant_id=s.tenant_id;
  END IF;
  INSERT INTO public.inventory_movements(tenant_id,product_id,product_name,quantity,type,reference_id,order_id,lot_id,reason,previous_stock,new_stock,created_by_name)
  VALUES(s.tenant_id,product.id,line.product_name,line.qty,CASE WHEN line.damaged THEN 'DAMAGE' ELSE 'CUSTOMER_RETURN' END,
   rid::text,o.id,lot,p_reason,product.stock_quantity,product.stock_quantity+CASE WHEN line.damaged THEN 0 ELSE line.qty END,
   public._pdv_operator_name(s.tenant_id,s.operator_id));
 END LOOP;
 IF total<>(SELECT sum(amount) FROM public.pdv_return_items WHERE return_id=rid) THEN RAISE EXCEPTION 'INVALID_AMOUNT: itens divergentes.'; END IF;
 INSERT INTO public.pdv_cash_movements(tenant_id,session_id,kind,method,amount,reason,order_id,return_id,created_by,approved_by)
 SELECT s.tenant_id,s.id,'REFUND',key,value::numeric,p_reason,o.id,rid,s.operator_id,manager FROM jsonb_each_text(p_refunds);
 IF o.customer_id IS NOT NULL THEN
  SELECT NOT EXISTS(SELECT FROM public.order_items i WHERE order_id=o.id AND
   i.quantity>coalesce((SELECT sum(quantity) FROM public.pdv_return_items WHERE order_item_id=i.id),0)) INTO full_return;
  PERFORM set_config('app.internal_customer_update','true',true);
  UPDATE public.customers SET ltv_amount=greatest(0,ltv_amount-total),
   total_orders=greatest(0,total_orders-CASE WHEN full_return THEN 1 ELSE 0 END)
   WHERE tenant_id=s.tenant_id AND id=o.customer_id;
  PERFORM set_config('app.internal_customer_update','false',true);
 END IF;
 RETURN (SELECT receipt FROM private.pdv_return_receipts WHERE id=rid);
END $$;
REVOKE ALL ON FUNCTION public.pdv_find_sale_for_return(text,text),public.pdv_create_return(text,uuid,jsonb,text,text,jsonb,text,uuid),
 public.pdv_list_returns(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_find_sale_for_return(text,text),public.pdv_create_return(text,uuid,jsonb,text,text,jsonb,text,uuid),
 public.pdv_list_returns(text) TO authenticated;
UPDATE private.pdv_e21_restore r SET fingerprint=md5(r.original||'|'||CASE WHEN r.name LIKE 'public.%' THEN
  (SELECT pg_get_functiondef(p.oid)||coalesce(p.proacl::text,'') FROM pg_proc p WHERE p.oid=to_regprocedure(r.name))
 ELSE (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c WHERE c.conrelid=('public.'||r.name)::regclass
 AND c.conname IN ('store_role_permissions_permission_check','pdv_approvals_action_check')) END);
NOTIFY pgrst,'reload schema';
COMMIT;
