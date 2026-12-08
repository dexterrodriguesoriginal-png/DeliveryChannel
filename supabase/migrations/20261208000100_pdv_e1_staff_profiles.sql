-- Migration: 20261208000100_pdv_e1_staff_profiles.sql
-- Rollback:  supabase/rollback/20261208000100_pdv_e1_staff_profiles_down.sql
-- PDV v2 — Etapa E1 (docs/pdv/plano_pdv.md §4): um cadastro de funcionário para todas as ferramentas.
--
-- Aditiva. Nenhuma linha existente muda, exceto:
--   * cópia (backfill) dos garçons de waiter_profiles para staff_profiles (origem 'WAITER');
--   * _legal_signup_check/_legal_signup_record passam a isentar também contas criadas pelo dono com
--     app_metadata.staff_tenant_id (mesma isenção que os garçons já têm com waiter_tenant_id).
-- Contas de funcionário NÃO têm e-mail real: e-mail sintético <usuario>.<slug>@staff.deliverychannel.local.
-- Escrita só por RPCs SECURITY DEFINER (search_path=''). As RPCs de provisão/login são só service_role
-- (chamadas pelas Edge Functions staff-admin / staff-login). Nenhuma função apaga usuários.
BEGIN;

DO $pre$
BEGIN
  IF to_regclass('public.waiter_profiles') IS NULL
   OR to_regclass('public.tenant_users') IS NULL
   OR to_regprocedure('public._store_user_permission(uuid,uuid,text)') IS NULL
   OR to_regprocedure('public.has_store_permission(uuid,text)') IS NULL
   OR to_regprocedure('public._rate_limit_hit(text,text,uuid,integer,integer)') IS NULL
   OR to_regprocedure('public._sha256_hex(text)') IS NULL
   OR to_regprocedure('public._legal_signup_check()') IS NULL
   OR to_regprocedure('public._legal_signup_record()') IS NULL
   OR to_regprocedure('public._legal_version()') IS NULL THEN
    RAISE EXCEPTION 'PDV E1 PRE: pré-requisitos (garçom v2, entrega1, rate limit, termos) ausentes';
  END IF;
END
$pre$;

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------
CREATE TABLE public.staff_profiles (
  tenant_id     uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  user_id       uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  username      text NOT NULL CHECK (username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'),
  display_name  text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 2 AND 120),
  role          text NOT NULL CHECK (role IN ('MANAGER','CASHIER','OPERATOR','KITCHEN','WAITER')),
  phone         text CHECK (phone IS NULL OR length(btrim(phone)) BETWEEN 8 AND 32),
  avatar_url    text CHECK (avatar_url IS NULL OR length(avatar_url) <= 500),
  shift_label   text CHECK (shift_label IS NULL OR length(btrim(shift_label)) BETWEEN 1 AND 40),
  source        text NOT NULL DEFAULT 'STAFF' CHECK (source IN ('STAFF','WAITER')),
  active        boolean NOT NULL DEFAULT true,
  last_login_at timestamptz,
  created_by    uuid REFERENCES public.users(id) ON DELETE SET NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, user_id),
  UNIQUE (tenant_id, username)
);
CREATE INDEX staff_profiles_tenant_active_idx ON public.staff_profiles (tenant_id, active);
CREATE INDEX staff_profiles_user_idx ON public.staff_profiles (user_id);
COMMENT ON TABLE public.staff_profiles IS 'PDV v2 E1: funcionário da loja (PDV, cozinha, garçom...). Garçons são espelhados de waiter_profiles (source=WAITER).';

-- PIN de 4–6 dígitos (desbloqueio de tela e aprovação de gerente). Só o hash bcrypt; nunca exposto.
CREATE TABLE public.staff_pins (
  tenant_id        uuid NOT NULL,
  user_id          uuid NOT NULL,
  pin_hash         text NOT NULL,
  failed_attempts  integer NOT NULL DEFAULT 0 CHECK (failed_attempts >= 0),
  locked_until     timestamptz,
  updated_by       uuid,
  updated_at       timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, user_id),
  FOREIGN KEY (tenant_id, user_id) REFERENCES public.staff_profiles(tenant_id, user_id) ON DELETE CASCADE
);

ALTER TABLE public.staff_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_pins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.staff_profiles FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.staff_pins FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.staff_profiles TO authenticated;
-- staff_pins: sem política e sem GRANT => inacessível ao cliente.

