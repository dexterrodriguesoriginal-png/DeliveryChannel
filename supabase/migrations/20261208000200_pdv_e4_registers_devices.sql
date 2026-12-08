-- Migration: 20261208000200_pdv_e4_registers_devices.sql
-- Rollback:  supabase/rollback/20261208000200_pdv_e4_registers_devices_down.sql
-- PDV v2 — Etapa E4 (docs/pdv/plano_pdv.md §4.2 e §5.2): caixas (registros), aparelhos e pareamento.
--
-- Aditiva: só cria objetos novos. NÃO redefine nenhuma função existente (o PRE aborta se qualquer
-- nome novo já existir, para nunca sobrescrever uma definição viva).
-- Aparelho pareado recebe um token aleatório (64 hex) mostrado UMA vez; o banco guarda só o SHA-256.
-- Código de pareamento: 8 caracteres, 10 minutos, uso único, guardado só como SHA-256.
-- Gestão (criar caixa, gerar código, revogar) só para OWNER/MANAGER ativos da loja.
-- Tudo (menos revogar) exige o interruptor da loja: módulo `pos` ligado com config.pdv_v2 = true (E0).
-- O pareamento anônimo devolve erros em jsonb (sem RAISE) para o contador de tentativas por IP persistir.
-- Nenhuma função apaga caixas ou aparelhos: caixa é desativado, aparelho é revogado.
BEGIN;

DO $pre$
DECLARE v_name text;
BEGIN
  IF to_regclass('public.tenants') IS NULL OR to_regclass('public.tenant_users') IS NULL
   OR to_regclass('public.staff_profiles') IS NULL OR to_regclass('public.tenant_modules') IS NULL
   OR to_regclass('public.tenant_themes') IS NULL
   OR to_regprocedure('public._sha256_hex(text)') IS NULL
   OR to_regprocedure('public._rate_limit_hit(text,text,uuid,integer,integer)') IS NULL
   OR to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL THEN
    RAISE EXCEPTION 'PDV E4 PRE: pré-requisitos ausentes (E1 staff_profiles, _sha256_hex, _rate_limit_hit, pgcrypto)';
  END IF;
  FOREACH v_name IN ARRAY ARRAY['public.pdv_registers','public.pdv_devices','public.pdv_pairing_codes'] LOOP
    IF to_regclass(v_name) IS NOT NULL THEN RAISE EXCEPTION 'PDV E4 PRE: % já existe; nada foi alterado', v_name; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN (
      '_pdv_v2_enabled','_pdv_is_manager','_pdv_require_manager','_pdv_new_code','_pdv_token_hash','_pdv_client_ip_hash','_pdv_device_by_token',
      'pdv_list_registers','pdv_save_register','pdv_list_devices','pdv_create_pairing_code','pdv_revoke_device',
      'pdv_set_device_register','pdv_redeem_pairing_code','pdv_device_context')) THEN
    RAISE EXCEPTION 'PDV E4 PRE: já existe função com nome do PDV E4; nada foi alterado (não sobrescrevemos funções vivas)';
  END IF;
END
$pre$;

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------
CREATE TABLE public.pdv_registers (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id                 uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  number                    integer NOT NULL CHECK (number BETWEEN 1 AND 999),
  name                      text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 40),
  active                    boolean NOT NULL DEFAULT true,
  scale_enabled             boolean NOT NULL DEFAULT false,
  scale_protocol            text NOT NULL DEFAULT 'NONE' CHECK (scale_protocol IN ('NONE','TOLEDO_PRT','FILIZOLA','ELGIN_DP')),
  scale_baud                integer NOT NULL DEFAULT 9600 CHECK (scale_baud IN (2400,4800,9600,19200)),
  customer_display_enabled  boolean NOT NULL DEFAULT false,
  printer                   jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(printer) = 'object' AND length(printer::text) <= 4000),
  created_by                uuid,
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, number),
  UNIQUE (tenant_id, id)
);

