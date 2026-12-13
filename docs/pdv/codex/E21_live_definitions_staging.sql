-- E21: definições vivas lidas do STAGING (xpplivujnumamospioto) em 13/12/2026, após E6+E9+E10+E16+E17+E15+E18.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r.
-- PRODUÇÃO (qjmhlbipmwobnuctzpft) HOJE ainda não tem E6/E9/E10/E15/E16/E17/E18 (pacote acumulado aguarda o PC do David):
--   as funções abaixo marcadas "prod=AUSENTE" serão criadas por essas migrações com texto determinístico (igual ao staging);
--   "prod=MESMO" já existem em produção com o mesmo md5; _store_role_defaults em produção HOJE difere (a86ebfbc) porque E6 ainda não foi aplicada —
--   depois do pacote E6..E18 ficará igual ao staging (62825f17). A migração E21 deve ser guardada contra o md5 de STAGING (pós-pacote).
-- Nenhuma função deste arquivo tem CRLF (staging e produção; só adjust_inventory em produção tem, e a E21 não a toca). Mesmo assim o PGlite deve provar as variantes LF e CRLF.
--
-- === CONSTRAINTS / TABELAS RELEVANTES (staging) ===
-- pdv_approvals_action_check: CHECK (action = ANY (ARRAY['WITHDRAWAL','CLOSE_DIFFERENCE']))  -> E21 precisa aceitar 'RETURN'
-- pdv_approvals colunas: id, tenant_id, session_id, action, amount, requested_by, approver_id, approver_username, result, token_hash, expires_at, consumed_at, consumed_ref, device_id, created_at
-- pdv_approvals é imutável (gatilho _pdv_approval_guard só deixa preencher consumed_at/consumed_ref uma vez em GRANTED)
-- store_role_permissions permission CHECK: store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text, 'pdv_reconcile'::text])))
--   NÃO contém 'pdv_return' -> E21 troca a CHECK (guardada) para incluir 'pdv_return' e atualiza _store_role_defaults (MANAGER e OWNER; CASHIER NÃO por padrão).
-- pdv_cash_movements: colunas id,tenant_id,session_id,kind,method,amount,reason,order_id,return_id(uuid NULL, sem FK ainda),created_by,approved_by,created_at,client_key.
--   kind CHECK: OPENING|SALE|SUPPLY|WITHDRAWAL|REFUND|ADJUSTMENT; amount CHECK: OPENING>=0, ADJUSTMENT<>0, demais >0 (REFUND é positivo; _pdv_cash_expected o SUBTRAI).
--   method CHECK: CASH|PIX|CREDIT|DEBIT|VOUCHER|OTHER. Tabela imutável (sem UPDATE/DELETE). Visão private.pdv_settled_movements exclui só SALE PIX de pedido 'pos' cancelado/pendente (E15).
-- pdv_sale_payments: id,tenant_id,order_id,cash_session_id,method,amount,received_amount,change_amount,reference,created_by,created_at (imutável).
-- orders: colunas relevantes: order_number, status, payment_status, payment_method, origin ('pos'), total_amount, subtotal, discount, delivery_fee, coupon_id, coupon_code, customer_id, operator_id, register_id, cash_session_id, pdv_device_id, created_at.
-- order_items: id,order_id,product_id,product_name,quantity numeric,unit_price,total_price,unit,original_unit_price,discount_amount,item_kind,offer_id,card_id,unit_cost,notes.
-- inventory_movements.type CHECK já aceita 'CUSTOMER_RETURN' e 'ESTORNO' (colunas: tenant_id,product_id,product_name,quantity,type,reference_id,reason,previous_stock,new_stock,created_by_name,location_id,unit,actor_user_id,lot_id,order_id; triggers stock_movement_prepare e stock_movement_append_only).
-- Estoque hoje só volta por cancelamento do pedido INTEIRO: _restock_order_items -> _carousel_restock_base (ESTORNO, idempotente por pedido) + _carousel_restock_components. Devolução PARCIAL precisa de caminho novo (CUSTOMER_RETURN) — NÃO reutilize _carousel_restock_base para parcial (ele devolve o pedido todo e marca o pedido como já devolvido).
-- Permissões: aprovador precisa de 'pdv_approve' (não pode ser o próprio operador); token de aprovação: pdv_grant_approval -> _pdv_consume (uso único, 60 s, amarrado a session_id+action+amount).
-- Tabelas que NÃO existem em staging nem produção: pdv_returns, pdv_return_items, qualquer crédito/vale de loja.


