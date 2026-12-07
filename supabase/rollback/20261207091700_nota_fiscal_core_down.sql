-- Rollback do núcleo da nota fiscal. Rode antes o rollback 20261207091800.
-- Recusa rodar se alguma loja já conectou a Focus ou ligou a ferramenta (exporte/remova antes).
BEGIN;
DO $$ DECLARE d text; v_def text; v_keys text[]; BEGIN
 IF to_regclass('public.order_fiscal_documents') IS NOT NULL THEN
  RAISE EXCEPTION 'NOTA FISCAL DOWN: reverta primeiro 20261207091800.';
 END IF;
 IF EXISTS (SELECT 1 FROM private.tenant_fiscal_credentials) OR EXISTS (SELECT 1 FROM public.tenant_modules WHERE module_key = 'nota_fiscal') THEN
  RAISE EXCEPTION 'NOTA FISCAL DOWN: há lojas usando a ferramenta; remova os dados antes de reverter.';
 END IF;
 SELECT definition INTO d FROM public._nota_fiscal_20261207_restore WHERE signature = 'set_tenant_module(uuid,text,boolean,jsonb)';
 IF d IS NOT NULL THEN EXECUTE d; END IF;
 SELECT pg_get_constraintdef(c.oid) INTO v_def FROM pg_constraint c
  WHERE c.conname = 'tenant_modules_module_key_check' AND c.conrelid = 'public.tenant_modules'::regclass;
 IF v_def IS NOT NULL AND position('''nota_fiscal''' in v_def) > 0 THEN
  SELECT array_agg(DISTINCT m[1] ORDER BY m[1]) INTO v_keys FROM regexp_matches(v_def, '''([a-z_]+)''', 'g') AS m WHERE m[1] <> 'nota_fiscal';
  ALTER TABLE public.tenant_modules DROP CONSTRAINT tenant_modules_module_key_check;
  -- ARRAY['a','b'] (e não '{a,b}') para que a definição continue legível por outras migrations.
  EXECUTE format('ALTER TABLE public.tenant_modules ADD CONSTRAINT tenant_modules_module_key_check CHECK (module_key = ANY (ARRAY[%s]::text[]))',
   (SELECT string_agg(quote_literal(k), ',' ORDER BY k) FROM unnest(v_keys) AS k));
 END IF;
END $$;
DROP FUNCTION IF EXISTS public.invite_fiscal_accountant(uuid,text,text);
DROP FUNCTION IF EXISTS public.revoke_fiscal_accountant(uuid,uuid);
DROP FUNCTION IF EXISTS public.apply_fiscal_template(uuid,uuid,text,jsonb,boolean);
DROP FUNCTION IF EXISTS public.save_product_fiscal(uuid,jsonb);
DROP FUNCTION IF EXISTS public.save_fiscal_settings(uuid,jsonb);
DROP FUNCTION IF EXISTS public.fiscal_put_credential(uuid,text,text,text);
DROP FUNCTION IF EXISTS public.fiscal_get_credential(uuid,text);
DROP FUNCTION IF EXISTS public.fiscal_delete_credential(uuid,text);
DROP FUNCTION IF EXISTS public.fiscal_vault_key();
DROP TABLE IF EXISTS public.fiscal_accountant_invites;
DROP TABLE IF EXISTS public.category_fiscal_defaults;
DROP TABLE IF EXISTS public.product_fiscal_data;
DROP TABLE IF EXISTS private.tenant_fiscal_credentials;
DROP TABLE IF EXISTS public.tenant_fiscal_settings;
DROP FUNCTION IF EXISTS public._fiscal_text(jsonb,text);
DROP FUNCTION IF EXISTS public._fiscal_num(jsonb,text);
DROP FUNCTION IF EXISTS public._fiscal_role(uuid);
DROP TABLE IF EXISTS public._nota_fiscal_20261207_restore;
NOTIFY pgrst, 'reload schema';
COMMIT;
