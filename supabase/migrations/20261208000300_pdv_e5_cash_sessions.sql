-- Migration: 20261208000300_pdv_e5_cash_sessions.sql
-- Rollback:  supabase/rollback/20261208000300_pdv_e5_cash_sessions_down.sql
-- PDV v2 — Etapa E5 (docs/pdv/plano_pdv.md §5.2 e §5.3): sessão de caixa e movimentos de caixa.
--
-- Aditiva: só cria objetos novos e 4 colunas ANULÁVEIS em `orders` (pedidos antigos ficam nulos; sem reescrita
-- da tabela, FKs criadas NOT VALID e validadas depois, lock_timeout curto). NÃO redefine nenhuma função existente:
-- o PRE aborta se qualquer nome novo já existir.
-- Regras:
--  - Uma sessão ABERTA por operador e uma por caixa (índices únicos parciais WHERE status = 'OPEN').
--  - Abrir caixa = sessão + movimento OPENING na mesma transação (pdv_open_cash_session).
--  - Movimentos são só-anexar: gatilho recusa UPDATE, DELETE e TRUNCATE (correção futura por estorno/ajuste).
--  - Quem abre: membro ATIVO com a permissão `manage_cashier` (caixa e dono por padrão), num aparelho POS pareado
--    e não revogado da mesma loja, com o interruptor pdv_v2 ligado.
--  - Leitura (RLS): o operador lê só as próprias sessões/movimentos; dono e gerente leem todas da loja.
--    Ninguém escreve direto: só RPCs SECURITY DEFINER com search_path vazio.
-- Fechamento, sangria, suprimento e conciliação ficam para a E16/E17 (só a estrutura existe aqui).
BEGIN;
SET LOCAL lock_timeout = '5s';

DO $pre$
DECLARE v_name text;
BEGIN
  IF to_regclass('public.pdv_registers') IS NULL OR to_regclass('public.pdv_devices') IS NULL
   OR to_regprocedure('public._pdv_device_by_token(text)') IS NULL OR to_regprocedure('public._pdv_v2_enabled(uuid)') IS NULL
   OR to_regprocedure('public._pdv_is_manager(uuid)') IS NULL
   OR to_regprocedure('public._store_user_permission(uuid,uuid,text)') IS NULL
   OR to_regclass('public.orders') IS NULL OR to_regclass('public.staff_profiles') IS NULL THEN
    RAISE EXCEPTION 'PDV E5 PRE: pré-requisitos ausentes (E4 caixas/aparelhos, permissões da Entrega 1, orders)';
  END IF;
  FOREACH v_name IN ARRAY ARRAY['public.pdv_cash_sessions','public.pdv_cash_movements'] LOOP
    IF to_regclass(v_name) IS NOT NULL THEN RAISE EXCEPTION 'PDV E5 PRE: % já existe; nada foi alterado', v_name; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'orders'
             AND column_name IN ('operator_id','register_id','cash_session_id','pdv_device_id')) THEN
    RAISE EXCEPTION 'PDV E5 PRE: orders já tem coluna do PDV; nada foi alterado';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN (
      '_pdv_cash_movements_immutable','_pdv_can_view_cash','_pdv_cash_session_json','_pdv_operator_name',
      'pdv_open_cash_session','pdv_my_cash_session','pdv_list_cash_sessions')) THEN
    RAISE EXCEPTION 'PDV E5 PRE: já existe função com nome do PDV E5; nada foi alterado (não sobrescrevemos funções vivas)';
  END IF;
