BEGIN;
SET LOCAL lock_timeout='5s';

DO $$
BEGIN
 IF to_regprocedure('public.pdv_my_cash_session(text)') IS NULL
 OR to_regprocedure('public.pdv_open_cash_session(text,numeric,uuid)') IS NULL
 OR to_regprocedure('public.pdv_list_cash_sessions(uuid,text,integer)') IS NULL
 OR to_regprocedure('public._pdv_can_view_cash(uuid,uuid)') IS NULL
 OR to_regprocedure('public._pdv_device_by_token(text)') IS NULL
 OR to_regprocedure('public._pdv_v2_enabled(uuid)') IS NULL
 OR to_regprocedure('public._pdv_operator_name(uuid,uuid)') IS NULL
 OR to_regprocedure('public._rate_limit_hit(text,text,uuid,integer,integer)') IS NULL
 OR to_regprocedure('public._store_user_permission(uuid,uuid,text)') IS NULL
 OR to_regprocedure('public._sha256_hex(text)') IS NULL
 OR to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL
 OR to_regclass('private.pdv_e6_receipts') IS NULL
 OR to_regclass('public.pdv_cash_sessions') IS NULL
 OR to_regprocedure('public.pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)') IS NULL
 OR to_regprocedure('public.get_pdv_design(uuid)') IS NULL
 OR to_regprocedure('public.staff_verify_pin(uuid,text,text)') IS NULL
 OR to_regprocedure('public._store_role_defaults(text)') IS NULL
 OR to_regclass('public.pdv_cash_movements') IS NULL
 OR to_regclass('private.pdv_e16_restore') IS NOT NULL
 OR to_regclass('public.pdv_approvals') IS NOT NULL
 OR EXISTS (SELECT FROM pg_class WHERE relnamespace='public'::regnamespace AND
    (relname LIKE 'pdv_approvals_%' OR relname='pdv_cash_client_key'))
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN
 ('_pdv_cash_settings','_pdv_cash_lock','_pdv_cash_expected','_pdv_consume','_pdv_approval_guard',
 'pdv_grant_approval','pdv_cash_movement','pdv_close_cash_session','pdv_my_cash_summary'))
 OR EXISTS (SELECT FROM information_schema.columns WHERE table_schema='public' AND table_name='pdv_cash_movements' AND column_name='client_key')
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: dependências ou objetos E16'; END IF;
END $$;

CREATE TABLE private.pdv_e16_restore(original text, original_check text, patched text, patched_check text);
REVOKE ALL ON private.pdv_e16_restore FROM PUBLIC,anon,authenticated,service_role;

DO $$
DECLARE
 original text := pg_get_functiondef('public._store_role_defaults(text)'::regprocedure);
 patched text := replace(original,E'\r','');
 old_check text;
 new_check text;
BEGIN
 SELECT pg_get_constraintdef(oid) INTO old_check FROM pg_constraint
 WHERE conrelid='public.store_role_permissions'::regclass AND conname='store_role_permissions_permission_check';
 IF md5(patched)<>'d95d6922db1d64a849334bde6d321b0b'
 OR replace(old_check,E'\r','') IS DISTINCT FROM $check$CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text])))$check$
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: permissões divergentes'; END IF;
 patched := replace(patched, $a$'pdv_manage_design']$a$,
 $a$'pdv_manage_design','pdv_cash_movement','pdv_close_register','pdv_approve','pdv_view_other_registers']$a$);
 patched := replace(patched,$a$'pdv_discount']$a$,$a$'pdv_discount','pdv_cash_movement','pdv_close_register']$a$);
 new_check := replace(replace(old_check,E'\r',''),']',
 $a$, 'pdv_cash_movement'::text, 'pdv_close_register'::text, 'pdv_approve'::text, 'pdv_view_other_registers'::text]$a$);
 EXECUTE patched;
 ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check;
 EXECUTE 'ALTER TABLE public.store_role_permissions ADD CONSTRAINT store_role_permissions_permission_check '||new_check;
 INSERT INTO private.pdv_e16_restore VALUES(original,old_check,patched,new_check);
END $$;

ALTER TABLE public.pdv_cash_movements ADD COLUMN client_key uuid;
CREATE UNIQUE INDEX pdv_cash_client_key ON public.pdv_cash_movements(session_id,client_key) WHERE client_key IS NOT NULL;

CREATE TABLE public.pdv_approvals(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.tenants(id),
 session_id uuid,
 action text NOT NULL CHECK(action IN ('WITHDRAWAL','CLOSE_DIFFERENCE')),
 amount numeric(12,2),
 requested_by uuid NOT NULL,
 approver_id uuid,
 approver_username text CHECK(length(approver_username)<=60),
 result text NOT NULL CHECK(result IN ('GRANTED','DENIED','BAD_CREDENTIALS','LOCKED','RATE_LIMITED')),
 token_hash text UNIQUE,
 expires_at timestamptz,
 consumed_at timestamptz,
 consumed_ref uuid,
 device_id uuid,
 created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(tenant_id,session_id) REFERENCES public.pdv_cash_sessions(tenant_id,id),
 CHECK((result='GRANTED')=(token_hash IS NOT NULL) AND (result='GRANTED')=(expires_at IS NOT NULL)),
 CHECK((consumed_at IS NULL)=(consumed_ref IS NULL))
);
ALTER TABLE public.pdv_approvals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pdv_approvals FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX pdv_approvals_recent ON public.pdv_approvals(tenant_id,created_at DESC);
CREATE INDEX pdv_approvals_session ON public.pdv_approvals(session_id);

