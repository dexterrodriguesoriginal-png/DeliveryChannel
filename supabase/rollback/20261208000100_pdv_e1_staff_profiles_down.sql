-- Rollback de 20261208000100_pdv_e1_staff_profiles.sql (PDV v2 — E1).
-- Remove só objetos novos e devolve _legal_signup_check/_legal_signup_record à definição de 20261027005000.
-- Não toca em auth.users, public.users, tenant_users nem waiter_profiles: contas de funcionário já criadas
-- continuam existindo (nada é apagado); apenas perdem o perfil staff_profiles e o PIN.
BEGIN;
DROP TRIGGER IF EXISTS staff_sync_from_waiter ON public.waiter_profiles;
DROP FUNCTION IF EXISTS public.staff_verify_pin(uuid,text,text);
DROP FUNCTION IF EXISTS public.staff_clear_pin(uuid,uuid);
DROP FUNCTION IF EXISTS public.staff_set_pin(uuid,uuid,text);
DROP FUNCTION IF EXISTS public.staff_list(uuid);
DROP FUNCTION IF EXISTS public.staff_mark_login(uuid,uuid);
DROP FUNCTION IF EXISTS public.staff_login_check(text,text,text);
DROP FUNCTION IF EXISTS public.staff_set_active(uuid,uuid,uuid,boolean);
DROP FUNCTION IF EXISTS public.staff_update(uuid,uuid,uuid,text,text,text,text);
DROP FUNCTION IF EXISTS public.staff_can_manage(uuid,uuid,uuid);
DROP FUNCTION IF EXISTS public.staff_assert_member(uuid,uuid);
DROP FUNCTION IF EXISTS public.staff_provision(uuid,uuid,text,text,text,text,text,text,uuid);
DROP FUNCTION IF EXISTS public.staff_reusable_identity(uuid,text);
DROP FUNCTION IF EXISTS public.staff_username_state(uuid,text);
DROP FUNCTION IF EXISTS public._staff_pin_is_acceptable(text);
DROP FUNCTION IF EXISTS public._staff_actor_can_manage_role(uuid,uuid,text);
DROP FUNCTION IF EXISTS public._staff_synthetic_email(uuid,text);
DROP FUNCTION IF EXISTS public._staff_sync_from_waiter();
DROP TABLE IF EXISTS public.staff_pins;
DROP TABLE IF EXISTS public.staff_profiles;

CREATE OR REPLACE FUNCTION public._legal_signup_check() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF COALESCE(NEW.raw_app_meta_data->>'waiter_tenant_id','') ~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' THEN
    IF EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (NEW.raw_app_meta_data->>'waiter_tenant_id')::uuid) THEN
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
  IF NEW.raw_app_meta_data->>'provider' = 'email' THEN
    INSERT INTO public.legal_acceptances(user_id,audience,version)
    VALUES(NEW.id,NEW.raw_user_meta_data->>'legal_audience',public._legal_version()) ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._legal_signup_record() FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