-- PATCH GUARDADO PELA E21 (provável)
-- public.pdv_grant_approval(text,text,numeric,text,text)  md5=6fedf7110059422c2c5daea6e5089122  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_grant_approval(p_device_token text, p_action text, p_amount numeric, p_approver_username text, p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 s public.pdv_cash_sessions:=public._pdv_cash_lock(p_device_token,CASE WHEN p_action='WITHDRAWAL' THEN 'pdv_cash_movement' ELSE 'pdv_close_register' END);
 verification jsonb;
 manager uuid;
 outcome text;
 secret text;
 expiry timestamptz;
 value_to_bind numeric:=p_amount;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('WITHDRAWAL','CLOSE_DIFFERENCE') OR p_amount IS NULL
 OR p_amount NOT BETWEEN 0 AND 9999999999.99 OR round(p_amount,2)<>p_amount
 OR (p_action='WITHDRAWAL' AND p_amount NOT BETWEEN .01 AND 100000)
 THEN RAISE EXCEPTION 'INVALID_AMOUNT: confira a ação e o valor.'; END IF;
 -- Contagem entra pelo cliente. A diferença nunca faz a viagem de volta.
 IF p_action='CLOSE_DIFFERENCE' THEN
   value_to_bind:=abs(p_amount-(public._pdv_cash_expected(s.id)->>'CASH')::numeric);
 END IF;
 verification:=public.staff_verify_pin(s.tenant_id,p_approver_username,p_pin);
 manager:=(verification->>'user_id')::uuid;
 IF verification->>'ok'='true' THEN
   IF manager=s.operator_id OR NOT public._store_user_permission(manager,s.tenant_id,'pdv_approve') THEN outcome:='DENIED';
   ELSE
     outcome:='GRANTED';
     secret:=translate(encode(extensions.gen_random_bytes(32),'base64'),'+/=','-_');
     expiry:=clock_timestamp()+interval '60 seconds';
   END IF;
 ELSIF verification->>'reason' IN ('LOCKED','RATE_LIMITED') THEN outcome:=verification->>'reason';
 ELSE outcome:='BAD_CREDENTIALS'; END IF;
 INSERT INTO public.pdv_approvals(tenant_id,session_id,action,amount,requested_by,approver_id,approver_username,result,token_hash,expires_at,device_id)
 VALUES(s.tenant_id,s.id,p_action,value_to_bind,s.operator_id,manager,left(p_approver_username,60),outcome,
 CASE WHEN secret IS NOT NULL THEN public._sha256_hex(secret) END,expiry,(public._pdv_device_by_token(p_device_token)).id);
 IF outcome<>'GRANTED' THEN RETURN jsonb_build_object('ok',false,'reason',outcome); END IF;
 RETURN jsonb_build_object('ok',true,'approval_token',secret,'expires_at',expiry,'approver_name',verification->>'display_name');
END $function$;

-- PATCH GUARDADO PELA E21 (provável)
-- public._pdv_e17_card(pdv_cash_sessions)  md5=b51e4e0bb0af8ea6d74fc137ba7d86f1  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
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
   SELECT method,sum(amount) total FROM private.pdv_settled_movements WHERE session_id=s.id AND kind='SALE' GROUP BY method) v),
 'approvals',(SELECT count(*) FROM public.pdv_approvals WHERE session_id=s.id),
 'last_sale',(SELECT to_jsonb(v) FROM (
   SELECT r.summary->>'order_number' number,min(m.created_at) at_time,sum(m.amount) amount
   FROM private.pdv_settled_movements m JOIN private.pdv_e6_receipts r USING(order_id)
   WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary ORDER BY 2 DESC,1 DESC LIMIT 1) v))
 FROM private.pdv_settled_movements WHERE session_id=s.id
$function$;

