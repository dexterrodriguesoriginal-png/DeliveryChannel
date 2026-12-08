-- Rollback de 20261208000300_pdv_e5_cash_sessions.sql (PDV v2 — E5).
-- Só remove objetos criados pela E5. Recusa (sem mudar nada) se já houver sessão de caixa ou pedido ligado ao
-- PDV novo: dado de caixa não é apagado por rollback.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $pre$
BEGIN
  IF to_regclass('public.pdv_cash_sessions') IS NULL THEN
    RAISE EXCEPTION 'PDV E5 ROLLBACK: E5 não está aplicada; nada foi alterado';
  END IF;
  IF EXISTS (SELECT 1 FROM public.pdv_cash_sessions) OR EXISTS (SELECT 1 FROM public.pdv_cash_movements)
     OR EXISTS (SELECT 1 FROM public.orders WHERE operator_id IS NOT NULL OR register_id IS NOT NULL
                OR cash_session_id IS NOT NULL OR pdv_device_id IS NOT NULL) THEN
    RAISE EXCEPTION 'PDV E5 ROLLBACK: já existem sessões/movimentos/pedidos do PDV novo; rollback recusado para não apagar dados';
  END IF;
END
$pre$;
DROP FUNCTION IF EXISTS public.pdv_list_cash_sessions(uuid,text,integer);
DROP FUNCTION IF EXISTS public.pdv_my_cash_session(text);
DROP FUNCTION IF EXISTS public.pdv_open_cash_session(text,numeric,uuid);
DROP INDEX IF EXISTS public.orders_pdv_cash_session_idx;
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_pdv_device_fkey;
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_pdv_cash_session_fkey;
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_pdv_register_fkey;
ALTER TABLE public.orders DROP COLUMN IF EXISTS pdv_device_id, DROP COLUMN IF EXISTS cash_session_id,
  DROP COLUMN IF EXISTS register_id, DROP COLUMN IF EXISTS operator_id;
DROP TABLE IF EXISTS public.pdv_cash_movements;
DROP POLICY IF EXISTS pdv_cash_sessions_read ON public.pdv_cash_sessions;
DROP TABLE IF EXISTS public.pdv_cash_sessions;
DROP FUNCTION IF EXISTS public._pdv_cash_session_json(uuid);
DROP FUNCTION IF EXISTS public._pdv_operator_name(uuid,uuid);
DROP FUNCTION IF EXISTS public._pdv_can_view_cash(uuid,uuid);
DROP FUNCTION IF EXISTS public._pdv_cash_movements_immutable();
NOTIFY pgrst, 'reload schema';
COMMIT;
