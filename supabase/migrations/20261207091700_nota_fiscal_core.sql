-- Ferramenta "Nota fiscal" (NFC-e) — núcleo. Aditiva e idempotente.
-- Rollback: supabase/rollback/20261207091700_nota_fiscal_core_down.sql
-- Modelo (decisão do David, 06/12/2026): a NFC-e é opcional por loja. A loja contrata e paga a PRÓPRIA conta
-- no emissor (Focus NFe) e conecta aqui só os tokens. Certificado A1 e CSC ficam cadastrados no painel da Focus,
-- nunca no nosso banco. Tokens: AES-256-GCM na Edge Function `fiscal-nfce`; aqui fica só o texto cifrado.
BEGIN;
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

-- 1) Chave da ferramenta no mecanismo de módulos existente (une com qualquer chave já presente).
DO $nf_key$ DECLARE v_def text; v_keys text[];
BEGIN
 SELECT pg_get_constraintdef(c.oid) INTO v_def FROM pg_constraint c
  WHERE c.conname = 'tenant_modules_module_key_check' AND c.conrelid = 'public.tenant_modules'::regclass;
 IF v_def IS NOT NULL AND position('''nota_fiscal''' in v_def) = 0 THEN
  SELECT array_agg(DISTINCT m[1] ORDER BY m[1]) INTO v_keys FROM regexp_matches(v_def, '''([a-z_]+)''', 'g') AS m;
  v_keys := v_keys || ARRAY['nota_fiscal'];
  ALTER TABLE public.tenant_modules DROP CONSTRAINT tenant_modules_module_key_check;
  -- ARRAY['a','b'] (e não '{a,b}') para que a definição continue legível por outras migrations.
  EXECUTE format('ALTER TABLE public.tenant_modules ADD CONSTRAINT tenant_modules_module_key_check CHECK (module_key = ANY (ARRAY[%s]::text[]))',
   (SELECT string_agg(quote_literal(k), ',' ORDER BY k) FROM unnest(v_keys) AS k));
 END IF;
END $nf_key$;

CREATE TABLE IF NOT EXISTS public._nota_fiscal_20261207_restore (signature text PRIMARY KEY, definition text NOT NULL);
REVOKE ALL ON public._nota_fiscal_20261207_restore FROM PUBLIC, anon, authenticated;
DO $nf_rpc$ DECLARE d text;
BEGIN
 IF to_regprocedure('public.set_tenant_module(uuid,text,boolean,jsonb)') IS NULL THEN RETURN; END IF;
 SELECT pg_get_functiondef('public.set_tenant_module(uuid,text,boolean,jsonb)'::regprocedure) INTO d;
 IF position('''nota_fiscal''' in d) > 0 THEN RETURN; END IF;
 IF position('''store_presentation''' in d) = 0 THEN
  RAISE NOTICE 'nota_fiscal: set_tenant_module sem whitelist conhecida; mantida como está.';
  RETURN;
 END IF;
 INSERT INTO public._nota_fiscal_20261207_restore VALUES ('set_tenant_module(uuid,text,boolean,jsonb)', d)
  ON CONFLICT (signature) DO NOTHING;
 d := regexp_replace(d, '''store_presentation''', '''store_presentation'', ''nota_fiscal''');
 EXECUTE d;
END $nf_rpc$;
DO $g$ BEGIN
 IF to_regprocedure('public.set_tenant_module(uuid,text,boolean,jsonb)') IS NOT NULL THEN
  REVOKE ALL ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.set_tenant_module(uuid,text,boolean,jsonb) TO authenticated;
 END IF;
END $g$;

-- 2) Papel do usuário na loja (somente ACTIVE).
CREATE OR REPLACE FUNCTION public._fiscal_role(p_tenant uuid) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT tu.role_id::text FROM public.tenant_users tu
 WHERE tu.tenant_id = p_tenant AND tu.user_id = auth.uid() AND tu.status = 'ACTIVE'
 ORDER BY CASE tu.role_id WHEN 'OWNER' THEN 0 WHEN 'MANAGER' THEN 1 ELSE 2 END LIMIT 1
