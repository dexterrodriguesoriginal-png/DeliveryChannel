BEGIN;
SET LOCAL lock_timeout='5s';

DO $$
DECLARE obj text;
BEGIN
 IF to_regclass('private.pdv_e24_restore') IS NULL
 OR to_regclass('private.pdv_e30_restore') IS NOT NULL
 OR to_regclass('private.pdv_v2_allowlist') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace IN ('public'::regnamespace,'private'::regnamespace)
   AND proname IN ('pdv_set_v2','pdv_migration_checklist','_pdv_v2_allowlisted'))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
 FOREACH obj IN ARRAY ARRAY['tenants','tenant_modules','tenant_users','staff_profiles','store_role_permissions',
 'pdv_registers','pdv_devices','pdv_cash_sessions','products','tenant_pdv_design','pdv_scale_settings','totem_payment_attempts','orders'] LOOP
  IF to_regclass('public.'||obj) IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',obj; END IF;
 END LOOP;
 FOREACH obj IN ARRAY ARRAY['auth.uid()','public._pdv_v2_enabled(uuid)','public._tenant_role_of_caller(uuid)',
 'public._store_user_permission(uuid,uuid,text)','public.log_audit_event(varchar,varchar,text,varchar,text,text,uuid)'] LOOP
  IF to_regprocedure(obj) IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',obj; END IF;
 END LOOP;
END $$;

CREATE TABLE private.pdv_e30_restore(signature text PRIMARY KEY, original text, digest text);
CREATE TABLE private.pdv_v2_allowlist(
 tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
 allowed_at timestamptz NOT NULL DEFAULT now(), note text
);
ALTER TABLE private.pdv_v2_allowlist ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.pdv_v2_allowlist, private.pdv_e30_restore FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO private.pdv_v2_allowlist(tenant_id)
 SELECT id FROM public.tenants WHERE id IN ('69f2f7eb-560c-409c-8d68-cfcfbcbf83f5','5a000000-0000-4000-8000-00000000000a')
 ORDER BY (id='69f2f7eb-560c-409c-8d68-cfcfbcbf83f5') DESC LIMIT 1 ON CONFLICT DO NOTHING;

DO $$
DECLARE sig text; def text; hashes text[]; marker text; patch text;
BEGIN
 FOR sig,hashes IN VALUES
 ('public.process_pos_sale_atomic(uuid,jsonb,text,text,text,uuid,text,uuid,text)',ARRAY['039b03f37f8bed5831b2ca77a131b8e6']),
 ('public.process_pos_sale_atomic_v2(uuid,jsonb,text,text,text,uuid,text,uuid,text)',ARRAY['56e6d88b9ff7bd135a3450ab88567771']),
 ('public.set_tenant_module(uuid,text,boolean,jsonb)',ARRAY['4ed5b9dc02cdce981fdccfd4c0b6e73f','9cc142d9953cd43c060b74b25a4818e5'])
 LOOP
  def := pg_get_functiondef(to_regprocedure(sig));
  IF def IS NULL OR md5(replace(def,E'\r','')) <> ALL(hashes) THEN
   RAISE EXCEPTION 'PRECONDITION_FAILED: %',sig;
  END IF;
  INSERT INTO private.pdv_e30_restore(signature,original) VALUES(sig,def);
  IF sig LIKE 'public.set%' THEN
   -- Serialize the read of the protected key with pdv_set_v2.
   marker := '  SELECT tm.enabled, tm.config';
   def := replace(def,marker,$lock$  IF p_key = 'pos' THEN
    PERFORM 1 FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos' FOR UPDATE;
  END IF;
$lock$||marker);
   marker := '  INSERT INTO public.tenant_modules';
   patch := $guard$  IF p_key = 'pos' THEN
    IF v_previous_config -> 'pdv_v2' IS NOT NULL THEN
      IF jsonb_typeof(v_config) <> 'object' THEN v_config := '{}'::jsonb; END IF;
      v_config := jsonb_set(v_config, '{pdv_v2}', v_previous_config -> 'pdv_v2');
    ELSIF jsonb_typeof(v_config) = 'object' THEN
      v_config := v_config - 'pdv_v2';
    END IF;
  END IF;
