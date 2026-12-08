-- Rollback de 20261208000100_pdv_e1_staff_profiles.sql (PDV v2 — E1).
-- Remove só objetos novos e devolve _legal_signup_check/_legal_signup_record à definição guardada antes da migração.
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

-- Devolve as funções de termos exatamente como estavam antes da migração (definição guardada).
DO $restore$
DECLARE r record; n int := 0;
BEGIN
  IF to_regclass('public._pdv_e1_legal_restore') IS NULL THEN
    RAISE EXCEPTION 'PDV E1 ROLLBACK: _pdv_e1_legal_restore ausente; nada foi alterado' USING ERRCODE = '22023';
  END IF;
  FOR r IN SELECT fn, def FROM public._pdv_e1_legal_restore LOOP
    EXECUTE r.def; n := n + 1;
  END LOOP;
  IF n <> 2 THEN RAISE EXCEPTION 'PDV E1 ROLLBACK: esperava 2 definições, achou %', n USING ERRCODE = '22023'; END IF;
END
$restore$;
REVOKE ALL ON FUNCTION public._legal_signup_check() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._legal_signup_record() FROM PUBLIC, anon, authenticated;
DROP TABLE public._pdv_e1_legal_restore;

NOTIFY pgrst, 'reload schema';
COMMIT;
