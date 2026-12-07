-- Rollback das notas fiscais. Recusa rodar se existir nota autorizada (documento fiscal precisa ser preservado 5 anos).
BEGIN;
DO $$ BEGIN
 IF to_regclass('public.order_fiscal_documents') IS NOT NULL
    AND EXISTS (SELECT 1 FROM public.order_fiscal_documents WHERE status IN ('authorized','cancelled') AND environment = 'producao') THEN
  RAISE EXCEPTION 'NOTA FISCAL DOWN: existem notas de produção; exporte antes de reverter.';
 END IF;
END $$;
DROP FUNCTION IF EXISTS public.fiscal_claim_queue(uuid,integer);
DROP FUNCTION IF EXISTS public.fiscal_caller_role(uuid);
DROP FUNCTION IF EXISTS public.get_fiscal_pos_state(uuid);
DROP TABLE IF EXISTS public.order_fiscal_documents;
NOTIFY pgrst, 'reload schema';
COMMIT;
