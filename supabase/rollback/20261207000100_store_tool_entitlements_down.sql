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

-- Tira só 'totem' da lista atual (mantém chaves de outras migrações, ex.: nota_fiscal).
DO $chk$ DECLARE d text; v_keys text[]; BEGIN
  SELECT pg_get_constraintdef(oid) INTO d FROM pg_constraint
   WHERE conrelid = 'public.tenant_modules'::regclass AND conname = 'tenant_modules_module_key_check';
  IF d IS NOT NULL AND position('''totem''' in d) > 0 THEN
    SELECT array_agg(DISTINCT m[1] ORDER BY m[1]) INTO v_keys FROM regexp_matches(d, '''([a-z_]+)''', 'g') AS m
     WHERE m[1] <> 'totem';
    ALTER TABLE public.tenant_modules DROP CONSTRAINT tenant_modules_module_key_check;
    EXECUTE format('ALTER TABLE public.tenant_modules ADD CONSTRAINT tenant_modules_module_key_check CHECK (module_key = ANY (ARRAY[%s]::text[]))',
      (SELECT string_agg(quote_literal(k), ',' ORDER BY k) FROM unnest(v_keys) AS k));
  END IF;
END $chk$;

NOTIFY pgrst, 'reload schema';