-- Leitura: quem gerencia a equipe da loja, ou o próprio funcionário.
CREATE POLICY staff_profiles_read ON public.staff_profiles FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.has_store_permission(tenant_id, 'manage_team'));

-- ---------------------------------------------------------------------------
-- 2. Espelho dos garçons (waiter_profiles -> staff_profiles)
-- ---------------------------------------------------------------------------
INSERT INTO public.staff_profiles (tenant_id, user_id, username, display_name, role, phone, avatar_url, source, active, created_by, created_at, updated_at)
SELECT wp.tenant_id, wp.user_id, wp.username,
       COALESCE(NULLIF(btrim(u.name), ''), wp.username),
       'WAITER', wp.phone, wp.photo_url, 'WAITER', wp.active, wp.created_by, wp.created_at, now()
FROM public.waiter_profiles wp
LEFT JOIN public.users u ON u.id = wp.user_id
WHERE wp.username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'
  AND length(btrim(COALESCE(NULLIF(btrim(u.name), ''), wp.username))) BETWEEN 2 AND 120
ON CONFLICT DO NOTHING;

CREATE FUNCTION public._staff_sync_from_waiter() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_name text;
BEGIN
  SELECT COALESCE(NULLIF(btrim(u.name), ''), NEW.username) INTO v_name FROM public.users u WHERE u.id = NEW.user_id;
  v_name := COALESCE(v_name, NEW.username);
  INSERT INTO public.staff_profiles (tenant_id, user_id, username, display_name, role, phone, avatar_url, source, active, created_by)
  VALUES (NEW.tenant_id, NEW.user_id, NEW.username, v_name, 'WAITER', NEW.phone, NEW.photo_url, 'WAITER', NEW.active, NEW.created_by)
  ON CONFLICT (tenant_id, user_id) DO UPDATE
    SET username = EXCLUDED.username, display_name = EXCLUDED.display_name, phone = EXCLUDED.phone,
        avatar_url = EXCLUDED.avatar_url, active = EXCLUDED.active, updated_at = now()
    WHERE public.staff_profiles.source = 'WAITER';
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._staff_sync_from_waiter() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER staff_sync_from_waiter AFTER INSERT OR UPDATE ON public.waiter_profiles
  FOR EACH ROW EXECUTE FUNCTION public._staff_sync_from_waiter();

-- ---------------------------------------------------------------------------
-- 3. Isenção de aceite de termos para contas de funcionário criadas pelo dono
--    (mesma regra dos garçons; definição base: 20261027005000).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._legal_signup_check() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF COALESCE(NEW.raw_app_meta_data->>'waiter_tenant_id','') ~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN
    IF EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (NEW.raw_app_meta_data->>'waiter_tenant_id')::uuid) THEN
      RETURN NEW;
    END IF;
  END IF;
  IF COALESCE(NEW.raw_app_meta_data->>'staff_tenant_id','') ~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN
    IF EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (NEW.raw_app_meta_data->>'staff_tenant_id')::uuid) THEN
      RETURN NEW;
    END IF;
  END IF;
  IF NEW.raw_app_meta_data->>'provider' = 'email' THEN
    IF NEW.raw_user_meta_data->>'legal_accepted' IS DISTINCT FROM 'true'
     OR NEW.raw_user_meta_data->>'legal_version' IS DISTINCT FROM public._legal_version()
     OR COALESCE(NEW.raw_user_meta_data->>'legal_audience','') NOT IN ('owner','customer')
    THEN RAISE EXCEPTION 'Aceite obrigatório dos termos atuais.' USING ERRCODE = '22023'; END IF;
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._legal_signup_check() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._legal_signup_record() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF COALESCE(NEW.raw_app_meta_data->>'waiter_tenant_id','') ~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN
    IF EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (NEW.raw_app_meta_data->>'waiter_tenant_id')::uuid) THEN
      RETURN NEW;
    END IF;
  END IF;
  IF COALESCE(NEW.raw_app_meta_data->>'staff_tenant_id','') ~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN
    IF EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (NEW.raw_app_meta_data->>'staff_tenant_id')::uuid) THEN
      RETURN NEW;
    END IF;
  END IF;
  IF NEW.raw_app_meta_data->>'provider' = 'email' THEN
    INSERT INTO public.legal_acceptances(user_id,audience,version)
    VALUES(NEW.id,NEW.raw_user_meta_data->>'legal_audience',public._legal_version()) ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._legal_signup_record() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Funções internas