END
$pre$;

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------
CREATE TABLE public.pdv_cash_sessions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id       uuid NOT NULL REFERENCES public.tenants(id),
  register_id     uuid NOT NULL,
  device_id       uuid REFERENCES public.pdv_devices(id),
  operator_id     uuid NOT NULL,
  status          text NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','CLOSED','RECONCILED')),
  opening_float   numeric(12,2) NOT NULL CHECK (opening_float >= 0 AND opening_float <= 100000),
  opened_at       timestamptz NOT NULL DEFAULT now(),
  closed_at       timestamptz,
  closed_by       uuid,
  close_mode      text CHECK (close_mode IS NULL OR close_mode IN ('BLIND','OPEN')),
  counted         jsonb CHECK (counted IS NULL OR jsonb_typeof(counted) = 'object'),
  expected        jsonb CHECK (expected IS NULL OR jsonb_typeof(expected) = 'object'),
  difference      jsonb CHECK (difference IS NULL OR jsonb_typeof(difference) = 'object'),
  reconciled_by   uuid,
  reconciled_at   timestamptz,
  notes           text CHECK (notes IS NULL OR length(notes) <= 1000),
  CHECK ((status = 'OPEN') = (closed_at IS NULL)),
  UNIQUE (tenant_id, id),
  FOREIGN KEY (tenant_id, register_id) REFERENCES public.pdv_registers(tenant_id, id)
);
-- Dois caixas abertos para o mesmo operador (na loja) ou para o mesmo caixa falham.
CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_operator ON public.pdv_cash_sessions (tenant_id, operator_id) WHERE status = 'OPEN';
CREATE UNIQUE INDEX pdv_cash_sessions_one_open_per_register ON public.pdv_cash_sessions (register_id) WHERE status = 'OPEN';
CREATE INDEX pdv_cash_sessions_tenant_idx ON public.pdv_cash_sessions (tenant_id, status, opened_at DESC);

CREATE TABLE public.pdv_cash_movements (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id    uuid NOT NULL,
  session_id   uuid NOT NULL,
  kind         text NOT NULL CHECK (kind IN ('OPENING','SALE','SUPPLY','WITHDRAWAL','REFUND','ADJUSTMENT')),
  method       text NOT NULL DEFAULT 'CASH' CHECK (method IN ('CASH','PIX','CREDIT','DEBIT','VOUCHER','OTHER')),
  amount       numeric(12,2) NOT NULL CHECK (abs(amount) <= 1000000),
  reason       text CHECK (reason IS NULL OR length(reason) <= 300),
  order_id     uuid REFERENCES public.orders(id),
  return_id    uuid,
  created_by   uuid NOT NULL,
  approved_by  uuid,
  created_at   timestamptz NOT NULL DEFAULT now(),
  -- OPENING ≥ 0; ADJUSTMENT com sinal (≠ 0); o resto é sempre positivo (o tipo diz a direção).
  CHECK (CASE kind WHEN 'OPENING' THEN amount >= 0 WHEN 'ADJUSTMENT' THEN amount <> 0 ELSE amount > 0 END),
  FOREIGN KEY (tenant_id, session_id) REFERENCES public.pdv_cash_sessions(tenant_id, id)
);
CREATE INDEX pdv_cash_movements_session_idx ON public.pdv_cash_movements (session_id, created_at);
CREATE INDEX pdv_cash_movements_tenant_idx ON public.pdv_cash_movements (tenant_id, created_at DESC);
CREATE UNIQUE INDEX pdv_cash_movements_one_opening ON public.pdv_cash_movements (session_id) WHERE kind = 'OPENING';

-- Só-anexar.
CREATE FUNCTION public._pdv_cash_movements_immutable() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'CASH_MOVEMENT_IMMUTABLE: movimento de caixa não pode ser alterado nem apagado; registre um ajuste.' USING ERRCODE = '42501';
END $$;
CREATE TRIGGER pdv_cash_movements_no_update BEFORE UPDATE OR DELETE ON public.pdv_cash_movements
  FOR EACH ROW EXECUTE FUNCTION public._pdv_cash_movements_immutable();
CREATE TRIGGER pdv_cash_movements_no_truncate BEFORE TRUNCATE ON public.pdv_cash_movements
  FOR EACH STATEMENT EXECUTE FUNCTION public._pdv_cash_movements_immutable();

-- Colunas novas em orders (anuláveis; pedidos antigos ficam nulos). FKs NOT VALID + VALIDATE: sem varrer com lock pesado.
ALTER TABLE public.orders
  ADD COLUMN operator_id uuid,
  ADD COLUMN register_id uuid,
  ADD COLUMN cash_session_id uuid,
  ADD COLUMN pdv_device_id uuid;
