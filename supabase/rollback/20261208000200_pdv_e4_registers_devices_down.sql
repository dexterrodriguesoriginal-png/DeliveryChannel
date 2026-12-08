-- Rollback de 20261208000200_pdv_e4_registers_devices.sql (PDV v2 — E4).
-- Só remove objetos criados pela E4. Recusa se a E5 (sessões de caixa) ainda estiver aplicada.
BEGIN;
DO $pre$
BEGIN
  IF to_regclass('public.pdv_cash_sessions') IS NOT NULL THEN
    RAISE EXCEPTION 'PDV E4 ROLLBACK: reverta a E5 (20261208000300) primeiro; nada foi alterado';
  END IF;
END
$pre$;
DROP FUNCTION IF EXISTS public.pdv_device_context(text);
DROP FUNCTION IF EXISTS public.pdv_redeem_pairing_code(text,text,text);
DROP FUNCTION IF EXISTS public.pdv_set_device_register(uuid,uuid);
DROP FUNCTION IF EXISTS public.pdv_revoke_device(uuid);
DROP FUNCTION IF EXISTS public.pdv_create_pairing_code(uuid,text,uuid,text);
DROP FUNCTION IF EXISTS public.pdv_list_devices(uuid);
DROP FUNCTION IF EXISTS public.pdv_save_register(uuid,uuid,integer,text,boolean,boolean,text,integer,boolean);
DROP FUNCTION IF EXISTS public.pdv_list_registers(uuid);
DROP FUNCTION IF EXISTS public._pdv_device_by_token(text);
DROP FUNCTION IF EXISTS public._pdv_client_ip_hash();
DROP FUNCTION IF EXISTS public._pdv_token_hash(text);
DROP FUNCTION IF EXISTS public._pdv_new_code();
DROP FUNCTION IF EXISTS public._pdv_require_manager(uuid);
DROP FUNCTION IF EXISTS public._pdv_is_manager(uuid);
DROP FUNCTION IF EXISTS public._pdv_v2_enabled(uuid);
DROP TABLE IF EXISTS public.pdv_pairing_codes;
DROP TABLE IF EXISTS public.pdv_devices;
DROP TABLE IF EXISTS public.pdv_registers;
NOTIFY pgrst, 'reload schema';
COMMIT;