$guard$;
   EXECUTE replace(def,marker,patch||marker);
  ELSE
   patch := $guard$
    IF public._pdv_v2_enabled(p_tenant_id) THEN
        RAISE EXCEPTION 'PDV_V2_ACTIVE: esta loja usa o PDV novo; abra o caixa pelo aparelho pareado.';
    END IF;$guard$;
   EXECUTE regexp_replace(def,'BEGIN','BEGIN'||patch);
  END IF;
 END LOOP;
END $$;

CREATE FUNCTION private._pdv_v2_allowlisted(uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT FROM private.pdv_v2_allowlist WHERE tenant_id=$1)
$$;
REVOKE ALL ON FUNCTION private._pdv_v2_allowlisted(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.pdv_migration_checklist(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 reg boolean; device boolean; sellers int; used boolean; rules boolean; opened boolean;
 total int; priced int; coded int; weight boolean; design boolean; scale boolean;
 pending int; legacy int; fiscal boolean; items jsonb;
BEGIN
 IF coalesce(public._tenant_role_of_caller(p_tenant),'') NOT IN ('OWNER','MANAGER') THEN
  RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501';
 END IF;
 reg := EXISTS(SELECT FROM public.pdv_registers WHERE tenant_id=p_tenant AND active);
 device := EXISTS(SELECT FROM public.pdv_devices d JOIN public.pdv_registers r
  ON r.tenant_id=d.tenant_id AND r.id=d.register_id AND r.active
  WHERE d.tenant_id=p_tenant AND d.kind='POS' AND d.revoked_at IS NULL);
 SELECT count(*),coalesce(bool_or(EXISTS(SELECT FROM public.pdv_cash_sessions s
   WHERE s.tenant_id=p_tenant AND s.operator_id=u.user_id)),false)
 INTO sellers,used FROM public.tenant_users u WHERE u.tenant_id=p_tenant AND u.status='ACTIVE'
 AND public._store_user_permission(u.user_id,p_tenant,'pdv_sell')
 AND NOT EXISTS(SELECT FROM public.staff_profiles sp WHERE sp.tenant_id=p_tenant AND sp.user_id=u.user_id AND NOT sp.active);
 opened := EXISTS(SELECT FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND status='OPEN');
 rules := EXISTS(SELECT FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos'
  AND jsonb_typeof(config->'pdv_blind_close')='boolean' AND jsonb_typeof(config->'pdv_show_difference')='boolean'
  AND jsonb_typeof(config->'pdv_withdrawal_limit')='number' AND jsonb_typeof(config->'pdv_close_diff_limit')='number');
 SELECT count(*),count(*) FILTER(WHERE price>0),
  count(*) FILTER(WHERE nullif(trim(barcode),'') IS NOT NULL OR nullif(trim(scale_plu),'') IS NOT NULL),
  bool_or(sold_by_weight) INTO total,priced,coded,weight FROM public.products WHERE tenant_id=p_tenant AND is_active;
 design := EXISTS(SELECT FROM public.tenant_pdv_design WHERE tenant_id=p_tenant AND published_at IS NOT NULL);
 scale := EXISTS(SELECT FROM public.pdv_scale_settings WHERE tenant_id=p_tenant AND enabled)
  OR EXISTS(SELECT FROM public.pdv_registers WHERE tenant_id=p_tenant AND active AND scale_enabled);
 SELECT count(*) INTO pending FROM public.totem_payment_attempts a JOIN public.orders o ON o.tenant_id=a.tenant_id AND o.id=a.order_id
 WHERE a.tenant_id=p_tenant AND a.provider='manual' AND a.status='awaiting' AND a.expires_at>now()
 AND o.payment_status='PENDING' AND o.status='PENDING';
 SELECT count(*) INTO legacy FROM public.orders WHERE tenant_id=p_tenant AND origin='pos'
 AND cash_session_id IS NULL AND created_at>=now()-interval '30 days';
 fiscal := EXISTS(SELECT FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='nota_fiscal' AND enabled);

 SELECT jsonb_agg(jsonb_build_object('id',id,'required',n<=4,'label',label,
  'status',CASE WHEN ok THEN 'ok' WHEN n<=4 THEN 'pendente' ELSE 'atenção' END) ORDER BY n)
 INTO items FROM (VALUES
 (1,'register',reg,'Caixa ativo'),
 (2,'device',device,'Aparelho pareado e vinculado ao caixa'),
 (3,'operators',sellers>0,format('%s operadores com permissão de venda · %s',sellers,
  CASE WHEN used THEN 'já abriram caixa' ELSE 'sem abertura anterior' END)),
 (4,'rules',rules,'Regras salvas · sangria, diferenças e fechamento cego'),
 (5,'products',total>0 AND priced=total AND coded=total,
  format('%s produtos ativos · %s com preço (%s%%) · %s com barras ou PLU (%s%%)',total,priced,
   coalesce(round(100.0*priced/nullif(total,0)),0),coded,coalesce(round(100.0*coded/nullif(total,0)),0))),
 (6,'design',design,'Aparência publicada'),
 (7,'scale',scale,'Balança configurada'),
 (8,'totem',pending=0,format('%s pagamentos do totem pendentes',pending)),
 (9,'legacy',legacy=0,format('%s vendas sem sessão nos últimos 30 dias',legacy)),
 (10,'fiscal',NOT fiscal,'Nota fiscal no PDV novo chega na E25')
 ) AS steps(n,id,ok,label) WHERE n<>7 OR weight;
 RETURN jsonb_build_object('ready',reg AND device AND sellers>0 AND rules,'items',items,'open',opened,
  'enabled',public._pdv_v2_enabled(p_tenant),'allowlisted',private._pdv_v2_allowlisted(p_tenant));
END $$;

CREATE FUNCTION public.pdv_set_v2(p_tenant uuid,p_enabled boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE cfg jsonb; next_cfg jsonb; pos boolean;
BEGIN
 IF public._tenant_role_of_caller(p_tenant) IS DISTINCT FROM 'OWNER' THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_enabled IS NULL THEN RAISE EXCEPTION 'INVALID_INPUT'; END IF;
 SELECT enabled,config INTO pos,cfg FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos' FOR UPDATE;
 IF p_enabled THEN
  IF NOT private._pdv_v2_allowlisted(p_tenant) THEN
   RAISE EXCEPTION 'PDV_V2_NOT_RELEASED: o PDV novo ainda não foi liberado para sua loja.';
  END IF;
  IF pos IS NOT TRUE OR NOT (public.pdv_migration_checklist(p_tenant)->>'ready')::boolean THEN
   RAISE EXCEPTION 'PDV_NOT_READY';
  END IF;
 ELSIF EXISTS(SELECT FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND status='OPEN') THEN
  RAISE EXCEPTION 'CASH_SESSION_OPEN';
 END IF;
 next_cfg := CASE WHEN jsonb_typeof(cfg)='object' THEN cfg ELSE '{}'::jsonb END;
 next_cfg := CASE WHEN p_enabled THEN next_cfg||'{"pdv_v2":true}'::jsonb ELSE next_cfg-'pdv_v2' END;
 IF pos IS NOT NULL AND next_cfg IS DISTINCT FROM cfg THEN
  UPDATE public.tenant_modules SET config=next_cfg,updated_by=auth.uid(),updated_at=now()
   WHERE tenant_id=p_tenant AND module_key='pos';
  PERFORM public.log_audit_event('PDV_V2_CHANGED','tenant_modules','Alteração do PDV novo','pos',
   (cfg->'pdv_v2')::text,p_enabled::text,p_tenant);
 END IF;
 RETURN public.pdv_migration_checklist(p_tenant);
END $$;
REVOKE ALL ON FUNCTION public.pdv_migration_checklist(uuid),public.pdv_set_v2(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_migration_checklist(uuid),public.pdv_set_v2(uuid,boolean) TO authenticated;
INSERT INTO private.pdv_e30_restore(signature) VALUES ('private._pdv_v2_allowlisted(uuid)'),
 ('public.pdv_migration_checklist(uuid)'),('public.pdv_set_v2(uuid,boolean)');
UPDATE private.pdv_e30_restore r SET digest=(SELECT md5(pg_get_functiondef(oid)||coalesce(proacl::text,'')) FROM pg_proc WHERE oid=r.signature::regprocedure);
NOTIFY pgrst,'reload schema';
COMMIT;
