-- E22: definições vivas lidas do STAGING (xpplivujnumamospioto) em 13/12/2026, após E6+E9+E10+E16+E17+E15+E18+E21.
-- md5 = md5(replace(pg_get_functiondef(oid), E'\r','')) (normalizado sem CR). "crlf" = o texto vivo contém \r. Nenhuma função abaixo tem CRLF (staging e produção).
-- PRODUÇÃO (qjmhlbipmwobnuctzpft) ainda não tem E6..E21 (pacote acumulado aguarda o PC do David). "prod=MESMO" = mesmo md5 em produção hoje.
-- Se a E22 alterar alguma destas funções: guarda por md5 normalizado, salvar o texto original exato (com \r se houver) em private.pdv_e22_restore, rollback byte-idêntico,
-- e o PGlite deve provar as variantes LF e CRLF. NUNCA usar _store_tool_enabled(t,'pos') (store_tools só aceita 'waiter' e 'kitchen').
--
-- === FATOS JÁ EXISTENTES (staging == produção) ===
-- pdv_devices.kind CHECK: CHECK ((kind = ANY (ARRAY['POS'::text, 'CUSTOMER_DISPLAY'::text])))  -> o tipo CUSTOMER_DISPLAY JÁ existe (E4); não recriar.
-- pdv_devices: id uuid NO, tenant_id uuid NO, register_id uuid YES, kind text NO, name text NO, token_hash text NO, user_agent text YES, created_by uuid YES, created_at timestamp with time zone NO, last_seen_at timestamp with time zone YES, revoked_at timestamp with time zone YES, revoked_by uuid YES
-- pdv_pairing_codes: id,tenant_id,code_hash,kind,register_id,device_name,created_by,created_at,expires_at,used_at,used_by_device  (código de 10 min, uso único, já tem kind e register_id)
-- pdv_registers já tem a coluna customer_display_enabled (lida por pdv_device_context).
-- realtime.messages: NENHUMA policy em staging nem produção. O aparelho CUSTOMER_DISPLAY não tem usuário/JWT (só token de aparelho),
--   então canal Realtime "private" com policy por auth.uid() NÃO serve para ele sem expor dados; ver decisão no E22_prompt.md.
-- Tabelas pdv_* em staging: pdv_screensaver_media, pdv_approvals, pdv_scale_settings, pdv_return_items, pdv_returns, pdv_devices, pdv_pairing_codes, pdv_registers, pdv_cash_movements, pdv_cash_sessions, pdv_product_barcode_keys, pdv_sale_payments
-- Tabelas pdv_* em produção hoje: pdv_cash_movements, pdv_cash_sessions, pdv_devices, pdv_pairing_codes, pdv_product_barcode_keys, pdv_registers

-- public._pdv_device_by_token(text)  md5=e6c7f976171b491ad850f7c77215eb5d  crlf=false  prod=MESMO crlf=false  acl={postgres=X/postgres}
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