$$;
REVOKE ALL ON FUNCTION public._fiscal_role(uuid) FROM PUBLIC, anon;
-- Usada nas políticas RLS; só revela o papel do próprio usuário.
GRANT EXECUTE ON FUNCTION public._fiscal_role(uuid) TO authenticated, service_role;

-- 3) Passo a passo e configuração fiscal da loja (sem segredos).
CREATE TABLE IF NOT EXISTS public.tenant_fiscal_settings (
 tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
 needs_invoice text CHECK (needs_invoice IN ('yes','no','unsure')),
 business_kind text CHECK (business_kind IN ('mei','simples','normal')),
 legal_notice_accepted_at timestamptz,
 legal_notice_accepted_by uuid,
 cnpj text CHECK (cnpj ~ '^[0-9]{14}$'),
 razao_social text CHECK (char_length(razao_social) <= 120),
 inscricao_estadual text CHECK (inscricao_estadual ~ '^[0-9]{2,14}$'),
 uf text NOT NULL DEFAULT 'SP' CHECK (uf ~ '^[A-Z]{2}$'),
 regime_tributario smallint CHECK (regime_tributario BETWEEN 1 AND 4),
 certificate_in_focus boolean NOT NULL DEFAULT false,
 certificate_valid_until date,
 sefaz_nfce_enabled boolean NOT NULL DEFAULT false,
 csc_in_focus boolean NOT NULL DEFAULT false,
 contingency_in_focus boolean NOT NULL DEFAULT false,
 focus_homolog_connected_at timestamptz,
 focus_homolog_hint text CHECK (focus_homolog_hint ~ '^[A-Za-z0-9]{0,4}$'),
 focus_prod_connected_at timestamptz,
 focus_prod_hint text CHECK (focus_prod_hint ~ '^[A-Za-z0-9]{0,4}$'),
 test_invoice_ok_at timestamptz,
 environment text NOT NULL DEFAULT 'homologacao' CHECK (environment IN ('homologacao','producao')),
 live_enabled boolean NOT NULL DEFAULT false,
 live_enabled_at timestamptz,
 ask_cpf text NOT NULL DEFAULT 'always' CHECK (ask_cpf IN ('always','on_request')),
 auto_emit boolean NOT NULL DEFAULT true,
 current_step smallint NOT NULL DEFAULT 1 CHECK (current_step BETWEEN 1 AND 7),
 updated_at timestamptz NOT NULL DEFAULT now(),
 updated_by uuid,
 CHECK (NOT live_enabled OR test_invoice_ok_at IS NOT NULL),
 CHECK (environment <> 'producao' OR focus_prod_connected_at IS NOT NULL)
);
ALTER TABLE public.tenant_fiscal_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fiscal_settings_staff ON public.tenant_fiscal_settings;
CREATE POLICY fiscal_settings_staff ON public.tenant_fiscal_settings FOR SELECT TO authenticated
 USING (public._fiscal_role(tenant_id) IN ('OWNER','MANAGER'));
REVOKE ALL ON public.tenant_fiscal_settings FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.tenant_fiscal_settings TO authenticated;
GRANT ALL ON public.tenant_fiscal_settings TO service_role;

