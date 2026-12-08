-- Migration: 20261208000150_auth_provision_tickets.sql
-- Rollback:  supabase/rollback/20261208000150_auth_provision_tickets_down.sql
-- PDV v2 — E1b: tíquete de provisão para contas criadas pelo dono (funcionário e garçom).
--
-- Por quê: o Auth (GoTrue) insere o usuário só com app_metadata {provider, providers} e grava o
-- app_metadata personalizado (staff_tenant_id / waiter_tenant_id) num UPDATE depois do INSERT.
-- O gatilho BEFORE INSERT _legal_signup_check nunca via a isenção e exigia aceite de termos,
-- então criar funcionário/garçom falhava com "Aceite obrigatório dos termos atuais.".
--
-- Como: a Edge Function (service_role, depois de validar dono/gerente) emite um tíquete de uso
-- único, válido por 2 minutos, preso a loja + tipo + e-mail sintético exato. O id do tíquete
-- (aleatório, nunca sai do servidor) vai em user_metadata.provision_ticket no createUser.
-- _legal_signup_check consome o tíquete (marca used_at/used_by) e isenta a conta; o
-- _legal_signup_record não grava aceite de termos para quem entrou por tíquete.
-- Cadastro público continua exigindo termos. Aditiva; nenhuma linha existente muda.
BEGIN;

DO $pre$
BEGIN
  IF to_regclass('public.staff_profiles') IS NULL
   OR to_regprocedure('public._store_user_permission(uuid,uuid,text)') IS NULL
   OR to_regprocedure('public._legal_signup_check()') IS NULL
   OR to_regprocedure('public._legal_signup_record()') IS NULL THEN
    RAISE EXCEPTION 'PDV E1B PRE: E1 (20261208000100) e termos precisam estar aplicados';
  END IF;
END
$pre$;

CREATE TABLE public.auth_provision_tickets (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id   uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('STAFF','WAITER')),
  email       text NOT NULL CHECK (email = lower(email) AND length(email) BETWEEN 6 AND 254),
  created_by  uuid NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL DEFAULT now() + interval '2 minutes',
  used_at     timestamptz,
  used_by     uuid
);
CREATE INDEX auth_provision_tickets_open_idx ON public.auth_provision_tickets (tenant_id, created_at) WHERE used_at IS NULL;
CREATE INDEX auth_provision_tickets_used_by_idx ON public.auth_provision_tickets (used_by) WHERE used_by IS NOT NULL;
ALTER TABLE public.auth_provision_tickets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.auth_provision_tickets FROM PUBLIC, anon, authenticated, service_role;

-- Emite o tíquete. Só service_role. Revalida no banco: ator com manage_team na loja, e-mail
-- sintético exato desta loja para o tipo pedido, e no máximo 20 tíquetes abertos por loja.
CREATE FUNCTION public.auth_provision_ticket_issue(p_tenant uuid, p_kind text, p_email text, p_actor uuid) RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_slug text; v_email text := lower(btrim(coalesce(p_email, ''))); v_suffix text; v_local text; v_id uuid;
BEGIN
  IF p_kind NOT IN ('STAFF','WAITER') OR p_tenant IS NULL OR p_actor IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: tíquete inválido.' USING ERRCODE = '22023';
  END IF;
  SELECT t.slug INTO v_slug FROM public.tenants t WHERE t.id = p_tenant;
  IF v_slug IS NULL THEN RAISE EXCEPTION 'STAFF_NOT_FOUND: loja não encontrada.' USING ERRCODE = 'P0002'; END IF;
  IF NOT public._store_user_permission(p_actor, p_tenant, 'manage_team') THEN
    RAISE EXCEPTION 'FORBIDDEN: sem permissão para gerenciar a equipe.' USING ERRCODE = '42501';
  END IF;
  v_suffix := '.' || lower(v_slug) || '@' || CASE p_kind WHEN 'STAFF' THEN 'staff' ELSE 'garcom' END || '.deliverychannel.local';
  IF length(v_email) <= length(v_suffix) OR right(v_email, length(v_suffix)) <> v_suffix THEN
    RAISE EXCEPTION 'IDENTITY_CONFLICT: e-mail não pertence a esta loja.' USING ERRCODE = '22023';
  END IF;
  v_local := left(v_email, length(v_email) - length(v_suffix));
  IF v_local !~ '^[a-z0-9][a-z0-9._-]{2,31}$' THEN
    RAISE EXCEPTION 'INVALID_INPUT: usuário inválido.' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM public.auth_provision_tickets k
       WHERE k.tenant_id = p_tenant AND k.used_at IS NULL AND k.expires_at > now()) >= 20 THEN
    RAISE EXCEPTION 'RATE_LIMITED: muitos cadastros em andamento. Tente em instantes.' USING ERRCODE = '54000';
  END IF;
  INSERT INTO public.auth_provision_tickets(tenant_id, kind, email, created_by)
  VALUES (p_tenant, p_kind, v_email, p_actor) RETURNING id INTO v_id;
  RETURN v_id;
