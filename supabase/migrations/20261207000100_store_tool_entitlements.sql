-- Ferramentas da loja — fundação comercial e técnica (etapa 1 do plano de ferramentas).
--
-- Três conceitos separados:
--   1. Direito comercial (entitlement): public.store_tool_entitlements — status trial/active/canceled,
--      preço congelado (nulo enquanto não há cobrança) e data de aquisição.
--   2. Ativação do dono (interruptor Habilitar): continua em public.tenant_modules e, para Garçom e
--      Cozinha, em public.store_tools (que já protege papéis, convites e a tela da cozinha no servidor).
--      Uma única RPC, public.set_store_tool_activation, grava tudo de forma coerente.
--   3. Permissão de cada funcionário: inalterada (store_role_permissions / has_store_permission).
-- Ordem do menu "Minhas ferramentas" por loja: public.store_tool_menu_order.
--
-- Fase de construção: nada é bloqueado por pagamento. Ligar = adquirir (status active, source toggle);
-- desligar uma ferramenta obtida pelo interruptor cancela o direito. Direitos vindos de checkout futuro
-- nunca são cancelados pelo interruptor.
--
-- Aditiva e idempotente: pode rodar mais de uma vez. Não apaga nem altera linhas existentes de
-- tenant_modules/store_tools; só insere o que falta (ON CONFLICT DO NOTHING). RLS por loja.
-- Rollback: supabase/rollback/20261207000100_store_tool_entitlements_down.sql

DO $pre$
BEGIN
  IF to_regclass('public.tenant_modules') IS NULL OR to_regclass('public.store_tools') IS NULL
     OR to_regprocedure('public.set_tenant_module(uuid,text,boolean,jsonb)') IS NULL
     OR to_regprocedure('public.set_store_tool(uuid,text,boolean)') IS NULL
     OR to_regprocedure('public.is_tenant_module_member(uuid)') IS NULL THEN
    RAISE EXCEPTION 'TOOLS PRE: tenant_modules/store_tools/set_tenant_module/set_store_tool ausentes — aplicar migrações anteriores';
  END IF;
END $pre$;

-- ---------------------------------------------------------------------------
-- 1. Totem vira ferramenta ligável (chave nova em tenant_modules)
-- ---------------------------------------------------------------------------
-- Une 'totem' às chaves já presentes (outras migrações, ex.: nota_fiscal, também acrescentam chaves).
DO $chk$
DECLARE d text; v_keys text[];
BEGIN
  SELECT pg_get_constraintdef(oid) INTO d FROM pg_constraint
   WHERE conrelid = 'public.tenant_modules'::regclass AND conname = 'tenant_modules_module_key_check';
  IF d IS NULL THEN
    RAISE EXCEPTION 'TOOLS PRE: tenant_modules_module_key_check ausente, revisar antes de migrar';
  END IF;
  IF position('''totem''' in d) = 0 THEN
    SELECT array_agg(DISTINCT m[1] ORDER BY m[1]) INTO v_keys FROM regexp_matches(d, '''([a-z_]+)''', 'g') AS m;
    IF v_keys IS NULL OR NOT ('delivery' = ANY (v_keys)) OR NOT ('store_presentation' = ANY (v_keys)) THEN
      RAISE EXCEPTION 'TOOLS PRE: tenant_modules_module_key_check com formato inesperado: %', d;
    END IF;
    v_keys := v_keys || ARRAY['totem'];
    ALTER TABLE public.tenant_modules DROP CONSTRAINT tenant_modules_module_key_check;
    -- ARRAY['a','b'] para que a definição continue legível por outras migrações.
    EXECUTE format('ALTER TABLE public.tenant_modules ADD CONSTRAINT tenant_modules_module_key_check CHECK (module_key = ANY (ARRAY[%s]::text[]))',
      (SELECT string_agg(quote_literal(k), ',' ORDER BY k) FROM unnest(v_keys) AS k));
  END IF;
END $chk$;