-- PATCH GUARDADO PELA E21 (provável)
-- public.pdv_cash_session_detail(uuid,uuid)  md5=1b392929310b209cade2176d57fe84e6  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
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
 RETURN public._pdv_e17_card(s)||jsonb_build_object('pix_reviews',(SELECT string_agg('#'||o.order_number::text, ', ' ORDER BY v.review_at DESC)
 FROM private.pdv_pix_void v JOIN public.orders o ON o.id=v.order_id WHERE v.session_id=s.id AND v.review_at IS NOT NULL),'counted',s.counted,'notes',s.notes,
 'reconcile_note',s.reconcile_note,'reconciled_at',s.reconciled_at,
 'reconciler',CASE WHEN s.reconciled_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,s.reconciled_by) END,
 'events',coalesce((SELECT jsonb_agg(event ORDER BY moment DESC) FROM (
 SELECT min(m.created_at) moment,jsonb_build_object('kind','SALE','number',r.summary->>'order_number',
 'at_time',min(m.created_at),'amount',sum(m.amount),'methods',string_agg(DISTINCT m.method,',')) event
 FROM private.pdv_settled_movements m JOIN private.pdv_e6_receipts r USING(order_id)
 WHERE m.session_id=s.id AND m.kind='SALE' GROUP BY m.order_id,r.summary
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',kind,'at_time',created_at,'reason',reason,'amount',amount,
 'actor',public._pdv_operator_name(p_tenant,created_by),
 'approver',CASE WHEN approved_by IS NOT NULL THEN public._pdv_operator_name(p_tenant,approved_by) END)
 FROM private.pdv_settled_movements WHERE session_id=s.id AND kind<>'SALE'
 UNION ALL
 SELECT created_at,jsonb_build_object('kind',action,'result',result,'amount',amount,'at_time',created_at,
 'approver',CASE WHEN approver_id IS NOT NULL THEN public._pdv_operator_name(p_tenant,approver_id) END)
 FROM public.pdv_approvals WHERE session_id=s.id) timeline),'[]'));
END
$function$;

-- PATCH GUARDADO PELA E21 (provável)
-- public.pdv_my_cash_summary(text)  md5=f5c63c8256e8a53b6665e915af0379f2  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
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
 'sale_count',(SELECT count(DISTINCT order_id) FROM private.pdv_settled_movements WHERE session_id=s.id AND kind='SALE'),
 'sales',coalesce((SELECT jsonb_agg(CASE WHEN (cfg->>'pdv_blind_close')::boolean THEN to_jsonb(v)-'amount' ELSE to_jsonb(v) END ORDER BY created_at DESC,number DESC)
 FROM (SELECT (r.summary->>'order_number')::integer number,min(created_at) created_at,sum(amount) amount
 FROM private.pdv_settled_movements JOIN private.pdv_e6_receipts r USING(order_id) WHERE session_id=s.id AND kind='SALE' GROUP BY order_id,r.summary ORDER BY min(created_at) DESC LIMIT 5) v),'[]'),
 'movements',coalesce((SELECT jsonb_agg(jsonb_build_object('kind',kind,'reason',reason,'amount',amount,'created_at',created_at) ORDER BY created_at DESC)
 FROM private.pdv_settled_movements WHERE session_id=s.id AND kind IN ('SUPPLY','WITHDRAWAL')),'[]'));
END $function$;

-- PATCH GUARDADO PELA E21 (provável)
-- public._store_role_defaults(text)  md5=62825f179d4b51a213f6dd815cbb2c97  crlf=false  prod=DIFERENTE(a86ebfbcb10dad04fa2f8994fe8c058d)  acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._store_role_defaults(p_role text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT CASE p_role
 WHEN 'OWNER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','view_finances','manage_subscription','manage_cashier','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','view_assigned_orders','deliver_orders','waiter','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers','pdv_reconcile']
 WHEN 'MANAGER' THEN ARRAY['view_dashboard','view_orders','manage_orders','manage_catalog','manage_team','view_reports','manage_tables','manage_kitchen','manage_inventory','dispatch_orders','pdv_sell','pdv_discount','pdv_price_override','pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers','pdv_reconcile']
 WHEN 'CASHIER' THEN ARRAY['view_orders','manage_orders','manage_cashier','manage_tables','pdv_sell','pdv_discount','pdv_cash_movement','pdv_close_register']
 WHEN 'KITCHEN' THEN ARRAY['manage_kitchen']
 WHEN 'WAITER' THEN ARRAY['waiter','manage_tables']
 WHEN 'OPERATOR' THEN ARRAY['manage_catalog','manage_inventory']
 WHEN 'DELIVERY_MANAGER' THEN ARRAY['view_orders','dispatch_orders']
 WHEN 'DRIVER' THEN ARRAY['view_assigned_orders','deliver_orders'] ELSE ARRAY[]::text[] END;