-- ---------------------------------------------------------------------------
CREATE FUNCTION public._staff_synthetic_email(p_tenant uuid, p_username text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT lower(btrim(p_username)) || '.' || t.slug || '@staff.deliverychannel.local'
  FROM public.tenants t WHERE t.id = p_tenant;
$$;

-- Ator pode atribuir/gerir este papel? MANAGER só o dono mexe; ninguém gere OWNER aqui.
CREATE FUNCTION public._staff_actor_can_manage_role(p_actor uuid, p_tenant uuid, p_role text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p_role IN ('MANAGER','CASHIER','OPERATOR','KITCHEN')
     AND public._store_user_permission(p_actor, p_tenant, 'manage_team')
     AND (p_role <> 'MANAGER' OR EXISTS (
           SELECT 1 FROM public.tenant_users tu
           WHERE tu.tenant_id = p_tenant AND tu.user_id = p_actor AND tu.status = 'ACTIVE' AND tu.role_id = 'OWNER'));
$$;

-- PIN aceito: 4–6 dígitos, não pode ser todo igual nem sequência simples.
CREATE FUNCTION public._staff_pin_is_acceptable(p_pin text) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT p_pin ~ '^[0-9]{4,6}$'
     AND p_pin !~ '^(.)\1+$'
     AND position(p_pin IN '0123456789') = 0
     AND position(p_pin IN '9876543210') = 0;
$$;

-- ---------------------------------------------------------------------------
-- 5. RPCs do servidor (somente service_role, chamadas pelas Edge Functions)
-- ---------------------------------------------------------------------------
-- Estado de um usuário na loja: FREE | ACTIVE | INACTIVE | TAKEN (usado por outra origem, ex.: garçom).
CREATE FUNCTION public.staff_username_state(p_tenant uuid, p_username text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE(
    (SELECT jsonb_build_object(
        'state', CASE WHEN sp.source <> 'STAFF' THEN 'TAKEN' WHEN sp.active THEN 'ACTIVE' ELSE 'INACTIVE' END,
        'user_id', sp.user_id)
     FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.username = lower(btrim(p_username))),
    CASE WHEN EXISTS (SELECT 1 FROM public.waiter_profiles wp WHERE wp.tenant_id = p_tenant AND wp.username = lower(btrim(p_username)))
         THEN jsonb_build_object('state', 'TAKEN') ELSE jsonb_build_object('state', 'FREE') END);
$$;

-- Identidade sintética desta loja que sobrou de uma tentativa anterior (nunca busca usuários globais).
CREATE FUNCTION public.staff_reusable_identity(p_tenant uuid, p_username text) RETURNS uuid
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid; v_email text;
BEGIN
  IF lower(btrim(COALESCE(p_username,''))) !~ '^[a-z0-9][a-z0-9._-]{2,31}$' THEN RETURN NULL; END IF;
  v_email := public._staff_synthetic_email(p_tenant, p_username);
  IF v_email IS NULL THEN RETURN NULL; END IF;
  SELECT a.id INTO v_user FROM auth.users a
   WHERE lower(a.email) = v_email AND a.raw_app_meta_data->>'staff_tenant_id' = p_tenant::text
     AND NOT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = a.id AND tu.tenant_id IS DISTINCT FROM p_tenant)
     AND NOT EXISTS (SELECT 1 FROM public.staff_profiles sp WHERE sp.user_id = a.id);
  RETURN v_user;
END $$;

CREATE FUNCTION public.staff_provision(
  p_tenant uuid, p_user uuid, p_name text, p_username text, p_role text,
  p_phone text, p_shift_label text, p_synthetic_email text, p_created_by uuid
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_email text; v_username text := lower(btrim(COALESCE(p_username,'')));
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_tenant::text || '|staff|' || v_username, 0));
  IF NOT public._staff_actor_can_manage_role(p_created_by, p_tenant, p_role) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para cadastrar este funcionário.' USING ERRCODE = '42501';
  END IF;
  IF length(btrim(COALESCE(p_name,''))) NOT BETWEEN 2 AND 120 OR v_username !~ '^[a-z0-9][a-z0-9._-]{2,31}$' THEN
    RAISE EXCEPTION 'INVALID_INPUT: confira nome e usuário.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.waiter_profiles wp WHERE wp.tenant_id = p_tenant AND wp.username = v_username) THEN
    RAISE EXCEPTION 'STAFF_USERNAME_TAKEN: este usuário já faz parte da equipe.' USING ERRCODE = 'P0412';
  END IF;
  v_email := public._staff_synthetic_email(p_tenant, v_username);
  IF v_email IS NULL OR v_email IS DISTINCT FROM lower(p_synthetic_email)
     OR NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user AND lower(a.email) = v_email
                    AND a.raw_app_meta_data->>'staff_tenant_id' = p_tenant::text)
     OR EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = p_user AND tu.tenant_id IS DISTINCT FROM p_tenant)
     OR EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = p_user AND tu.tenant_id = p_tenant AND tu.role_id NOT IN ('MANAGER','CASHIER','OPERATOR','KITCHEN')) THEN
    RAISE EXCEPTION 'IDENTITY_CONFLICT: identidade não pode ser reutilizada.' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.users (id, name, email, phone) VALUES (p_user, btrim(p_name), v_email, NULLIF(btrim(COALESCE(p_phone,'')), ''))
    ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, phone = COALESCE(EXCLUDED.phone, public.users.phone);
  INSERT INTO public.tenant_users (user_id, tenant_id, role_id, status) VALUES (p_user, p_tenant, p_role, 'ACTIVE')
    ON CONFLICT (user_id, tenant_id) DO UPDATE SET status = 'ACTIVE', role_id = EXCLUDED.role_id, updated_at = now();
  INSERT INTO public.staff_profiles (tenant_id, user_id, username, display_name, role, phone, shift_label, source, active, created_by)
  VALUES (p_tenant, p_user, v_username, btrim(p_name), p_role, NULLIF(btrim(COALESCE(p_phone,'')), ''),
          NULLIF(btrim(COALESCE(p_shift_label,'')), ''), 'STAFF', true, p_created_by)
  ON CONFLICT (tenant_id, user_id) DO UPDATE
    SET username = EXCLUDED.username, display_name = EXCLUDED.display_name, role = EXCLUDED.role, phone = EXCLUDED.phone,
        shift_label = EXCLUDED.shift_label, active = true, updated_at = now()
    WHERE public.staff_profiles.source = 'STAFF';
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'STAFF_USERNAME_TAKEN: este usuário já faz parte da equipe.' USING ERRCODE = 'P0412';
END $$;