CREATE TABLE public.pdv_devices (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  register_id   uuid,
  kind          text NOT NULL CHECK (kind IN ('POS','CUSTOMER_DISPLAY')),
  name          text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 40),
  token_hash    text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  user_agent    text CHECK (user_agent IS NULL OR length(user_agent) <= 200),
  created_by    uuid,
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_seen_at  timestamptz,
  revoked_at    timestamptz,
  revoked_by    uuid,
  FOREIGN KEY (tenant_id, register_id) REFERENCES public.pdv_registers(tenant_id, id)
);
CREATE INDEX pdv_devices_tenant_idx ON public.pdv_devices (tenant_id, revoked_at);

CREATE TABLE public.pdv_pairing_codes (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id       uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  code_hash       text NOT NULL UNIQUE CHECK (code_hash ~ '^[0-9a-f]{64}$'),
  kind            text NOT NULL CHECK (kind IN ('POS','CUSTOMER_DISPLAY')),
  register_id     uuid,
  device_name     text CHECK (device_name IS NULL OR length(btrim(device_name)) BETWEEN 1 AND 40),
  created_by      uuid NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NOT NULL,
  used_at         timestamptz,
  used_by_device  uuid REFERENCES public.pdv_devices(id),
  FOREIGN KEY (tenant_id, register_id) REFERENCES public.pdv_registers(tenant_id, id)
);
CREATE INDEX pdv_pairing_codes_tenant_idx ON public.pdv_pairing_codes (tenant_id, expires_at) WHERE used_at IS NULL;

ALTER TABLE public.pdv_registers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pdv_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pdv_pairing_codes ENABLE ROW LEVEL SECURITY;
-- Sem políticas: leitura e escrita só por RPCs SECURITY DEFINER. token_hash/code_hash nunca saem pelo PostgREST.
REVOKE ALL ON TABLE public.pdv_registers, public.pdv_devices, public.pdv_pairing_codes FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.pdv_registers, public.pdv_devices, public.pdv_pairing_codes TO service_role;

COMMENT ON TABLE public.pdv_registers IS 'PDV v2: caixas (ponto físico/lógico). Desativado em vez de apagado.';
COMMENT ON TABLE public.pdv_devices IS 'PDV v2: aparelhos pareados (PDV ou tela do cliente). Só o SHA-256 do token; revogado não entra.';
COMMENT ON TABLE public.pdv_pairing_codes IS 'PDV v2: códigos de pareamento (8 caracteres, 10 min, uso único). Só o SHA-256.';

-- ---------------------------------------------------------------------------
-- 2. Funções internas
-- ---------------------------------------------------------------------------
-- Interruptor do PDV v2 da loja (E0): módulo `pos` ligado e config.pdv_v2 = true (booleano de verdade).
CREATE FUNCTION public._pdv_v2_enabled(p_tenant uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.tenant_modules m JOIN public.tenants t ON t.id = m.tenant_id
    WHERE m.tenant_id = p_tenant AND m.module_key = 'pos' AND m.enabled AND t.status = 'ACTIVE'
      AND COALESCE(m.config, '{}'::jsonb) -> 'pdv_v2' = 'true'::jsonb);
$$;

CREATE FUNCTION public._pdv_is_manager(p_tenant uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id = tu.tenant_id
    WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE'
      AND tu.role_id IN ('OWNER','MANAGER'));
$$;

CREATE FUNCTION public._pdv_require_manager(p_tenant uuid) RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT public._pdv_is_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente o dono ou o gerente gerencia caixas e aparelhos.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(p_tenant) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
END $$;

CREATE FUNCTION public._pdv_new_code() RETURNS text
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE a constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ'; b bytea := extensions.gen_random_bytes(8); r text := ''; i int;
BEGIN
  FOR i IN 0..7 LOOP r := r || substr(a, (get_byte(b, i) % length(a)) + 1, 1); END LOOP;
  RETURN r;
END $$;

CREATE FUNCTION public._pdv_token_hash(p_token text) RETURNS text
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN p_token IS NOT NULL AND p_token ~ '^[0-9a-f]{64}$' THEN public._sha256_hex('pdv-device:' || p_token) END;
$$;

-- IP do cliente (último salto do proxy), só como hash, para limitar tentativas de pareamento anônimas.
CREATE FUNCTION public._pdv_client_ip_hash() RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE h jsonb := COALESCE(NULLIF(current_setting('request.headers', true), '')::jsonb, '{}'::jsonb); ip text;
BEGIN
  ip := COALESCE(NULLIF(btrim(h->>'cf-connecting-ip'), ''), NULLIF(btrim(h->>'x-real-ip'), ''),
                 NULLIF(btrim(reverse(split_part(reverse(COALESCE(h->>'x-forwarded-for', '')), ',', 1))), ''), 'unknown');
  RETURN public._sha256_hex('pdv-ip:' || ip);