-- public.pdv_create_pairing_code(uuid,text,uuid,text)  md5=a3b354de8b267f324dbc1c5c727095fb  crlf=false  prod=MESMO crlf=false  acl={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_create_pairing_code(p_tenant uuid, p_kind text, p_register uuid DEFAULT NULL::uuid, p_device_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_code text; v_exp timestamptz := now() + interval '10 minutes'; v_name text := NULLIF(btrim(COALESCE(p_device_name, '')), '');
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  IF COALESCE(p_kind, '') NOT IN ('POS','CUSTOMER_DISPLAY') THEN
    RAISE EXCEPTION 'INVALID_INPUT: tipo de aparelho inválido.' USING ERRCODE = '22023';
  END IF;
  IF v_name IS NOT NULL AND length(v_name) > 40 THEN
    RAISE EXCEPTION 'INVALID_INPUT: nome do aparelho com até 40 caracteres.' USING ERRCODE = '22023';
  END IF;
  IF p_register IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pdv_registers WHERE id = p_register AND tenant_id = p_tenant AND active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public._rate_limit_hit('pdv_code', auth.uid()::text, p_tenant, 20, 600) THEN
    RAISE EXCEPTION 'RATE_LIMITED: muitos códigos gerados; aguarde alguns minutos.' USING ERRCODE = 'P0429';
  END IF;
  IF (SELECT count(*) FROM public.pdv_pairing_codes WHERE tenant_id = p_tenant AND used_at IS NULL AND expires_at > now()) >= 5 THEN
    RAISE EXCEPTION 'TOO_MANY_CODES: já existem 5 códigos válidos; use um deles ou aguarde expirar.' USING ERRCODE = 'P0429';
  END IF;
  LOOP
    v_code := public._pdv_new_code();
    BEGIN
      INSERT INTO public.pdv_pairing_codes(tenant_id, code_hash, kind, register_id, device_name, created_by, expires_at)
      VALUES (p_tenant, public._sha256_hex('pdv-code:' || v_code), p_kind, p_register, v_name, auth.uid(), v_exp);
      EXIT;
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
  END LOOP;
  RETURN jsonb_build_object('code', v_code, 'expires_at', v_exp, 'kind', p_kind);
END $function$
;

-- public.pdv_device_context(text)  md5=671f7e71dd6e99d21e39c81ef7acf7c3  crlf=false  prod=MESMO crlf=false  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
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

-- public.pdv_pix_ready(uuid)  md5=df1d8a23ec6b884beff46f57dd157ac3  crlf=false  prod=AUSENTE  acl={postgres=X/postgres,service_role=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_pix_ready(p_order uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$
;

-- public.pdv_redeem_pairing_code(text,text,text)  md5=a28dc5b7879e6969dc94e6cbd537538a  crlf=false  prod=MESMO crlf=false  acl={postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_redeem_pairing_code(p_code text, p_device_name text DEFAULT NULL::text, p_user_agent text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_code text := upper(regexp_replace(COALESCE(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  v_c public.pdv_pairing_codes; v_token text; v_dev uuid; v_t record;
BEGIN
  -- Sem RAISE daqui em diante nos caminhos de erro: o RAISE desfaria o contador de tentativas.
  IF NOT public._rate_limit_hit('pdv_redeem', public._pdv_client_ip_hash(), NULL, 10, 600) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED', 'message', 'Muitas tentativas. Aguarde alguns minutos e tente de novo.');
  END IF;
  IF length(v_code) <> 8 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAIRING_CODE_INVALID', 'message', 'Código inválido ou expirado. Gere um novo no painel.');
  END IF;
  SELECT * INTO v_c FROM public.pdv_pairing_codes WHERE code_hash = public._sha256_hex('pdv-code:' || v_code) FOR UPDATE;
  IF NOT FOUND OR v_c.used_at IS NOT NULL OR v_c.expires_at <= now() OR NOT public._pdv_v2_enabled(v_c.tenant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAIRING_CODE_INVALID', 'message', 'Código inválido ou expirado. Gere um novo no painel.');
  END IF;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO public.pdv_devices(tenant_id, register_id, kind, name, token_hash, user_agent, created_by, last_seen_at)
  VALUES (v_c.tenant_id,
          CASE WHEN EXISTS (SELECT 1 FROM public.pdv_registers r WHERE r.id = v_c.register_id AND r.active) THEN v_c.register_id END,
          v_c.kind,
          left(COALESCE(NULLIF(btrim(p_device_name), ''), v_c.device_name, CASE v_c.kind WHEN 'POS' THEN 'PDV' ELSE 'Tela do cliente' END), 40),
          public._pdv_token_hash(v_token), left(p_user_agent, 200), v_c.created_by, now())
  RETURNING id INTO v_dev;
  UPDATE public.pdv_pairing_codes SET used_at = now(), used_by_device = v_dev WHERE id = v_c.id;
  SELECT id, name, slug INTO v_t FROM public.tenants WHERE id = v_c.tenant_id;
  RETURN jsonb_build_object('ok', true, 'device_token', v_token, 'device_id', v_dev, 'kind', v_c.kind,
                            'tenant_id', v_t.id, 'store_name', v_t.name, 'slug', v_t.slug);
END $function$
;

-- public.pdv_revoke_device(uuid)  md5=e17f303fb011a22845e96917cf7c1733  crlf=false  prod=MESMO crlf=false  acl={postgres=X/postgres,authenticated=X/postgres}
CREATE OR REPLACE FUNCTION public.pdv_revoke_device(p_device uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_tenant uuid;
BEGIN
  SELECT tenant_id INTO v_tenant FROM public.pdv_devices WHERE id = p_device;
  IF v_tenant IS NULL OR NOT public._pdv_is_manager(v_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: aparelho não encontrado ou sem permissão.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.pdv_devices SET revoked_at = COALESCE(revoked_at, now()), revoked_by = COALESCE(revoked_by, auth.uid()) WHERE id = p_device;
END $function$
;