ALTER TABLE public.orders ADD CONSTRAINT orders_pdv_register_fkey FOREIGN KEY (register_id) REFERENCES public.pdv_registers(id) NOT VALID;
ALTER TABLE public.orders ADD CONSTRAINT orders_pdv_cash_session_fkey FOREIGN KEY (cash_session_id) REFERENCES public.pdv_cash_sessions(id) NOT VALID;
ALTER TABLE public.orders ADD CONSTRAINT orders_pdv_device_fkey FOREIGN KEY (pdv_device_id) REFERENCES public.pdv_devices(id) NOT VALID;
ALTER TABLE public.orders VALIDATE CONSTRAINT orders_pdv_register_fkey;
ALTER TABLE public.orders VALIDATE CONSTRAINT orders_pdv_cash_session_fkey;
ALTER TABLE public.orders VALIDATE CONSTRAINT orders_pdv_device_fkey;
CREATE INDEX orders_pdv_cash_session_idx ON public.orders (cash_session_id) WHERE cash_session_id IS NOT NULL;
COMMENT ON COLUMN public.orders.cash_session_id IS 'PDV v2 (E5): sessão de caixa da venda. Nulo para pedidos que não vieram do PDV novo.';

ALTER TABLE public.pdv_cash_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pdv_cash_movements ENABLE ROW LEVEL SECURITY;
-- Os privilégios padrão do Supabase dão ALL a anon/authenticated/service_role em tabelas novas: zera e concede só o necessário.
REVOKE ALL ON TABLE public.pdv_cash_sessions, public.pdv_cash_movements FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.pdv_cash_sessions, public.pdv_cash_movements TO authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.pdv_cash_sessions TO service_role;
GRANT SELECT, INSERT ON TABLE public.pdv_cash_movements TO service_role;

COMMENT ON TABLE public.pdv_cash_sessions IS 'PDV v2: sessão de caixa (turno). Uma aberta por operador e por caixa. Escrita só por RPC.';
COMMENT ON TABLE public.pdv_cash_movements IS 'PDV v2: movimentos de caixa, só-anexar (sem UPDATE/DELETE/TRUNCATE).';

-- ---------------------------------------------------------------------------
-- 2. Funções internas e RLS
-- ---------------------------------------------------------------------------
-- Pode ver a sessão: o próprio operador (ainda membro ativo) ou dono/gerente da loja.
CREATE FUNCTION public._pdv_can_view_cash(p_tenant uuid, p_operator uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND (
    (p_operator = auth.uid() AND EXISTS (SELECT 1 FROM public.tenant_users tu
       WHERE tu.user_id = auth.uid() AND tu.tenant_id = p_tenant AND tu.status = 'ACTIVE'))
    OR public._pdv_is_manager(p_tenant));
$$;

CREATE POLICY pdv_cash_sessions_read ON public.pdv_cash_sessions FOR SELECT TO authenticated
  USING (public._pdv_can_view_cash(tenant_id, operator_id));
CREATE POLICY pdv_cash_movements_read ON public.pdv_cash_movements FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.pdv_cash_sessions s WHERE s.id = session_id AND s.tenant_id = pdv_cash_movements.tenant_id));