END $$;

-- Aparelho válido (não revogado, loja ativa) pelo token em claro.
CREATE FUNCTION public._pdv_device_by_token(p_token text) RETURNS public.pdv_devices
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT d.* FROM public.pdv_devices d JOIN public.tenants t ON t.id = d.tenant_id
  WHERE d.token_hash = public._pdv_token_hash(p_token) AND d.revoked_at IS NULL AND t.status = 'ACTIVE';
$$;

-- ---------------------------------------------------------------------------
-- 3. Gestão (dono/gerente)
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.pdv_list_registers(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'id', r.id, 'number', r.number, 'name', r.name, 'active', r.active,
      'scale_enabled', r.scale_enabled, 'scale_protocol', r.scale_protocol, 'scale_baud', r.scale_baud,
      'customer_display_enabled', r.customer_display_enabled, 'created_at', r.created_at,
      'devices', (SELECT count(*) FROM public.pdv_devices d WHERE d.register_id = r.id AND d.revoked_at IS NULL))
    ORDER BY r.active DESC, r.number)
    FROM public.pdv_registers r WHERE r.tenant_id = p_tenant), '[]'::jsonb);
END $$;

-- Cria (p_id NULL) ou altera um caixa. Número livre na loja; nada é apagado.
CREATE FUNCTION public.pdv_save_register(
  p_tenant uuid, p_id uuid, p_number integer, p_name text, p_active boolean DEFAULT true,
  p_scale_enabled boolean DEFAULT false, p_scale_protocol text DEFAULT 'NONE', p_scale_baud integer DEFAULT 9600,
  p_customer_display_enabled boolean DEFAULT false
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_name text := btrim(COALESCE(p_name, ''));
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  IF p_number IS NULL OR p_number NOT BETWEEN 1 AND 999 THEN
    RAISE EXCEPTION 'INVALID_INPUT: o número do caixa vai de 1 a 999.' USING ERRCODE = '22023';
  END IF;
  IF length(v_name) NOT BETWEEN 1 AND 40 THEN
    RAISE EXCEPTION 'INVALID_INPUT: dê um nome ao caixa (até 40 caracteres).' USING ERRCODE = '22023';
  END IF;
  IF COALESCE(p_scale_protocol, 'NONE') NOT IN ('NONE','TOLEDO_PRT','FILIZOLA','ELGIN_DP')
     OR COALESCE(p_scale_baud, 9600) NOT IN (2400,4800,9600,19200) THEN
    RAISE EXCEPTION 'INVALID_INPUT: configuração de balança inválida.' USING ERRCODE = '22023';
  END IF;
  BEGIN
    IF p_id IS NULL THEN
      IF (SELECT count(*) FROM public.pdv_registers WHERE tenant_id = p_tenant) >= 50 THEN
        RAISE EXCEPTION 'INVALID_INPUT: limite de 50 caixas por loja.' USING ERRCODE = '22023';
      END IF;
      INSERT INTO public.pdv_registers(tenant_id, number, name, active, scale_enabled, scale_protocol, scale_baud, customer_display_enabled, created_by)
      VALUES (p_tenant, p_number, v_name, COALESCE(p_active, true), COALESCE(p_scale_enabled, false),
              COALESCE(p_scale_protocol, 'NONE'), COALESCE(p_scale_baud, 9600), COALESCE(p_customer_display_enabled, false), auth.uid())
      RETURNING id INTO v_id;
    ELSE
      UPDATE public.pdv_registers SET number = p_number, name = v_name, active = COALESCE(p_active, active),
        scale_enabled = COALESCE(p_scale_enabled, scale_enabled), scale_protocol = COALESCE(p_scale_protocol, scale_protocol),
        scale_baud = COALESCE(p_scale_baud, scale_baud),
        customer_display_enabled = COALESCE(p_customer_display_enabled, customer_display_enabled), updated_at = now()
      WHERE id = p_id AND tenant_id = p_tenant
      RETURNING id INTO v_id;
      IF v_id IS NULL THEN RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado nesta loja.' USING ERRCODE = 'P0002'; END IF;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'REGISTER_NUMBER_TAKEN: já existe um caixa com o número %.', p_number USING ERRCODE = 'P0409';
  END;
  RETURN v_id;
END $$;

CREATE FUNCTION public.pdv_list_devices(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM public._pdv_require_manager(p_tenant);
  RETURN jsonb_build_object(
    'devices', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', d.id, 'kind', d.kind, 'name', d.name, 'register_id', d.register_id,
        'register_name', r.name, 'register_number', r.number, 'created_at', d.created_at,
        'last_seen_at', d.last_seen_at, 'revoked_at', d.revoked_at)
      ORDER BY (d.revoked_at IS NULL) DESC, d.created_at DESC)
      FROM public.pdv_devices d LEFT JOIN public.pdv_registers r ON r.id = d.register_id
      WHERE d.tenant_id = p_tenant), '[]'::jsonb),
    'pending_codes', (SELECT count(*) FROM public.pdv_pairing_codes c WHERE c.tenant_id = p_tenant AND c.used_at IS NULL AND c.expires_at > now()));