$function$;

-- referência (não alterar sem justificativa)
-- public._pdv_cash_expected(uuid)  md5=8bca4f9b670b7ad5125e6baa6ce0acb0  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_cash_expected(sid uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_object_agg(k,total) FROM (
 SELECT k,coalesce(sum(CASE WHEN kind IN ('WITHDRAWAL','REFUND') THEN -amount ELSE amount END),0) total
 FROM unnest(ARRAY['CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER']) k
 LEFT JOIN private.pdv_settled_movements ON session_id=sid AND method=k GROUP BY k) totals
$function$;

-- referência (não alterar sem justificativa)
-- public.pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)  md5=db3c0fe072ff5ea2ed258ed4225b1dad  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,authenticated=X/postgres}
-- (corpo omitido: 13 KB; leia a migração 20261208001000 e o vivo com pg_get_functiondef)

-- referência (não alterar sem justificativa)
-- public._restock_order_items(uuid,text)  md5=83fbc1a4a6fec657fea10d228e88d7a9  crlf=false  prod=MESMO  acl={postgres=X/postgres}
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

-- referência (não alterar sem justificativa)
-- public._carousel_restock_base(uuid,text)  md5=0e0450e15343cfe2ab646d21d43eb72d  crlf=false  prod=MESMO  acl={postgres=X/postgres}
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

-- referência (não alterar sem justificativa)
-- public._carousel_restock_components(uuid,text)  md5=b17061e201f8348f6cf7e3473abc89b1  crlf=false  prod=MESMO  acl={postgres=X/postgres}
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