CREATE FUNCTION public._pdv_operator_name(p_tenant uuid, p_user uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE((SELECT sp.display_name FROM public.staff_profiles sp WHERE sp.tenant_id = p_tenant AND sp.user_id = p_user),
                  (SELECT NULLIF(btrim(u.name), '') FROM public.users u WHERE u.id = p_user), 'Operador');
$$;

CREATE FUNCTION public._pdv_cash_session_json(p_session uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('id', s.id, 'tenant_id', s.tenant_id, 'status', s.status,
    'register', jsonb_build_object('id', r.id, 'number', r.number, 'name', r.name),
    'device_id', s.device_id, 'operator_id', s.operator_id, 'operator_name', public._pdv_operator_name(s.tenant_id, s.operator_id),
    'opening_float', s.opening_float, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
    'movements', (SELECT count(*) FROM public.pdv_cash_movements m WHERE m.session_id = s.id))
  FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id = s.register_id
  WHERE s.id = p_session;
$$;

-- ---------------------------------------------------------------------------
-- 3. RPCs
-- ---------------------------------------------------------------------------
-- Abre o caixa no aparelho pareado: sessão + movimento OPENING na mesma transação.
CREATE FUNCTION public.pdv_open_cash_session(p_device_token text, p_opening_float numeric, p_register uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.pdv_devices; v_uid uuid := auth.uid(); v_reg uuid; v_float numeric(12,2); v_id uuid; v_other record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED: entre com seu usuário para abrir o caixa.' USING ERRCODE = '28000'; END IF;
  d := public._pdv_device_by_token(p_device_token);
  IF d.id IS NULL OR d.kind <> 'POS' THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT public._pdv_v2_enabled(d.tenant_id) THEN
    RAISE EXCEPTION 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.' USING ERRCODE = '55000';
  END IF;
  IF NOT public._store_user_permission(v_uid, d.tenant_id, 'manage_cashier')
     OR EXISTS (SELECT 1 FROM public.staff_profiles sp WHERE sp.tenant_id = d.tenant_id AND sp.user_id = v_uid AND NOT sp.active) THEN
    RAISE EXCEPTION 'FORBIDDEN: seu usuário não pode abrir caixa nesta loja.' USING ERRCODE = '42501';
  END IF;
  IF d.register_id IS NOT NULL AND p_register IS NOT NULL AND p_register <> d.register_id THEN
    RAISE EXCEPTION 'REGISTER_MISMATCH: este aparelho está ligado a outro caixa.' USING ERRCODE = '22023';
  END IF;
  v_reg := COALESCE(d.register_id, p_register);
  IF v_reg IS NULL THEN RAISE EXCEPTION 'REGISTER_REQUIRED: escolha o caixa.' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pdv_registers r WHERE r.id = v_reg AND r.tenant_id = d.tenant_id AND r.active) THEN
    RAISE EXCEPTION 'NOT_FOUND: caixa não encontrado ou desativado.' USING ERRCODE = 'P0002';
  END IF;
  IF p_opening_float IS NULL OR p_opening_float < 0 OR p_opening_float > 100000 OR p_opening_float <> round(p_opening_float, 2) THEN
    RAISE EXCEPTION 'INVALID_INPUT: fundo de troco entre R$ 0,00 e R$ 100.000,00.' USING ERRCODE = '22023';
  END IF;
  v_float := p_opening_float;
  -- Mensagens claras antes da garantia final (índices únicos parciais, que também cobrem a corrida).
  SELECT s.id, r.number, r.name INTO v_other FROM public.pdv_cash_sessions s JOIN public.pdv_registers r ON r.id = s.register_id
  WHERE s.tenant_id = d.tenant_id AND s.operator_id = v_uid AND s.status = 'OPEN';
  IF v_other.id IS NOT NULL THEN
    RAISE EXCEPTION 'CASH_SESSION_ALREADY_OPEN: você já tem o caixa % (%) aberto. Feche-o antes de abrir outro.', v_other.number, v_other.name USING ERRCODE = 'P0409';
  END IF;
  SELECT s.id, s.operator_id INTO v_other FROM public.pdv_cash_sessions s WHERE s.register_id = v_reg AND s.status = 'OPEN';
  IF v_other.id IS NOT NULL THEN
    RAISE EXCEPTION 'REGISTER_BUSY: este caixa já está aberto por %.', public._pdv_operator_name(d.tenant_id, v_other.operator_id) USING ERRCODE = 'P0409';
  END IF;
  BEGIN
    INSERT INTO public.pdv_cash_sessions(tenant_id, register_id, device_id, operator_id, opening_float)
    VALUES (d.tenant_id, v_reg, d.id, v_uid, v_float) RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'CASH_SESSION_ALREADY_OPEN: já existe um caixa aberto para você ou para este caixa.' USING ERRCODE = 'P0409';
  END;
  INSERT INTO public.pdv_cash_movements(tenant_id, session_id, kind, method, amount, reason, created_by)
  VALUES (d.tenant_id, v_id, 'OPENING', 'CASH', v_float, 'Fundo de troco', v_uid);
  UPDATE public.pdv_devices SET last_seen_at = now() WHERE id = d.id;
  RETURN public._pdv_cash_session_json(v_id);
END $$;

-- Sessão aberta do operador logado nesta loja (pelo aparelho) e, se o caixa do aparelho estiver ocupado por
-- outra pessoa, só o nome dela. Aparelho sem caixa fixo recebe a lista de caixas ativos (ocupado sim/não).
-- Nunca devolve valores de outros caixas.
CREATE FUNCTION public.pdv_my_cash_session(p_device_token text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.pdv_devices; v_uid uuid := auth.uid(); v_id uuid; v_busy uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED: entre com seu usuário.' USING ERRCODE = '28000'; END IF;
  d := public._pdv_device_by_token(p_device_token);
  IF d.id IS NULL OR d.kind <> 'POS' THEN
    RAISE EXCEPTION 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tenant_users tu WHERE tu.user_id = v_uid AND tu.tenant_id = d.tenant_id AND tu.status = 'ACTIVE') THEN
    RAISE EXCEPTION 'FORBIDDEN: seu usuário não faz parte desta loja.' USING ERRCODE = '42501';
  END IF;
  SELECT s.id INTO v_id FROM public.pdv_cash_sessions s WHERE s.tenant_id = d.tenant_id AND s.operator_id = v_uid AND s.status = 'OPEN';
  IF d.register_id IS NOT NULL THEN
    SELECT s.operator_id INTO v_busy FROM public.pdv_cash_sessions s WHERE s.register_id = d.register_id AND s.status = 'OPEN' AND s.operator_id <> v_uid;
  END IF;
  RETURN jsonb_build_object(
    'session', CASE WHEN v_id IS NULL THEN NULL ELSE public._pdv_cash_session_json(v_id) END,
    'can_open', public._store_user_permission(v_uid, d.tenant_id, 'manage_cashier'),
    'register_busy_by', CASE WHEN v_busy IS NULL THEN NULL ELSE public._pdv_operator_name(d.tenant_id, v_busy) END,
    -- Aparelho sem caixa fixo: caixas ativos para escolher (só número, nome e se está ocupado).
    'registers', CASE WHEN d.register_id IS NOT NULL THEN NULL ELSE COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', r.id, 'number', r.number, 'name', r.name,
        'busy', EXISTS (SELECT 1 FROM public.pdv_cash_sessions s WHERE s.register_id = r.id AND s.status = 'OPEN')) ORDER BY r.number)
      FROM public.pdv_registers r WHERE r.tenant_id = d.tenant_id AND r.active), '[]'::jsonb) END);