-- Só contas criadas por este fluxo, desta loja, sem outro vínculo, podem ter Auth alterado pelo staff-admin.
CREATE FUNCTION public.staff_assert_member(p_tenant uuid, p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.role_id = sp.role
    JOIN public.tenants t ON t.id = sp.tenant_id AND t.status = 'ACTIVE'
    JOIN auth.users a ON a.id = sp.user_id
    WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.source = 'STAFF'
      AND lower(a.email) = sp.username || '.' || t.slug || '@staff.deliverychannel.local'
      AND a.raw_app_meta_data->>'staff_tenant_id' = p_tenant::text
      AND NOT EXISTS (SELECT 1 FROM public.tenant_users o WHERE o.user_id = p_user AND o.tenant_id IS DISTINCT FROM p_tenant));
$$;

-- Hierarquia para ações de Auth no staff-admin (ex.: redefinir senha): mesma regra de _staff_actor_can_manage_role.
CREATE FUNCTION public.staff_can_manage(p_tenant uuid, p_user uuid, p_actor uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE((SELECT public._staff_actor_can_manage_role(p_actor, p_tenant, sp.role)
                   FROM public.staff_profiles sp
                   WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.source = 'STAFF'), false);
$$;

CREATE FUNCTION public.staff_update(
  p_tenant uuid, p_user uuid, p_actor uuid, p_name text, p_role text, p_phone text, p_shift_label text
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_current text;
BEGIN
  SELECT sp.role INTO v_current FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.source = 'STAFF' FOR UPDATE;
  IF v_current IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: funcionário não encontrado.' USING ERRCODE = 'P0002'; END IF;
  IF NOT public._staff_actor_can_manage_role(p_actor, p_tenant, v_current) OR NOT public._staff_actor_can_manage_role(p_actor, p_tenant, p_role) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para alterar este funcionário.' USING ERRCODE = '42501';
  END IF;
  IF p_actor = p_user AND p_role IS DISTINCT FROM v_current THEN
    RAISE EXCEPTION 'FORBIDDEN: você não pode mudar a própria função.' USING ERRCODE = '42501';
  END IF;
  IF length(btrim(COALESCE(p_name,''))) NOT BETWEEN 2 AND 120 THEN RAISE EXCEPTION 'INVALID_INPUT: confira o nome.' USING ERRCODE = '22023'; END IF;
  UPDATE public.staff_profiles SET display_name = btrim(p_name), role = p_role, phone = NULLIF(btrim(COALESCE(p_phone,'')), ''),
         shift_label = NULLIF(btrim(COALESCE(p_shift_label,'')), ''), updated_at = now()
   WHERE tenant_id = p_tenant AND user_id = p_user;
  UPDATE public.tenant_users SET role_id = p_role, updated_at = now() WHERE tenant_id = p_tenant AND user_id = p_user;
  UPDATE public.users SET name = btrim(p_name) WHERE id = p_user;
END $$;

-- Suspender/reativar. Nunca apaga a conta.
CREATE FUNCTION public.staff_set_active(p_tenant uuid, p_user uuid, p_actor uuid, p_active boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text;
BEGIN
  SELECT sp.role INTO v_role FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.source = 'STAFF' FOR UPDATE;
  IF v_role IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: funcionário não encontrado.' USING ERRCODE = 'P0002'; END IF;
  IF p_active IS NULL OR NOT public._staff_actor_can_manage_role(p_actor, p_tenant, v_role) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para alterar este funcionário.' USING ERRCODE = '42501';
  END IF;
  IF p_actor = p_user AND NOT p_active THEN RAISE EXCEPTION 'FORBIDDEN: você não pode suspender a si mesmo.' USING ERRCODE = '42501'; END IF;
  UPDATE public.staff_profiles SET active = p_active, updated_at = now() WHERE tenant_id = p_tenant AND user_id = p_user;
  UPDATE public.tenant_users SET status = CASE WHEN p_active THEN 'ACTIVE' ELSE 'SUSPENDED' END, updated_at = now()
   WHERE tenant_id = p_tenant AND user_id = p_user AND role_id = v_role;
END $$;

-- Login: rate limit (5/min por usuário+IP, 20/10 min por usuário) e resolução da conta. Resposta neutra.
CREATE FUNCTION public.staff_login_check(p_slug text, p_username text, p_ip_hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_slug text := lower(btrim(COALESCE(p_slug,'')));
  v_user text := lower(btrim(COALESCE(p_username,'')));
  v_tenant uuid; v_subject text; v_row record;
BEGIN
  SELECT t.id INTO v_tenant FROM public.tenants t WHERE t.slug = v_slug AND t.status = 'ACTIVE';
  v_subject := public._sha256_hex(v_slug || '|' || v_user);
  IF NOT public._rate_limit_hit('staff_login_ip', public._sha256_hex(v_subject || '|' || COALESCE(p_ip_hash,'-')), v_tenant, 5, 60)
     OR NOT public._rate_limit_hit('staff_login_user', v_subject, v_tenant, 20, 600) THEN
    RETURN jsonb_build_object('allowed', false, 'reason', 'RATE_LIMITED');
  END IF;
  SELECT sp.user_id, sp.tenant_id, a.email INTO v_row
    FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
    JOIN auth.users a ON a.id = sp.user_id
   WHERE sp.tenant_id = v_tenant AND sp.username = v_user AND sp.active;
  IF v_row.user_id IS NULL THEN RETURN jsonb_build_object('allowed', false); END IF;
  RETURN jsonb_build_object('allowed', true, 'tenant_id', v_row.tenant_id, 'user_id', v_row.user_id, 'email', lower(v_row.email));
END $$;

CREATE FUNCTION public.staff_mark_login(p_tenant uuid, p_user uuid) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  UPDATE public.staff_profiles SET last_login_at = now() WHERE tenant_id = p_tenant AND user_id = p_user;
$$;

-- ---------------------------------------------------------------------------
-- 6. RPCs do painel/PDV (authenticated)
-- ---------------------------------------------------------------------------
-- Lista da equipe para Equipe -> Funcionários (sem hash de PIN; "tem PIN" é só booleano).
CREATE FUNCTION public.staff_list(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT public.has_store_permission(p_tenant, 'manage_team') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para ver a equipe.' USING ERRCODE = '42501';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'user_id', sp.user_id, 'username', sp.username,
      'display_name', COALESCE(NULLIF(btrim(u.name), ''), sp.display_name),
      'role', sp.role, 'phone', sp.phone, 'avatar_url', sp.avatar_url, 'shift_label', sp.shift_label,
      'source', sp.source,
      'active', sp.active AND COALESCE(tu.status = 'ACTIVE', false),
      'has_pin', EXISTS (SELECT 1 FROM public.staff_pins p WHERE p.tenant_id = sp.tenant_id AND p.user_id = sp.user_id),
      'last_login_at', sp.last_login_at, 'created_at', sp.created_at)
      ORDER BY (sp.active AND COALESCE(tu.status = 'ACTIVE', false)) DESC, lower(COALESCE(NULLIF(btrim(u.name), ''), sp.display_name)))
    FROM public.staff_profiles sp
    LEFT JOIN public.users u ON u.id = sp.user_id
    LEFT JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id
    WHERE sp.tenant_id = p_tenant), '[]'::jsonb);
END $$;

-- Definir PIN: o próprio funcionário ativo, ou quem gerencia a equipe (PIN de gerente só o dono ou ele mesmo).
CREATE FUNCTION public.staff_set_pin(p_tenant uuid, p_user uuid, p_pin text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text; v_actor uuid := auth.uid();
BEGIN
  SELECT sp.role INTO v_role FROM public.staff_profiles sp
   JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
   WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user AND sp.active;
  IF v_actor IS NULL OR v_role IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: funcionário não encontrado.' USING ERRCODE = 'P0002'; END IF;
  IF v_actor <> p_user AND NOT (
       (v_role = 'WAITER' AND public._store_user_permission(v_actor, p_tenant, 'manage_team'))
       OR public._staff_actor_can_manage_role(v_actor, p_tenant, v_role)) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para definir este PIN.' USING ERRCODE = '42501';
  END IF;
  IF p_pin IS NULL OR NOT public._staff_pin_is_acceptable(p_pin) THEN
    RAISE EXCEPTION 'WEAK_PIN: use 4 a 6 dígitos, sem sequência (1234) nem repetição (1111).' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.staff_pins (tenant_id, user_id, pin_hash, failed_attempts, locked_until, updated_by, updated_at)
  VALUES (p_tenant, p_user, extensions.crypt(p_pin, extensions.gen_salt('bf', 8)), 0, NULL, v_actor, now())
  ON CONFLICT (tenant_id, user_id) DO UPDATE
    SET pin_hash = EXCLUDED.pin_hash, failed_attempts = 0, locked_until = NULL, updated_by = v_actor, updated_at = now();
END $$;

CREATE FUNCTION public.staff_clear_pin(p_tenant uuid, p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text; v_actor uuid := auth.uid();
BEGIN
  SELECT sp.role INTO v_role FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user;
  IF v_actor IS NULL OR v_role IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: funcionário não encontrado.' USING ERRCODE = 'P0002'; END IF;
  IF v_actor <> p_user AND NOT (
       (v_role = 'WAITER' AND public._store_user_permission(v_actor, p_tenant, 'manage_team'))
       OR public._staff_actor_can_manage_role(v_actor, p_tenant, v_role)) THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para remover este PIN.' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.staff_pins WHERE tenant_id = p_tenant AND user_id = p_user;
END $$;

-- Conferir PIN (desbloqueio de tela / aprovação de gerente nas etapas seguintes).
-- Quem chama precisa ser membro ativo da loja. 5 erros seguidos bloqueiam o PIN por 5 minutos.
-- Resposta neutra quando o usuário não existe ou não tem PIN.
CREATE FUNCTION public.staff_verify_pin(p_tenant uuid, p_username text, p_pin text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_actor uuid := auth.uid(); v_sp record; v_pin record;
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id = tu.tenant_id
       WHERE tu.tenant_id = p_tenant AND tu.user_id = v_actor AND tu.status = 'ACTIVE' AND t.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem acesso a esta loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._rate_limit_hit('staff_pin_actor', v_actor::text || '|' || p_tenant::text, p_tenant, 30, 300) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'RATE_LIMITED');
  END IF;
  SELECT sp.user_id, sp.role, COALESCE(NULLIF(btrim(u.name), ''), sp.display_name) AS name INTO v_sp
    FROM public.staff_profiles sp
    JOIN public.tenant_users tu ON tu.tenant_id = sp.tenant_id AND tu.user_id = sp.user_id AND tu.status = 'ACTIVE'
    LEFT JOIN public.users u ON u.id = sp.user_id
   WHERE sp.tenant_id = p_tenant AND sp.username = lower(btrim(COALESCE(p_username,''))) AND sp.active;
  IF v_sp.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'INVALID'); END IF;
  SELECT * INTO v_pin FROM public.staff_pins p WHERE p.tenant_id = p_tenant AND p.user_id = v_sp.user_id FOR UPDATE;
  IF v_pin.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'INVALID'); END IF;
  IF v_pin.locked_until IS NOT NULL AND v_pin.locked_until > now() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'LOCKED', 'locked_until', v_pin.locked_until);
  END IF;
  IF p_pin IS NOT NULL AND extensions.crypt(p_pin, v_pin.pin_hash) = v_pin.pin_hash THEN
    UPDATE public.staff_pins SET failed_attempts = 0, locked_until = NULL WHERE tenant_id = p_tenant AND user_id = v_sp.user_id;
    RETURN jsonb_build_object('ok', true, 'user_id', v_sp.user_id, 'role', v_sp.role, 'display_name', v_sp.name);
  END IF;
  UPDATE public.staff_pins
     SET failed_attempts = failed_attempts + 1,
         locked_until = CASE WHEN failed_attempts + 1 >= 5 THEN now() + interval '5 minutes' ELSE locked_until END
   WHERE tenant_id = p_tenant AND user_id = v_sp.user_id;
  RETURN jsonb_build_object('ok', false, 'reason', CASE WHEN v_pin.failed_attempts + 1 >= 5 THEN 'LOCKED' ELSE 'INVALID' END);