-- referência (não alterar sem justificativa)
-- public._pdv_consume(uuid,text,numeric,text,uuid)  md5=1692d0faab59bdd29dfe714644cdb871  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_consume(sid uuid, operation text, val numeric, secret text, ref uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.pdv_approvals;
BEGIN
 IF secret IS NULL THEN RAISE EXCEPTION 'APPROVAL_REQUIRED: solicite autorização do gerente.'; END IF;
 SELECT * INTO a FROM public.pdv_approvals WHERE token_hash=public._sha256_hex(secret)
 AND requested_by=auth.uid() AND session_id=sid AND action=operation AND amount=val
 AND result='GRANTED' AND consumed_at IS NULL FOR UPDATE;
 IF a.id IS NULL OR a.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'APPROVAL_INVALID: solicite nova autorização.'; END IF;
 UPDATE public.pdv_approvals SET consumed_at=clock_timestamp(),consumed_ref=ref WHERE id=a.id;
 RETURN a.approver_id;
END $function$;

-- referência (não alterar sem justificativa)
-- public._pdv_cash_lock(text,text)  md5=b43842ce18792bfbfe3a5c78bb8b3eee  crlf=false  prod=AUSENTE  acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._pdv_cash_lock(token text, perm text)
 RETURNS pdv_cash_sessions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE d public.pdv_devices:=public._pdv_device_by_token(token);
 s public.pdv_cash_sessions;
BEGIN
 IF d.id IS NULL OR d.kind<>'POS' OR d.revoked_at IS NOT NULL THEN RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho inválido.'; END IF;
 IF NOT public._pdv_v2_enabled(d.tenant_id) THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV desativado.'; END IF;
 IF NOT EXISTS(SELECT FROM public.staff_profiles p JOIN public.tenant_users u USING(tenant_id,user_id)
 WHERE p.tenant_id=d.tenant_id AND p.user_id=auth.uid() AND p.active AND u.status='ACTIVE')
 OR (perm IS NOT NULL AND NOT public._store_user_permission(auth.uid(),d.tenant_id,perm))
 THEN RAISE EXCEPTION 'POS_FORBIDDEN: sem permissão para esta ação.'; END IF;
 IF NOT public._rate_limit_hit('pdv_cash',auth.uid()::text,d.tenant_id,120,60)
 THEN RAISE EXCEPTION 'RATE_LIMITED: tente novamente em instantes.'; END IF;
 SELECT * INTO s FROM public.pdv_cash_sessions WHERE tenant_id=d.tenant_id AND operator_id=auth.uid()
 AND (register_id=d.register_id OR (d.register_id IS NULL AND device_id=d.id))
 ORDER BY (status='OPEN') DESC,opened_at DESC LIMIT 1 FOR UPDATE;
 IF s.id IS NULL THEN RAISE EXCEPTION 'CASH_SESSION_REQUIRED: abra o caixa.'; END IF;
 IF s.status<>'OPEN' THEN RAISE EXCEPTION 'CASH_SESSION_CLOSED: caixa já fechado.'; END IF;
 RETURN s;
END $function$;


-- =====================================================================
-- === ADENDO 13/12/2026 ~12:45 BRT: ESTOQUE / LOTES — resposta à pausa do Codex na E21 ===
-- Lido ao vivo do STAGING (xpplivujnumamospioto) e conferido, somente leitura, na PRODUÇÃO (qjmhlbipmwobnuctzpft).
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) normalizado sem CR; crlf = o texto vivo contém \r.
-- RESULTADO: as 3 funções de gatilho de inventory_movements são BYTE A BYTE IGUAIS em staging e produção (texto bruto idêntico), todas sem CRLF.
-- =====================================================================
--
-- GATILHOS em public.inventory_movements (staging == produção):
--   CREATE TRIGGER stock_movement_append_only BEFORE DELETE OR UPDATE ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_reject_movement_mutation()
--   CREATE TRIGGER stock_movement_prepare BEFORE INSERT ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_prepare_movement()
--   CREATE TRIGGER stock_reserve_legacy_sale AFTER INSERT ON public.inventory_movements FOR EACH ROW EXECUTE FUNCTION _stock_reserve_legacy_sale()
--
-- CONSTRAINTS relevantes (staging == produção):
--   inventory_movements_lot_fk: FOREIGN KEY (tenant_id, lot_id) REFERENCES stock_lots(tenant_id, id) ON DELETE RESTRICT
--   inventory_movements_type_check: CHECK (((type)::text = ANY ((ARRAY['ENTRADA'::character varying, 'SAIDA'::character varying, 'VENDA'::character varying, 'ESTORNO'::character varying, 'AJUSTE'::character varying, 'PERDA'::character varying, 'OPENING_BALANCE'::character varying, 'RECEIPT'::character varying, 'RESERVATION'::character varying, 'SALE'::character varying, 'CONSUMPTION'::character varying, 'CANCEL_RELEASE'::character varying, 'CUSTOMER_RETURN'::character varying, 'LOSS'::character varying, 'DAMAGE'::character varying, 'EXPIRY'::character varying, 'COUNT_ADJUSTMENT'::character varying, 'TRANSFER_IN'::character varying, 'TRANSFER_OUT'::character varying, 'WEIGHT_CORRECTION'::character varying])::text[])))
--   lot_id uuid NULL; order_id uuid NULL; reference_id varchar NULL; reason text NOT NULL.
--
-- O QUE O GATILHO EXIGE (lido no corpo abaixo):
--   1. DAMAGE: exige reason não vazio (STOCK_REASON_REQUIRED) — junto com LOSS, EXPIRY, PERDA.
--   2. DAMAGE em produto com products.track_lots = true: exige lot_id NOT NULL, senão STOCK_LOT_REQUIRED — junto com RECEIPT, LOSS, EXPIRY, PERDA.
--   3. CUSTOMER_RETURN: NÃO exige lot_id (não está na lista) e NÃO exige reason especial. Funciona com lot_id NULL mesmo em produto controlado por lote.
--   4. O gatilho só preenche order_id quando order_id IS NULL e type IN ('VENDA','ESTORNO','SALE','CANCEL_RELEASE') a partir de reference_id.
--      CUSTOMER_RETURN e DAMAGE NÃO são preenchidos: a E21 deve gravar order_id explicitamente (e pode usar reference_id = id da devolução, como no prompt).
--   5. O gatilho NÃO altera products.stock_quantity: quem grava o movimento atualiza o saldo. DAMAGE de item avariado = registro de auditoria SEM mexer no saldo
--      (a venda já baixou; não voltar = não somar). Não copie o delta negativo de stock_record_movement, que baixa de novo.
--
-- COMO A VENDA DO PDV GRAVA inventory_movements:
--   pos_sale_v3 -> _insert_order_lines -> _carousel_insert_base insere type='VENDA', quantity negativa, reference_id = order_id::text,
--   SEM informar lot_id e SEM informar order_id (order_id é preenchido pelo gatilho nas linhas novas; linhas antigas anteriores ao gatilho têm order_id NULL
--   e só reference_id). Componentes de kit: _insert_order_lines insere 'VENDA' com reference_id = order_id::text, também sem lot_id.
--   NENHUM caminho de venda escolhe lote: lot_id da baixa original é NULL em 100% das linhas de staging e produção hoje, e nenhum produto tem track_lots = true
--   (staging 0/64, produção 0/330; stock_lots vazio no staging).
--   Consequência prática: para produto SEM track_lots, DAMAGE não exige lote. Para produto COM track_lots, a baixa original não terá lote identificável,
--   então a linha avariada deve ser bloqueada com erro claro (ex.: RETURN_LOT_REQUIRED) e documentada no PR; a devolução normal (CUSTOMER_RETURN) segue permitida.
--   Busca do lote original: WHERE tenant_id = ... AND product_id = ... AND type = 'VENDA' AND (order_id = v_order OR reference_id = v_order::text) AND lot_id IS NOT NULL.
--
-- public._stock_prepare_movement()  md5=ce960015ebd73251867a1d2af3c5f681  crlf=false  prod=MESMO(ce960015ebd73251867a1d2af3c5f681, crlf=false)  acl={postgres=X/postgres}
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
$function$
;