END $$;

-- Consumido só pelo gatilho de termos (dono postgres). Uso único, não expirado, e-mail exato,
-- loja existente. Qualquer divergência => false (a conta segue a regra normal de termos).
CREATE FUNCTION public._auth_provision_ticket_consume(p_user uuid, p_email text, p_meta jsonb) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_raw text := coalesce(p_meta->>'provision_ticket', ''); v_hit uuid;
BEGIN
  IF p_user IS NULL OR v_raw !~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN RETURN false; END IF;
  UPDATE public.auth_provision_tickets k SET used_at = now(), used_by = p_user
   WHERE k.id = v_raw::uuid AND k.used_at IS NULL AND k.expires_at > now()
     AND k.email = lower(btrim(coalesce(p_email, '')))
     AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = k.tenant_id)
  RETURNING k.id INTO v_hit;
  RETURN v_hit IS NOT NULL;
END $$;

REVOKE ALL ON FUNCTION public.auth_provision_ticket_issue(uuid,text,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.auth_provision_ticket_issue(uuid,text,text,uuid) TO service_role;
REVOKE ALL ON FUNCTION public._auth_provision_ticket_consume(uuid,text,jsonb) FROM PUBLIC, anon, authenticated, service_role;

-- Patch pontual das definições vivas (falha fechada), original guardado para rollback byte a byte.
CREATE TABLE public._pdv_e1b_legal_restore (fn regprocedure PRIMARY KEY, def text NOT NULL);
REVOKE ALL ON TABLE public._pdv_e1b_legal_restore FROM PUBLIC, anon, authenticated, service_role;

DO $legal$
DECLARE
  v_def text; v_marker constant text := $m$  IF COALESCE(NEW.raw_app_meta_data->>'staff_tenant_id','')$m$;
  v_check constant text := $b$  IF public._auth_provision_ticket_consume(NEW.id, NEW.email, NEW.raw_user_meta_data) THEN
    RETURN NEW;
  END IF;
$b$;
  v_record constant text := $b$  IF EXISTS (SELECT 1 FROM public.auth_provision_tickets k WHERE k.used_by = NEW.id) THEN
    RETURN NEW;
  END IF;
$b$;
  v_fn regprocedure;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY['public._legal_signup_check()'::regprocedure, 'public._legal_signup_record()'::regprocedure] LOOP
    v_def := pg_catalog.pg_get_functiondef(v_fn);
    IF position('auth_provision_ticket' IN v_def) > 0 THEN
      RAISE EXCEPTION 'PDV E1B PATCH: % já contém o tíquete', v_fn USING ERRCODE = '22023';
    END IF;
    IF position('INVITE_REQUIRED' IN pg_catalog.pg_get_functiondef('public._legal_signup_check()'::regprocedure)) = 0 THEN
      RAISE EXCEPTION 'PDV E1B PATCH: guarda de convite da Entrega 1 ausente em _legal_signup_check' USING ERRCODE = '22023';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_marker, ''))) / length(v_marker) <> 1 THEN
      RAISE EXCEPTION 'PDV E1B PATCH: trecho de funcionário (E1) não encontrado (ou repetido) em %', v_fn USING ERRCODE = '22023';
    END IF;
    INSERT INTO public._pdv_e1b_legal_restore(fn, def) VALUES (v_fn, v_def);
    EXECUTE replace(v_def, v_marker,
      CASE WHEN v_fn = 'public._legal_signup_check()'::regprocedure THEN v_check ELSE v_record END || v_marker);
  END LOOP;
END
$legal$;
REVOKE ALL ON FUNCTION public._legal_signup_check() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._legal_signup_record() FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