-- Só acrescenta 'totem' à lista da RPC já instalada; a checagem de dono permanece intocada.
DO $module$ DECLARE d text; BEGIN
  SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) INTO d;
  IF position('''totem''' in d) = 0 THEN
    IF position('IF v_role IS DISTINCT FROM ''OWNER'' THEN' in d) = 0
       OR position('''credit_tab'', ''store_presentation''' in d) = 0 THEN
      RAISE EXCEPTION 'TOOLS PRE: assinatura de set_tenant_module incompatível, revisar antes de migrar';
    END IF;
    d := replace(d, '''credit_tab'', ''store_presentation''', '''credit_tab'', ''store_presentation'', ''totem''');
    EXECUTE d;
  END IF;
END $module$;
REVOKE ALL ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Direito comercial por loja
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.store_tool_entitlements (
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  tool_key text NOT NULL CONSTRAINT store_tool_entitlements_key_fmt CHECK (tool_key ~ '^[a-z][a-z0-9_]{1,39}$'),
  status text NOT NULL DEFAULT 'active' CONSTRAINT store_tool_entitlements_status_check CHECK (status IN ('trial','active','canceled')),
  price_cents_snapshot integer CONSTRAINT store_tool_entitlements_price_check CHECK (price_cents_snapshot IS NULL OR price_cents_snapshot >= 0),
  currency text NOT NULL DEFAULT 'BRL' CONSTRAINT store_tool_entitlements_currency_check CHECK (currency ~ '^[A-Z]{3}$'),
  billing_interval text CONSTRAINT store_tool_entitlements_interval_check CHECK (billing_interval IS NULL OR billing_interval IN ('month','year')),
  source text NOT NULL DEFAULT 'toggle' CONSTRAINT store_tool_entitlements_source_check CHECK (source IN ('toggle','migration','checkout','admin')),
  acquired_at timestamptz NOT NULL DEFAULT now(),
  trial_ends_at timestamptz,
  canceled_at timestamptz,
  updated_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, tool_key)
);
ALTER TABLE public.store_tool_entitlements ENABLE ROW LEVEL SECURITY;
DO $p$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='store_tool_entitlements' AND policyname='store_tool_entitlements_member_read') THEN
    CREATE POLICY store_tool_entitlements_member_read ON public.store_tool_entitlements
      FOR SELECT TO authenticated USING (public.is_tenant_module_member(tenant_id));
  END IF;
END $p$;
REVOKE ALL ON public.store_tool_entitlements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.store_tool_entitlements TO authenticated;
GRANT ALL ON public.store_tool_entitlements TO service_role;

-- ---------------------------------------------------------------------------
-- 3. Ordem do menu "Minhas ferramentas" (por loja: a equipe inteira vê a mesma ordem)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.store_tool_menu_order (
  tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
  items text[] NOT NULL DEFAULT '{}'::text[] CONSTRAINT store_tool_menu_order_size CHECK (cardinality(items) <= 40),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.store_tool_menu_order ENABLE ROW LEVEL SECURITY;
DO $p$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='store_tool_menu_order' AND policyname='store_tool_menu_order_member_read') THEN
    CREATE POLICY store_tool_menu_order_member_read ON public.store_tool_menu_order
      FOR SELECT TO authenticated USING (public.is_tenant_module_member(tenant_id));
  END IF;
END $p$;
REVOKE ALL ON public.store_tool_menu_order FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.store_tool_menu_order TO authenticated;
GRANT ALL ON public.store_tool_menu_order TO service_role;

