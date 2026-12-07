-- Ferramenta "Nota fiscal" — notas (NFC-e) ligadas ao pedido, fila de reenvio e estado do caixa. Aditiva e idempotente.
-- Rollback: supabase/rollback/20261207091800_nota_fiscal_documents_down.sql
-- A venda é gravada antes de qualquer chamada à Focus/Sefaz: se o emissor cair, a nota fica na fila (queued)
-- e a Edge Function `fiscal-nfce` tenta de novo com a MESMA referência (sem duplicar nota).
BEGIN;
CREATE TABLE IF NOT EXISTS public.order_fiscal_documents (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
 order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
 kind text NOT NULL DEFAULT 'sale' CHECK (kind IN ('sale','test')),
 environment text NOT NULL CHECK (environment IN ('homologacao','producao')),
 ref text NOT NULL UNIQUE CHECK (ref ~ '^[A-Za-z0-9_-]{6,60}$'),
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','authorized','rejected','queued','cancelled','error')),
 cpf text CHECK (cpf ~ '^[0-9]{11}$'),
 total numeric(12,2) CHECK (total >= 0),
 contingency boolean NOT NULL DEFAULT false,
 contingency_settled boolean,
 status_sefaz text CHECK (char_length(status_sefaz) <= 10),
 mensagem_sefaz text CHECK (char_length(mensagem_sefaz) <= 600),
 friendly_message text CHECK (char_length(friendly_message) <= 400),
 chave text CHECK (chave ~ '^(NFe)?[0-9]{44}$'),
 numero text CHECK (char_length(numero) <= 12),
 serie text CHECK (char_length(serie) <= 4),
 xml_url text CHECK (xml_url ~ '^https://'),
 danfe_url text CHECK (danfe_url ~ '^https://'),
 qrcode_url text CHECK (char_length(qrcode_url) <= 1000),
 consulta_url text CHECK (char_length(consulta_url) <= 300),
 cancel_xml_url text CHECK (cancel_xml_url ~ '^https://'),
 cancel_reason text CHECK (char_length(cancel_reason) BETWEEN 15 AND 255),
 attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
 next_attempt_at timestamptz,
 last_error_code text CHECK (char_length(last_error_code) <= 60),
 lease_until timestamptz,
 authorized_at timestamptz,
 cancelled_at timestamptz,
 created_by uuid,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
-- Nunca duas notas válidas (ou em andamento) para o mesmo pedido.
CREATE UNIQUE INDEX IF NOT EXISTS order_fiscal_documents_one_active
 ON public.order_fiscal_documents(order_id) WHERE order_id IS NOT NULL AND status IN ('pending','processing','authorized','queued');
CREATE INDEX IF NOT EXISTS order_fiscal_documents_queue
 ON public.order_fiscal_documents(next_attempt_at) WHERE status = 'queued';
CREATE INDEX IF NOT EXISTS order_fiscal_documents_tenant ON public.order_fiscal_documents(tenant_id, created_at DESC);
ALTER TABLE public.order_fiscal_documents ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS order_fiscal_documents_staff ON public.order_fiscal_documents;
CREATE POLICY order_fiscal_documents_staff ON public.order_fiscal_documents FOR SELECT TO authenticated
 USING (public._fiscal_role(tenant_id) IN ('OWNER','MANAGER','CASHIER'));
REVOKE ALL ON public.order_fiscal_documents FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.order_fiscal_documents TO authenticated;
GRANT ALL ON public.order_fiscal_documents TO service_role;

-- Estado mínimo para o caixa (CASHIER não lê a configuração completa).
CREATE OR REPLACE FUNCTION public.get_fiscal_pos_state(p_tenant uuid) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text; s public.tenant_fiscal_settings; v_module boolean;
BEGIN
 v_role := public._fiscal_role(p_tenant);
 IF auth.uid() IS NULL OR v_role IS NULL OR v_role NOT IN ('OWNER','MANAGER','CASHIER') THEN
  RAISE EXCEPTION 'FISCAL_FORBIDDEN' USING ERRCODE = '42501';
 END IF;
 SELECT EXISTS (SELECT 1 FROM public.tenant_modules m WHERE m.tenant_id = p_tenant AND m.module_key = 'nota_fiscal' AND m.enabled) INTO v_module;
 SELECT * INTO s FROM public.tenant_fiscal_settings WHERE tenant_id = p_tenant;
 RETURN jsonb_build_object(
  'module_enabled', v_module,
  'live', v_module AND COALESCE(s.live_enabled, false),
  'environment', COALESCE(s.environment, 'homologacao'),
  'ask_cpf', COALESCE(s.ask_cpf, 'always'),
  'auto_emit', COALESCE(s.auto_emit, true),
  'queued', (SELECT count(*) FROM public.order_fiscal_documents d WHERE d.tenant_id = p_tenant AND d.status = 'queued'));
END $$;
REVOKE ALL ON FUNCTION public.get_fiscal_pos_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_fiscal_pos_state(uuid) TO authenticated;

-- Quem pode emitir/cancelar no caixa (a Edge Function chama com o JWT do usuário).
CREATE OR REPLACE FUNCTION public.fiscal_caller_role(p_tenant uuid) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$ SELECT public._fiscal_role(p_tenant) $$;
REVOKE ALL ON FUNCTION public.fiscal_caller_role(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiscal_caller_role(uuid) TO authenticated;

-- Fila: reserva atômica de notas para reenvio (evita dois workers na mesma nota).
CREATE OR REPLACE FUNCTION public.fiscal_claim_queue(p_tenant uuid, p_limit integer DEFAULT 10)
RETURNS SETOF public.order_fiscal_documents LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
 UPDATE public.order_fiscal_documents d SET lease_until = now() + interval '2 minutes', updated_at = now()
 WHERE d.id IN (
  SELECT q.id FROM public.order_fiscal_documents q
  WHERE q.status = 'queued' AND (p_tenant IS NULL OR q.tenant_id = p_tenant)
    AND COALESCE(q.next_attempt_at, now()) <= now() AND COALESCE(q.lease_until, now() - interval '1 second') < now()
  ORDER BY q.next_attempt_at NULLS FIRST LIMIT LEAST(GREATEST(p_limit, 1), 50)
  FOR UPDATE SKIP LOCKED)
 RETURNING d.*
$$;
REVOKE ALL ON FUNCTION public.fiscal_claim_queue(uuid,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fiscal_claim_queue(uuid,integer) TO service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;