CREATE FUNCTION public._pdv_approval_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
   IF OLD.result='GRANTED' AND OLD.consumed_at IS NULL AND NEW.consumed_at IS NOT NULL AND NEW.consumed_ref IS NOT NULL
     AND to_jsonb(OLD)-'consumed_at'-'consumed_ref'=to_jsonb(NEW)-'consumed_at'-'consumed_ref'
   THEN RETURN NEW; END IF;
 END IF;
 RAISE EXCEPTION 'IMMUTABLE: autorização protegida.';
END $$;
CREATE TRIGGER approval_guard BEFORE UPDATE OR DELETE ON public.pdv_approvals FOR EACH ROW EXECUTE FUNCTION public._pdv_approval_guard();
CREATE TRIGGER approval_truncate BEFORE TRUNCATE ON public.pdv_approvals EXECUTE FUNCTION public._pdv_approval_guard();

CREATE FUNCTION public._pdv_cash_settings(p_tenant uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object(
 'pdv_blind_close',CASE WHEN jsonb_typeof(c->'pdv_blind_close')='boolean' THEN c->'pdv_blind_close' ELSE 'true'::jsonb END,
 'pdv_show_difference',c->'pdv_show_difference' IS NOT DISTINCT FROM 'true'::jsonb,
 'pdv_withdrawal_limit',CASE WHEN jsonb_typeof(w)='number' AND w>='0'::jsonb THEN w ELSE '200'::jsonb END,
 'pdv_close_diff_limit',CASE WHEN jsonb_typeof(d)='number' AND d>='0'::jsonb THEN d ELSE '5'::jsonb END)
 FROM (SELECT config c,config->'pdv_withdrawal_limit' w,config->'pdv_close_diff_limit' d
 FROM (SELECT (SELECT config FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos') config) settings) m
$$;

CREATE FUNCTION public._pdv_cash_lock(token text,perm text) RETURNS public.pdv_cash_sessions
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;

CREATE FUNCTION public._pdv_cash_expected(sid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_object_agg(k,total) FROM (
 SELECT k,coalesce(sum(CASE WHEN kind IN ('WITHDRAWAL','REFUND') THEN -amount ELSE amount END),0) total
 FROM unnest(ARRAY['CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER']) k
 LEFT JOIN public.pdv_cash_movements ON session_id=sid AND method=k GROUP BY k) totals
$$;

CREATE FUNCTION public.pdv_grant_approval(p_device_token text,p_action text,p_amount numeric,p_approver_username text,p_pin text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;

CREATE FUNCTION public._pdv_consume(sid uuid,operation text,val numeric,secret text,ref uuid) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a public.pdv_approvals;
BEGIN
 IF secret IS NULL THEN RAISE EXCEPTION 'APPROVAL_REQUIRED: solicite autorização do gerente.'; END IF;
 SELECT * INTO a FROM public.pdv_approvals WHERE token_hash=public._sha256_hex(secret)
 AND requested_by=auth.uid() AND session_id=sid AND action=operation AND amount=val
 AND result='GRANTED' AND consumed_at IS NULL FOR UPDATE;
 IF a.id IS NULL OR a.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'APPROVAL_INVALID: solicite nova autorização.'; END IF;
 UPDATE public.pdv_approvals SET consumed_at=clock_timestamp(),consumed_ref=ref WHERE id=a.id;
 RETURN a.approver_id;
END $$;

CREATE FUNCTION public.pdv_cash_movement(p_device_token text,p_kind text,p_amount numeric,p_reason_code text,p_reason_text text,p_client_key uuid,p_approval_token text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;

CREATE FUNCTION public.pdv_close_cash_session(p_device_token text,p_counted jsonb,p_notes text DEFAULT NULL,p_approval_token text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;

CREATE FUNCTION public.pdv_my_cash_summary(p_device_token text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;
REVOKE ALL ON FUNCTION public._pdv_approval_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public._pdv_cash_settings(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public._pdv_cash_lock(text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public._pdv_cash_expected(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.pdv_grant_approval(text,text,numeric,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_grant_approval(text,text,numeric,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public._pdv_consume(uuid,text,numeric,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.pdv_cash_movement(text,text,numeric,text,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_cash_movement(text,text,numeric,text,text,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_close_cash_session(text,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_close_cash_session(text,jsonb,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.pdv_my_cash_summary(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_my_cash_summary(text) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
