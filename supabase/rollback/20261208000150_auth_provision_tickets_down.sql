-- Rollback de 20261208000150_auth_provision_tickets.sql (PDV v2 — E1b).
-- Devolve _legal_signup_check/_legal_signup_record à definição guardada (byte a byte) e remove o tíquete.
-- Não toca em auth.users/public.users: contas já criadas continuam existindo.
BEGIN;
DO $restore$
DECLARE r record; n int := 0;
BEGIN
  IF to_regclass('public._pdv_e1b_legal_restore') IS NULL THEN
    RAISE EXCEPTION 'PDV E1B ROLLBACK: _pdv_e1b_legal_restore ausente; nada foi alterado' USING ERRCODE = '22023';
  END IF;
  FOR r IN SELECT fn, def FROM public._pdv_e1b_legal_restore LOOP
    EXECUTE r.def; n := n + 1;
  END LOOP;
  IF n <> 2 THEN RAISE EXCEPTION 'PDV E1B ROLLBACK: esperava 2 definições, achou %', n USING ERRCODE = '22023'; END IF;
END
$restore$;
REVOKE ALL ON FUNCTION public._legal_signup_check() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._legal_signup_record() FROM PUBLIC, anon, authenticated;
DROP TABLE public._pdv_e1b_legal_restore;
DROP FUNCTION IF EXISTS public._auth_provision_ticket_consume(uuid,text,jsonb);
DROP FUNCTION IF EXISTS public.auth_provision_ticket_issue(uuid,text,text,uuid);
DROP TABLE IF EXISTS public.auth_provision_tickets;
NOTIFY pgrst, 'reload schema';
COMMIT;