-- public._stock_reject_movement_mutation()  md5=1d3aeb0f2a1d8c51189992aaa966d4f9  crlf=false  prod=MESMO  acl={postgres=X/postgres}
CREATE OR REPLACE FUNCTION public._stock_reject_movement_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    RAISE EXCEPTION 'STOCK_LEDGER_APPEND_ONLY: corrections require a reversal movement';
END
$function$
;

-- public._stock_reserve_legacy_sale()  md5=c48aee3f71688edd577007b99cd635c2  crlf=false  prod=MESMO  acl={postgres=X/postgres}  (AFTER INSERT; só age em VENDA/SALE, ignora CUSTOMER_RETURN e DAMAGE)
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
$function$
;

-- referência: como a venda grava a baixa (não alterar)
-- public._carousel_insert_base(uuid,uuid,jsonb,numeric,numeric,text)  md5=22639ad594da83710889248c7f1172d2  crlf=false  prod=MESMO
-- public._insert_order_lines(uuid,uuid,jsonb,numeric,numeric,text)  md5=a7d9575a9527dfebe1c49f956b7a5d81  crlf=false  prod=MESMO
--   INSERT INTO public.inventory_movements (tenant_id, product_id, product_name, quantity, type, reference_id, reason, previous_stock, new_stock, created_by_name)
--   VALUES (p_tenant, v_pid, v_line ->> 'name', -v_qty, 'VENDA', p_order_id::text, ..., v_prev, v_prev - v_qty, p_actor);
--
-- referência: caminho manual de estoque (não alterar) — mostra a semântica de DAMAGE e lote
-- public.stock_record_movement(uuid,uuid,uuid,text,numeric,text,text,text,uuid,numeric)  md5=400d6ee86baefd0d5723b80be6fd9f0d  crlf=false  prod=MESMO
--   exige lot_code quando track_lots e p_type IN ('RECEIPT','LOSS','DAMAGE','EXPIRY'); CUSTOMER_RETURN não exige lote; DAMAGE aplica delta NEGATIVO no saldo quando chamado por essa função.