END $$;

-- Painel (dono/gerente): sessões da loja.
CREATE FUNCTION public.pdv_list_cash_sessions(p_tenant uuid, p_status text DEFAULT 'OPEN', p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT public._pdv_is_manager(p_tenant) THEN
    RAISE EXCEPTION 'FORBIDDEN: somente o dono ou o gerente vê os caixas da loja.' USING ERRCODE = '42501';
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('OPEN','CLOSED','RECONCILED') THEN
    RAISE EXCEPTION 'INVALID_INPUT: situação inválida.' USING ERRCODE = '22023';
  END IF;
  RETURN COALESCE((SELECT jsonb_agg(public._pdv_cash_session_json(x.id) ORDER BY x.opened_at DESC)
    FROM (SELECT s.id, s.opened_at FROM public.pdv_cash_sessions s
          WHERE s.tenant_id = p_tenant AND (p_status IS NULL OR s.status = p_status)
          ORDER BY s.opened_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)) x), '[]'::jsonb);
END $$;

-- ---------------------------------------------------------------------------
-- 4. Permissões de execução
-- ---------------------------------------------------------------------------
DO $grants$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public._pdv_cash_movements_immutable()', 'public._pdv_can_view_cash(uuid,uuid)',
    'public._pdv_operator_name(uuid,uuid)', 'public._pdv_cash_session_json(uuid)',
    'public.pdv_open_cash_session(text,numeric,uuid)', 'public.pdv_my_cash_session(text)',
    'public.pdv_list_cash_sessions(uuid,text,integer)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
  END LOOP;
  -- _pdv_can_view_cash é usada pela política de RLS (roda com o papel de quem consulta): só devolve booleano.
  FOREACH f IN ARRAY ARRAY['public._pdv_can_view_cash(uuid,uuid)', 'public.pdv_open_cash_session(text,numeric,uuid)',
    'public.pdv_my_cash_session(text)', 'public.pdv_list_cash_sessions(uuid,text,integer)'] LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END
$grants$;

NOTIFY pgrst, 'reload schema';
COMMIT;