END $$;

-- ---------------------------------------------------------------------------
-- 7. Privilégios explícitos
-- ---------------------------------------------------------------------------
DO $grants$
DECLARE s text;
BEGIN
  FOREACH s IN ARRAY ARRAY[
    'public._staff_synthetic_email(uuid,text)', 'public._staff_actor_can_manage_role(uuid,uuid,text)', 'public._staff_pin_is_acceptable(text)',
    'public.staff_username_state(uuid,text)', 'public.staff_reusable_identity(uuid,text)',
    'public.staff_provision(uuid,uuid,text,text,text,text,text,text,uuid)', 'public.staff_assert_member(uuid,uuid)', 'public.staff_can_manage(uuid,uuid,uuid)',
    'public.staff_update(uuid,uuid,uuid,text,text,text,text)', 'public.staff_set_active(uuid,uuid,uuid,boolean)',
    'public.staff_login_check(text,text,text)', 'public.staff_mark_login(uuid,uuid)',
    'public.staff_list(uuid)', 'public.staff_set_pin(uuid,uuid,text)', 'public.staff_clear_pin(uuid,uuid)',
    'public.staff_verify_pin(uuid,text,text)'] LOOP
    EXECUTE 'REVOKE ALL ON FUNCTION ' || s || ' FROM PUBLIC, anon, authenticated';
  END LOOP;
  FOREACH s IN ARRAY ARRAY[
    'public.staff_username_state(uuid,text)', 'public.staff_reusable_identity(uuid,text)',
    'public.staff_provision(uuid,uuid,text,text,text,text,text,text,uuid)', 'public.staff_assert_member(uuid,uuid)', 'public.staff_can_manage(uuid,uuid,uuid)',
    'public.staff_update(uuid,uuid,uuid,text,text,text,text)', 'public.staff_set_active(uuid,uuid,uuid,boolean)',
    'public.staff_login_check(text,text,text)', 'public.staff_mark_login(uuid,uuid)'] LOOP
    EXECUTE 'GRANT EXECUTE ON FUNCTION ' || s || ' TO service_role';
  END LOOP;
  FOREACH s IN ARRAY ARRAY['public.staff_list(uuid)', 'public.staff_set_pin(uuid,uuid,text)', 'public.staff_clear_pin(uuid,uuid)',
    'public.staff_verify_pin(uuid,text,text)'] LOOP
    EXECUTE 'GRANT EXECUTE ON FUNCTION ' || s || ' TO authenticated';
  END LOOP;
END
$grants$;

NOTIFY pgrst, 'reload schema';
COMMIT;