-- ---------------------------------------------------------------------------
-- 4. RPC única de ativação (interruptor Habilitar)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._store_tool_grant(p_tenant uuid, p_tool text, p_enabled boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF p_enabled THEN
    INSERT INTO public.store_tool_entitlements AS e (tenant_id, tool_key, status, source, acquired_at, updated_by)
    VALUES (p_tenant, p_tool, 'active', 'toggle', pg_catalog.now(), auth.uid())
    ON CONFLICT (tenant_id, tool_key) DO UPDATE
      SET status = CASE WHEN e.status = 'canceled' THEN 'active' ELSE e.status END,
          source = CASE WHEN e.status = 'canceled' THEN 'toggle' ELSE e.source END,
          acquired_at = CASE WHEN e.status = 'canceled' THEN pg_catalog.now() ELSE e.acquired_at END,
          canceled_at = NULL,
          updated_by = auth.uid(),
          updated_at = pg_catalog.now()
      WHERE e.status = 'canceled';
  ELSE
    -- Fase de construção: adquirida = ligada. Só cancela direitos gratuitos (interruptor/migração).
    UPDATE public.store_tool_entitlements
       SET status = 'canceled', canceled_at = pg_catalog.now(), updated_by = auth.uid(), updated_at = pg_catalog.now()
     WHERE tenant_id = p_tenant AND tool_key = p_tool AND status <> 'canceled' AND source IN ('toggle','migration');
  END IF;
END $$;
REVOKE ALL ON FUNCTION public._store_tool_grant(uuid,text,boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.set_store_tool_activation(p_tenant uuid, p_tool text, p_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_role text;
  v_also text[] := ARRAY[]::text[];
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Faça login para alterar as ferramentas.' USING ERRCODE = '42501';
  END IF;
  SELECT tu.role_id INTO v_role FROM public.tenant_users tu
   WHERE tu.tenant_id = p_tenant AND tu.user_id = auth.uid() AND tu.status = 'ACTIVE';
  IF v_role IS DISTINCT FROM 'OWNER' THEN
    RAISE EXCEPTION 'TOOL_OWNER_REQUIRED: Apenas o proprietário pode ligar ou desligar ferramentas.' USING ERRCODE = '42501';
  END IF;
  IF p_enabled IS NULL OR p_tool IS NULL OR p_tool NOT IN (
    'pos','delivery','pickup','addons','dine_in','service_fee','printing','store_presentation','totem','kds','waiter'
  ) THEN
    RAISE EXCEPTION 'TOOL_INVALID: Ferramenta indisponível.' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_tenant::text || '|tool-activation|' || p_tool, 0));

  IF p_tool = 'kds' THEN
    -- Cozinha (KDS) com TV de chamada: um interruptor só. store_tools.kitchen protege a tela e o papel
    -- Cozinha no servidor; tenant_modules.kds acompanha (alertas do Dashboard).
    PERFORM public.set_store_tool(p_tenant, 'kitchen', p_enabled);
    INSERT INTO public.tenant_modules (tenant_id, module_key, enabled, updated_by, updated_at)
    VALUES (p_tenant, 'kds', p_enabled, auth.uid(), pg_catalog.now())
    ON CONFLICT (tenant_id, module_key) DO UPDATE
      SET enabled = EXCLUDED.enabled, updated_by = EXCLUDED.updated_by, updated_at = EXCLUDED.updated_at
      WHERE public.tenant_modules.enabled IS DISTINCT FROM EXCLUDED.enabled;
  ELSIF p_tool = 'waiter' THEN
    -- Garçom exige Mesa/Comanda: ligar o Garçom liga o salão junto (desligar não mexe no salão).
    IF p_enabled AND NOT EXISTS (
      SELECT 1 FROM public.tenant_modules tm WHERE tm.tenant_id = p_tenant AND tm.module_key = 'dine_in' AND tm.enabled
    ) THEN
      PERFORM public.set_tenant_module(p_tenant, 'dine_in', true, '{}'::jsonb);
      PERFORM public._store_tool_grant(p_tenant, 'dine_in', true);
      v_also := array_append(v_also, 'dine_in');
    END IF;
    PERFORM public.set_store_tool(p_tenant, 'waiter', p_enabled);
  ELSE
    PERFORM public.set_tenant_module(p_tenant, p_tool, p_enabled, '{}'::jsonb);
  END IF;

  PERFORM public._store_tool_grant(p_tenant, p_tool, p_enabled);
  RETURN pg_catalog.jsonb_build_object('tool', p_tool, 'enabled', p_enabled, 'alsoEnabled', pg_catalog.to_jsonb(v_also));
END $$;
REVOKE ALL ON FUNCTION public.set_store_tool_activation(uuid,text,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_store_tool_activation(uuid,text,boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. RPC da ordem do menu (dono ou gerente)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_store_tool_menu_order(p_tenant uuid, p_items text[])
RETURNS text[] LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Faça login para organizar o menu.' USING ERRCODE = '42501';
  END IF;
  SELECT tu.role_id INTO v_role FROM public.tenant_users tu
   WHERE tu.tenant_id = p_tenant AND tu.user_id = auth.uid() AND tu.status = 'ACTIVE';
  IF v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER') THEN
    RAISE EXCEPTION 'TOOL_ORDER_FORBIDDEN: Apenas o dono ou o gerente organizam o menu.' USING ERRCODE = '42501';
  END IF;
  IF p_items IS NULL OR cardinality(p_items) > 40
     OR EXISTS (SELECT 1 FROM unnest(p_items) x WHERE x IS NULL OR x !~ '^[a-z][a-z0-9_-]{0,39}$')
     OR (SELECT count(DISTINCT x) FROM unnest(p_items) x) <> cardinality(p_items) THEN
    RAISE EXCEPTION 'TOOL_ORDER_INVALID: Ordem inválida.' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.store_tool_menu_order (tenant_id, items, updated_by, updated_at)
  VALUES (p_tenant, p_items, auth.uid(), pg_catalog.now())
  ON CONFLICT (tenant_id) DO UPDATE SET items = EXCLUDED.items, updated_by = EXCLUDED.updated_by, updated_at = EXCLUDED.updated_at;
  RETURN p_items;
END $$;
REVOKE ALL ON FUNCTION public.set_store_tool_menu_order(uuid,text[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_store_tool_menu_order(uuid,text[]) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. Dados existentes → direitos (só insere o que falta; nada é alterado ou apagado)
-- ---------------------------------------------------------------------------
-- Totem: lojas que já usam (usuário ativo ou aparelho não revogado) continuam com o totem ligado.
DO $totem$ BEGIN
  IF to_regclass('public.totem_users') IS NOT NULL THEN
    INSERT INTO public.tenant_modules (tenant_id, module_key, enabled)
    SELECT DISTINCT u.tenant_id, 'totem', true FROM public.totem_users u WHERE u.is_active
    ON CONFLICT (tenant_id, module_key) DO NOTHING;
  END IF;
  IF to_regclass('public.totem_devices') IS NOT NULL THEN
    INSERT INTO public.tenant_modules (tenant_id, module_key, enabled)
    SELECT DISTINCT d.tenant_id, 'totem', true FROM public.totem_devices d WHERE d.revoked_at IS NULL
    ON CONFLICT (tenant_id, module_key) DO NOTHING;
  END IF;
END $totem$;

INSERT INTO public.store_tool_entitlements (tenant_id, tool_key, status, source, acquired_at)
SELECT tm.tenant_id, tm.module_key, 'active', 'migration', COALESCE(tm.updated_at, pg_catalog.now())
FROM public.tenant_modules tm
WHERE tm.enabled AND tm.module_key IN ('pos','delivery','pickup','addons','dine_in','service_fee','printing','store_presentation','totem')
ON CONFLICT (tenant_id, tool_key) DO NOTHING;

-- Lojas sem nenhuma linha em tenant_modules seguem o comportamento legado (entrega, retirada, PDV, impressão).
INSERT INTO public.store_tool_entitlements (tenant_id, tool_key, status, source)
SELECT t.id, k.key, 'active', 'migration'
FROM public.tenants t CROSS JOIN unnest(ARRAY['delivery','pickup','pos','printing']) AS k(key)
WHERE NOT EXISTS (SELECT 1 FROM public.tenant_modules tm WHERE tm.tenant_id = t.id)
ON CONFLICT (tenant_id, tool_key) DO NOTHING;

-- Garçom e Cozinha: a fonte é store_tools (a mesma que protege papéis e telas no servidor).
INSERT INTO public.store_tool_entitlements (tenant_id, tool_key, status, source)
SELECT st.tenant_id, CASE st.tool WHEN 'kitchen' THEN 'kds' ELSE 'waiter' END, 'active', 'migration'
FROM public.store_tools st WHERE st.enabled
ON CONFLICT (tenant_id, tool_key) DO NOTHING;

NOTIFY pgrst, 'reload schema';
