-- Rollback de 20261207000100_store_tool_entitlements.sql
-- Recusa se houver dado criado por uso real (direitos fora da migração, ordem de menu salva ou totem
-- ligado/desligado manualmente). Sem CASCADE. Não toca em tenant_modules/store_tools além da chave 'totem'
-- criada pela própria migração (updated_by nulo).
DO $guard$ BEGIN
  IF EXISTS (SELECT 1 FROM public.store_tool_entitlements WHERE source <> 'migration' OR updated_by IS NOT NULL)
     OR EXISTS (SELECT 1 FROM public.store_tool_menu_order)
     OR EXISTS (SELECT 1 FROM public.tenant_modules WHERE module_key = 'totem' AND updated_by IS NOT NULL) THEN
    RAISE EXCEPTION 'TOOLS ROLLBACK: há ferramentas ou ordem de menu salvas por lojas; exporte antes de reverter.';
  END IF;
END $guard$;

DROP FUNCTION IF EXISTS public.set_store_tool_menu_order(uuid, text[]);
DROP FUNCTION IF EXISTS public.set_store_tool_activation(uuid, text, boolean);
DROP FUNCTION IF EXISTS public._store_tool_grant(uuid, text, boolean);
DROP TABLE IF EXISTS public.store_tool_menu_order;
DROP TABLE IF EXISTS public.store_tool_entitlements;

DELETE FROM public.tenant_modules WHERE module_key = 'totem' AND updated_by IS NULL;

DO $module$ DECLARE d text; BEGIN
  SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) INTO d;
  IF position(', ''totem''' in d) > 0 THEN
    EXECUTE replace(d, '''credit_tab'', ''store_presentation'', ''totem''', '''credit_tab'', ''store_presentation''');
  END IF;
END $module$;
REVOKE ALL ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) TO authenticated;

ALTER TABLE public.tenant_modules DROP CONSTRAINT IF EXISTS tenant_modules_module_key_check;
ALTER TABLE public.tenant_modules ADD CONSTRAINT tenant_modules_module_key_check
 CHECK (module_key IN ('delivery','pickup','addons','kds','dine_in','counter','service_fee',
 'printing','weight','barcode','substitution','variants','reserve_exchange','scheduling',
 'quotes','street_vendor','pos','loyalty','credit_tab','store_presentation'));

NOTIFY pgrst, 'reload schema';