END $$;

CREATE FUNCTION public.pdv_create_pairing_code(p_tenant uuid, p_kind text, p_register uuid DEFAULT NULL, p_device_name text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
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
END $$;

CREATE FUNCTION public.pdv_revoke_device(p_device uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_tenant uuid;
BEGIN
  SELECT tenant_id INTO v_tenant FROM public.pdv_devices WHERE id = p_device;
  IF v_tenant IS NULL OR NOT public._pdv_is_manager(v_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: aparelho não encontrado ou sem permissão.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.pdv_devices SET revoked_at = COALESCE(revoked_at, now()), revoked_by = COALESCE(revoked_by, auth.uid()) WHERE id = p_device;
END $$;

CREATE FUNCTION public.pdv_set_device_register(p_device uuid, p_register uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_tenant uuid;
BEGIN
  SELECT tenant_id INTO v_tenant FROM public.pdv_devices WHERE id = p_device AND revoked_at IS NULL;
  IF v_tenant IS NULL OR NOT public._pdv_is_manager(v_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: aparelho não encontrado ou sem permissão.' USING ERRCODE = '42501';
  END IF;
  PERFORM public._pdv_require_manager(v_tenant);
  IF p_register IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pdv_registers WHERE id = p_register AND tenant_id = v_tenant AND active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  UPDATE public.pdv_devices SET register_id = p_register WHERE id = p_device;
END $$;

-- ---------------------------------------------------------------------------
-- 4. Aparelho (sem login): parear e ler o contexto
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.pdv_redeem_pairing_code(p_code text, p_device_name text DEFAULT NULL, p_user_agent text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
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
END $$;

CREATE FUNCTION public.pdv_device_context(p_token text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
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
END $$;

-- ---------------------------------------------------------------------------
-- 5. Permissões de execução
-- ---------------------------------------------------------------------------
DO $grants$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public._pdv_v2_enabled(uuid)', 'public._pdv_is_manager(uuid)', 'public._pdv_require_manager(uuid)', 'public._pdv_new_code()',
    'public._pdv_token_hash(text)', 'public._pdv_client_ip_hash()', 'public._pdv_device_by_token(text)',
    'public.pdv_list_registers(uuid)', 'public.pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean)',
    'public.pdv_list_devices(uuid)', 'public.pdv_create_pairing_code(uuid,text,uuid,text)', 'public.pdv_revoke_device(uuid)',
    'public.pdv_set_device_register(uuid,uuid)', 'public.pdv_redeem_pairing_code(text,text,text)', 'public.pdv_device_context(text)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['public.pdv_list_registers(uuid)', 'public.pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean)',
    'public.pdv_list_devices(uuid)', 'public.pdv_create_pairing_code(uuid,text,uuid,text)', 'public.pdv_revoke_device(uuid)',
    'public.pdv_set_device_register(uuid,uuid)'] LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['public.pdv_redeem_pairing_code(text,text,text)', 'public.pdv_device_context(text)'] LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated', f);
  END LOOP;
END
$grants$;

NOTIFY pgrst, 'reload schema';
COMMIT;