-- 4) Tokens da Focus (homologação/produção) — texto cifrado; nem o service_role lê a tabela direto.
CREATE TABLE IF NOT EXISTS private.tenant_fiscal_credentials (
 tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
 environment text NOT NULL CHECK (environment IN ('homologacao','producao')),
 ciphertext text NOT NULL CHECK (char_length(ciphertext) BETWEEN 20 AND 4000),
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY (tenant_id, environment)
);
ALTER TABLE private.tenant_fiscal_credentials ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tenant_fiscal_credentials FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.fiscal_put_credential(p_tenant uuid, p_env text, p_ciphertext text, p_hint text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 IF p_env NOT IN ('homologacao','producao') THEN RAISE EXCEPTION 'FISCAL_INVALID_ENV'; END IF;
 INSERT INTO private.tenant_fiscal_credentials(tenant_id, environment, ciphertext, updated_at)
 VALUES (p_tenant, p_env, p_ciphertext, now())
 ON CONFLICT (tenant_id, environment) DO UPDATE SET ciphertext = EXCLUDED.ciphertext, updated_at = now();
 INSERT INTO public.tenant_fiscal_settings(tenant_id) VALUES (p_tenant) ON CONFLICT (tenant_id) DO NOTHING;
 IF p_env = 'homologacao' THEN
  UPDATE public.tenant_fiscal_settings SET focus_homolog_connected_at = now(), focus_homolog_hint = p_hint, updated_at = now() WHERE tenant_id = p_tenant;
 ELSE
  UPDATE public.tenant_fiscal_settings SET focus_prod_connected_at = now(), focus_prod_hint = p_hint, updated_at = now() WHERE tenant_id = p_tenant;
 END IF;
END $$;
CREATE OR REPLACE FUNCTION public.fiscal_get_credential(p_tenant uuid, p_env text) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT c.ciphertext FROM private.tenant_fiscal_credentials c WHERE c.tenant_id = p_tenant AND c.environment = p_env
$$;
CREATE OR REPLACE FUNCTION public.fiscal_delete_credential(p_tenant uuid, p_env text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 DELETE FROM private.tenant_fiscal_credentials WHERE tenant_id = p_tenant AND environment = p_env;
 IF p_env = 'homologacao' THEN
  UPDATE public.tenant_fiscal_settings SET focus_homolog_connected_at = NULL, focus_homolog_hint = NULL, updated_at = now() WHERE tenant_id = p_tenant;
 ELSE
  -- Sem token de produção a loja volta para homologação e o caixa para de emitir notas reais.
  UPDATE public.tenant_fiscal_settings SET focus_prod_connected_at = NULL, focus_prod_hint = NULL,
   environment = 'homologacao', live_enabled = false, updated_at = now() WHERE tenant_id = p_tenant;
 END IF;
END $$;
-- Chave de cifra: preferir o segredo FISCAL_CREDENTIALS_KEY da Edge Function. Alternativa: segredo
-- 'fiscal_credentials_key' no Supabase Vault (cifrado em repouso), lido somente pelo service_role.
CREATE OR REPLACE FUNCTION public.fiscal_vault_key() RETURNS text
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v text;
BEGIN
 IF to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN NULL; END IF;
 EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1 LIMIT 1' INTO v USING 'fiscal_credentials_key';
 RETURN v;
END $$;
REVOKE ALL ON FUNCTION public.fiscal_put_credential(uuid,text,text,text), public.fiscal_get_credential(uuid,text),
 public.fiscal_delete_credential(uuid,text), public.fiscal_vault_key() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fiscal_put_credential(uuid,text,text,text), public.fiscal_get_credential(uuid,text),
 public.fiscal_delete_credential(uuid,text), public.fiscal_vault_key() TO service_role;

-- 5) Salvar o passo a passo (só o dono). Campos controlados pelo servidor não entram aqui.
CREATE OR REPLACE FUNCTION public.save_fiscal_settings(p_tenant uuid, p_patch jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_row public.tenant_fiscal_settings; v_bad text;
BEGIN
 IF auth.uid() IS NULL OR public._fiscal_role(p_tenant) IS DISTINCT FROM 'OWNER' THEN
  RAISE EXCEPTION 'FISCAL_OWNER_REQUIRED: Somente o dono da loja configura a nota fiscal.' USING ERRCODE = '42501';
 END IF;
 IF p_patch IS NULL OR jsonb_typeof(p_patch) <> 'object' THEN RAISE EXCEPTION 'FISCAL_INVALID_INPUT'; END IF;
 SELECT k INTO v_bad FROM jsonb_object_keys(p_patch) AS k WHERE k NOT IN (
  'needs_invoice','business_kind','accept_legal_notice','cnpj','razao_social','inscricao_estadual','uf','regime_tributario',
  'certificate_in_focus','certificate_valid_until','sefaz_nfce_enabled','csc_in_focus','contingency_in_focus',
  'environment','live_enabled','ask_cpf','auto_emit','current_step') LIMIT 1;
 IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'FISCAL_INVALID_FIELD: %', v_bad; END IF;
 INSERT INTO public.tenant_fiscal_settings(tenant_id) VALUES (p_tenant) ON CONFLICT (tenant_id) DO NOTHING;
 SELECT * INTO v_row FROM public.tenant_fiscal_settings WHERE tenant_id = p_tenant FOR UPDATE;
 IF p_patch->>'needs_invoice' = 'yes' AND v_row.legal_notice_accepted_at IS NULL AND COALESCE((p_patch->>'accept_legal_notice')::boolean, false) IS NOT TRUE THEN
  RAISE EXCEPTION 'FISCAL_LEGAL_NOTICE_REQUIRED: Leia e confirme o aviso antes de continuar.';
 END IF;
 IF (p_patch->>'live_enabled')::boolean IS TRUE AND v_row.test_invoice_ok_at IS NULL THEN
  RAISE EXCEPTION 'FISCAL_TEST_REQUIRED: Emita a nota de teste antes de ligar no caixa.';
 END IF;
 IF p_patch->>'environment' = 'producao' AND v_row.focus_prod_connected_at IS NULL THEN
  RAISE EXCEPTION 'FISCAL_PROD_TOKEN_REQUIRED: Conecte o token de produção da Focus NFe.';
 END IF;
 UPDATE public.tenant_fiscal_settings s SET
  needs_invoice = CASE WHEN p_patch ? 'needs_invoice' THEN NULLIF(p_patch->>'needs_invoice','') ELSE s.needs_invoice END,
  business_kind = CASE WHEN p_patch ? 'business_kind' THEN NULLIF(p_patch->>'business_kind','') ELSE s.business_kind END,
  legal_notice_accepted_at = CASE WHEN s.legal_notice_accepted_at IS NULL AND (p_patch->>'accept_legal_notice')::boolean IS TRUE THEN now() ELSE s.legal_notice_accepted_at END,
  legal_notice_accepted_by = CASE WHEN s.legal_notice_accepted_at IS NULL AND (p_patch->>'accept_legal_notice')::boolean IS TRUE THEN auth.uid() ELSE s.legal_notice_accepted_by END,
  cnpj = CASE WHEN p_patch ? 'cnpj' THEN NULLIF(regexp_replace(COALESCE(p_patch->>'cnpj',''), '[^0-9]', '', 'g'), '') ELSE s.cnpj END,
  razao_social = CASE WHEN p_patch ? 'razao_social' THEN NULLIF(btrim(p_patch->>'razao_social'),'') ELSE s.razao_social END,
  inscricao_estadual = CASE WHEN p_patch ? 'inscricao_estadual' THEN NULLIF(regexp_replace(COALESCE(p_patch->>'inscricao_estadual',''), '[^0-9]', '', 'g'), '') ELSE s.inscricao_estadual END,
  uf = CASE WHEN p_patch ? 'uf' THEN upper(p_patch->>'uf') ELSE s.uf END,
  regime_tributario = CASE WHEN p_patch ? 'regime_tributario' THEN (p_patch->>'regime_tributario')::smallint ELSE s.regime_tributario END,
  certificate_in_focus = COALESCE((p_patch->>'certificate_in_focus')::boolean, s.certificate_in_focus),
  certificate_valid_until = CASE WHEN p_patch ? 'certificate_valid_until' THEN (NULLIF(p_patch->>'certificate_valid_until',''))::date ELSE s.certificate_valid_until END,
  sefaz_nfce_enabled = COALESCE((p_patch->>'sefaz_nfce_enabled')::boolean, s.sefaz_nfce_enabled),
  csc_in_focus = COALESCE((p_patch->>'csc_in_focus')::boolean, s.csc_in_focus),
  contingency_in_focus = COALESCE((p_patch->>'contingency_in_focus')::boolean, s.contingency_in_focus),
  environment = COALESCE(p_patch->>'environment', s.environment),
  live_enabled = COALESCE((p_patch->>'live_enabled')::boolean, s.live_enabled),
  live_enabled_at = CASE WHEN (p_patch->>'live_enabled')::boolean IS TRUE AND NOT s.live_enabled THEN now()
                         WHEN (p_patch->>'live_enabled')::boolean IS FALSE THEN NULL ELSE s.live_enabled_at END,
  ask_cpf = COALESCE(p_patch->>'ask_cpf', s.ask_cpf),
  auto_emit = COALESCE((p_patch->>'auto_emit')::boolean, s.auto_emit),
  current_step = COALESCE((p_patch->>'current_step')::smallint, s.current_step),
  updated_at = now(), updated_by = auth.uid()
 WHERE s.tenant_id = p_tenant RETURNING * INTO v_row;
 RETURN to_jsonb(v_row);
END $$;
REVOKE ALL ON FUNCTION public.save_fiscal_settings(uuid,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_fiscal_settings(uuid,jsonb) TO authenticated;

-- 6) Dados fiscais por produto e modelos por categoria.
CREATE TABLE IF NOT EXISTS public.product_fiscal_data (
 product_id uuid PRIMARY KEY REFERENCES public.products(id) ON DELETE CASCADE,
 tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
 ncm text CHECK (ncm ~ '^[0-9]{8}$'),
 cest text CHECK (cest ~ '^[0-9]{7}$'),
 cfop text CHECK (cfop ~ '^[0-9]{4}$'),
 icms_cst text CHECK (icms_cst ~ '^[0-9]{2,3}$'),
 origem smallint CHECK (origem BETWEEN 0 AND 8),
 unidade text CHECK (unidade ~ '^[A-Z0-9]{1,6}$'),
 aliquota_icms numeric(5,2) CHECK (aliquota_icms BETWEEN 0 AND 100),
 pis_cst text CHECK (pis_cst ~ '^[0-9]{2}$'),
 aliquota_pis numeric(5,2) CHECK (aliquota_pis BETWEEN 0 AND 100),
 cofins_cst text CHECK (cofins_cst ~ '^[0-9]{2}$'),
 aliquota_cofins numeric(5,2) CHECK (aliquota_cofins BETWEEN 0 AND 100),
 template_key text CHECK (char_length(template_key) <= 40),
 updated_at timestamptz NOT NULL DEFAULT now(),
 updated_by uuid
);
CREATE INDEX IF NOT EXISTS product_fiscal_data_tenant ON public.product_fiscal_data(tenant_id);
ALTER TABLE public.product_fiscal_data ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS product_fiscal_staff ON public.product_fiscal_data;
CREATE POLICY product_fiscal_staff ON public.product_fiscal_data FOR SELECT TO authenticated
 USING (public._fiscal_role(tenant_id) IN ('OWNER','MANAGER'));
REVOKE ALL ON public.product_fiscal_data FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.product_fiscal_data TO authenticated;
GRANT ALL ON public.product_fiscal_data TO service_role;

CREATE TABLE IF NOT EXISTS public.category_fiscal_defaults (
 category_id uuid PRIMARY KEY REFERENCES public.categories(id) ON DELETE CASCADE,
 tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
 template_key text CHECK (char_length(template_key) <= 40),
 values jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(values) = 'object'),
 updated_at timestamptz NOT NULL DEFAULT now(),
 updated_by uuid
);
ALTER TABLE public.category_fiscal_defaults ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS category_fiscal_staff ON public.category_fiscal_defaults;
CREATE POLICY category_fiscal_staff ON public.category_fiscal_defaults FOR SELECT TO authenticated
 USING (public._fiscal_role(tenant_id) IN ('OWNER','MANAGER'));
REVOKE ALL ON public.category_fiscal_defaults FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.category_fiscal_defaults TO authenticated;
GRANT ALL ON public.category_fiscal_defaults TO service_role;

-- Uma linha de dados fiscais a partir de JSON (campos vazios viram NULL; formato validado pelos CHECKs).
CREATE OR REPLACE FUNCTION public._fiscal_text(p jsonb, k text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
 SELECT NULLIF(regexp_replace(COALESCE(p->>k, ''), '[\s.\-]', '', 'g'), '')
$$;
CREATE OR REPLACE FUNCTION public._fiscal_num(p jsonb, k text) RETURNS numeric LANGUAGE sql IMMUTABLE AS $$
 SELECT NULLIF(replace(COALESCE(p->>k, ''), ',', '.'), '')::numeric
$$;
REVOKE ALL ON FUNCTION public._fiscal_text(jsonb,text), public._fiscal_num(jsonb,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.save_product_fiscal(p_tenant uuid, p_rows jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r jsonb; v_count int := 0; v_pid uuid;
BEGIN
 IF auth.uid() IS NULL OR public._fiscal_role(p_tenant) NOT IN ('OWNER','MANAGER') THEN
  RAISE EXCEPTION 'FISCAL_FORBIDDEN: Sem permissão para editar dados fiscais.' USING ERRCODE = '42501';
 END IF;
 IF jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) > 500 THEN RAISE EXCEPTION 'FISCAL_INVALID_INPUT'; END IF;
 FOR r IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
  v_pid := (r->>'product_id')::uuid;
  IF NOT EXISTS (SELECT 1 FROM public.products p WHERE p.id = v_pid AND p.tenant_id = p_tenant) THEN
   RAISE EXCEPTION 'FISCAL_PRODUCT_NOT_FOUND';
  END IF;
  INSERT INTO public.product_fiscal_data AS f (product_id, tenant_id, ncm, cest, cfop, icms_cst, origem, unidade,
   aliquota_icms, pis_cst, aliquota_pis, cofins_cst, aliquota_cofins, template_key, updated_at, updated_by)
  VALUES (v_pid, p_tenant, public._fiscal_text(r,'ncm'), public._fiscal_text(r,'cest'), public._fiscal_text(r,'cfop'),
   public._fiscal_text(r,'icms_cst'), (public._fiscal_text(r,'origem'))::smallint, upper(public._fiscal_text(r,'unidade')),
   public._fiscal_num(r,'aliquota_icms'), public._fiscal_text(r,'pis_cst'), public._fiscal_num(r,'aliquota_pis'),
   public._fiscal_text(r,'cofins_cst'), public._fiscal_num(r,'aliquota_cofins'), NULLIF(r->>'template_key',''), now(), auth.uid())
  ON CONFLICT (product_id) DO UPDATE SET ncm = EXCLUDED.ncm, cest = EXCLUDED.cest, cfop = EXCLUDED.cfop,
   icms_cst = EXCLUDED.icms_cst, origem = EXCLUDED.origem, unidade = EXCLUDED.unidade, aliquota_icms = EXCLUDED.aliquota_icms,
   pis_cst = EXCLUDED.pis_cst, aliquota_pis = EXCLUDED.aliquota_pis, cofins_cst = EXCLUDED.cofins_cst,
   aliquota_cofins = EXCLUDED.aliquota_cofins, template_key = EXCLUDED.template_key, updated_at = now(), updated_by = auth.uid()
  WHERE f.tenant_id = p_tenant;
  v_count := v_count + 1;
 END LOOP;
 RETURN v_count;
END $$;
REVOKE ALL ON FUNCTION public.save_product_fiscal(uuid,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_product_fiscal(uuid,jsonb) TO authenticated;

-- Aplica um modelo a uma categoria inteira. Sem p_overwrite, só preenche campos vazios.
CREATE OR REPLACE FUNCTION public.apply_fiscal_template(p_tenant uuid, p_category uuid, p_template_key text, p_values jsonb, p_overwrite boolean DEFAULT false)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_count int;
BEGIN
 IF auth.uid() IS NULL OR public._fiscal_role(p_tenant) NOT IN ('OWNER','MANAGER') THEN
  RAISE EXCEPTION 'FISCAL_FORBIDDEN: Sem permissão para editar dados fiscais.' USING ERRCODE = '42501';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.categories c WHERE c.id = p_category AND c.tenant_id = p_tenant) THEN
  RAISE EXCEPTION 'FISCAL_CATEGORY_NOT_FOUND';
 END IF;
 IF p_values IS NULL OR jsonb_typeof(p_values) <> 'object' THEN RAISE EXCEPTION 'FISCAL_INVALID_INPUT'; END IF;
 INSERT INTO public.category_fiscal_defaults(category_id, tenant_id, template_key, values, updated_at, updated_by)
 VALUES (p_category, p_tenant, NULLIF(p_template_key,''), p_values, now(), auth.uid())
 ON CONFLICT (category_id) DO UPDATE SET template_key = EXCLUDED.template_key, values = EXCLUDED.values, updated_at = now(), updated_by = auth.uid();

 INSERT INTO public.product_fiscal_data AS f (product_id, tenant_id, ncm, cest, cfop, icms_cst, origem, unidade,
   aliquota_icms, pis_cst, aliquota_pis, cofins_cst, aliquota_cofins, template_key, updated_at, updated_by)
 SELECT p.id, p_tenant, public._fiscal_text(p_values,'ncm'), public._fiscal_text(p_values,'cest'), public._fiscal_text(p_values,'cfop'),
   public._fiscal_text(p_values,'icms_cst'), (public._fiscal_text(p_values,'origem'))::smallint, upper(public._fiscal_text(p_values,'unidade')),
   public._fiscal_num(p_values,'aliquota_icms'), public._fiscal_text(p_values,'pis_cst'), public._fiscal_num(p_values,'aliquota_pis'),
   public._fiscal_text(p_values,'cofins_cst'), public._fiscal_num(p_values,'aliquota_cofins'), NULLIF(p_template_key,''), now(), auth.uid()
 FROM public.products p WHERE p.tenant_id = p_tenant AND p.category_id = p_category
 ON CONFLICT (product_id) DO UPDATE SET
   ncm = CASE WHEN p_overwrite OR f.ncm IS NULL THEN COALESCE(EXCLUDED.ncm, f.ncm) ELSE f.ncm END,
   cest = CASE WHEN p_overwrite OR f.cest IS NULL THEN COALESCE(EXCLUDED.cest, f.cest) ELSE f.cest END,
   cfop = CASE WHEN p_overwrite OR f.cfop IS NULL THEN COALESCE(EXCLUDED.cfop, f.cfop) ELSE f.cfop END,
   icms_cst = CASE WHEN p_overwrite OR f.icms_cst IS NULL THEN COALESCE(EXCLUDED.icms_cst, f.icms_cst) ELSE f.icms_cst END,
   origem = CASE WHEN p_overwrite OR f.origem IS NULL THEN COALESCE(EXCLUDED.origem, f.origem) ELSE f.origem END,
   unidade = CASE WHEN p_overwrite OR f.unidade IS NULL THEN COALESCE(EXCLUDED.unidade, f.unidade) ELSE f.unidade END,
   aliquota_icms = CASE WHEN p_overwrite OR f.aliquota_icms IS NULL THEN COALESCE(EXCLUDED.aliquota_icms, f.aliquota_icms) ELSE f.aliquota_icms END,
   pis_cst = CASE WHEN p_overwrite OR f.pis_cst IS NULL THEN COALESCE(EXCLUDED.pis_cst, f.pis_cst) ELSE f.pis_cst END,
   aliquota_pis = CASE WHEN p_overwrite OR f.aliquota_pis IS NULL THEN COALESCE(EXCLUDED.aliquota_pis, f.aliquota_pis) ELSE f.aliquota_pis END,
   cofins_cst = CASE WHEN p_overwrite OR f.cofins_cst IS NULL THEN COALESCE(EXCLUDED.cofins_cst, f.cofins_cst) ELSE f.cofins_cst END,
   aliquota_cofins = CASE WHEN p_overwrite OR f.aliquota_cofins IS NULL THEN COALESCE(EXCLUDED.aliquota_cofins, f.aliquota_cofins) ELSE f.aliquota_cofins END,
   template_key = COALESCE(EXCLUDED.template_key, f.template_key), updated_at = now(), updated_by = auth.uid()
 WHERE f.tenant_id = p_tenant;
 GET DIAGNOSTICS v_count = ROW_COUNT;
 RETURN v_count;
END $$;
REVOKE ALL ON FUNCTION public.apply_fiscal_template(uuid,uuid,text,jsonb,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apply_fiscal_template(uuid,uuid,text,jsonb,boolean) TO authenticated;

-- 7) "Convidar meu contador" — registro do convite (acesso restrito às telas fiscais ainda não liberado).
CREATE TABLE IF NOT EXISTS public.fiscal_accountant_invites (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
 email text NOT NULL CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND char_length(email) <= 254),
 name text CHECK (char_length(name) <= 80),
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','revoked')),
 created_by uuid,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS fiscal_accountant_invites_open ON public.fiscal_accountant_invites(tenant_id, lower(email)) WHERE status = 'pending';
ALTER TABLE public.fiscal_accountant_invites ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fiscal_invites_owner ON public.fiscal_accountant_invites;
CREATE POLICY fiscal_invites_owner ON public.fiscal_accountant_invites FOR SELECT TO authenticated
 USING (public._fiscal_role(tenant_id) = 'OWNER');
REVOKE ALL ON public.fiscal_accountant_invites FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.fiscal_accountant_invites TO authenticated;
GRANT ALL ON public.fiscal_accountant_invites TO service_role;

CREATE OR REPLACE FUNCTION public.invite_fiscal_accountant(p_tenant uuid, p_email text, p_name text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v uuid;
BEGIN
 IF auth.uid() IS NULL OR public._fiscal_role(p_tenant) IS DISTINCT FROM 'OWNER' THEN
  RAISE EXCEPTION 'FISCAL_OWNER_REQUIRED: Somente o dono pode convidar o contador.' USING ERRCODE = '42501';
 END IF;
 INSERT INTO public.fiscal_accountant_invites(tenant_id, email, name, created_by)
 VALUES (p_tenant, lower(btrim(p_email)), NULLIF(btrim(COALESCE(p_name,'')),''), auth.uid())
 ON CONFLICT (tenant_id, lower(email)) WHERE status = 'pending' DO UPDATE SET name = COALESCE(EXCLUDED.name, public.fiscal_accountant_invites.name)
 RETURNING id INTO v;
 RETURN v;
END $$;
CREATE OR REPLACE FUNCTION public.revoke_fiscal_accountant(p_tenant uuid, p_invite uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 IF auth.uid() IS NULL OR public._fiscal_role(p_tenant) IS DISTINCT FROM 'OWNER' THEN
  RAISE EXCEPTION 'FISCAL_OWNER_REQUIRED' USING ERRCODE = '42501';
 END IF;
 UPDATE public.fiscal_accountant_invites SET status = 'revoked' WHERE id = p_invite AND tenant_id = p_tenant;
END $$;
REVOKE ALL ON FUNCTION public.invite_fiscal_accountant(uuid,text,text), public.revoke_fiscal_accountant(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.invite_fiscal_accountant(uuid,text,text), public.revoke_fiscal_accountant(uuid,uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
