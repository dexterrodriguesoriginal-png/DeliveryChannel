-- E10 — definições VIVAS do staging (xpplivujnumamospioto), lidas em 2026-12-12 após E9 aplicada no staging.
-- Somente leitura/referência. NÃO executar. Fonte da verdade para qualquer patch guardado da E10.
-- Regra CRLF: produção pode ter as MESMAS funções com \r\n. Compare sempre md5(replace(pg_get_functiondef(oid), E'\r','')) (valor md5_norm);
--   se precisar ALTERAR uma função existente: confira md5_norm (PRECONDITION_FAILED se diferir), aplique o patch sobre o texto normalizado
--   e guarde o texto ORIGINAL exato (com \r) em tabela privada para o rollback restaurar byte a byte (mecanismo da E6/E9).
-- A E10 NÃO deveria precisar alterar nenhuma destas funções: crie funções/tabela/trigger NOVOS. Helpers somente leitura: NÃO pare para pedir definições.
-- Cada função: assinatura | md5 bruto | md5 normalizado (sem \r) | EXECUTE para.
-- _pdv_design_default() e demais funções da E9: ver supabase/migrations/20261212000100_pdv_e9_design.sql (idênticas ao staging).
-- Storage (buckets): marketing (privado) e marketing-public (público): limite 52428800 bytes, mime jpeg/png/webp/mp4/webm; CHECK mma_size_limits: imagem <= 5 MB, vídeo <= 50 MB.
-- ATENÇÃO: store_tools só aceita tool IN ('waiter','kitchen'). NÃO exija _store_tool_enabled(t,'pos') (bug corrigido na revisão da E9).

-- ===== TABELAS / CONSTRAINTS / TRIGGERS / POLICIES / GRANTS
-- CONSTRAINT marketing_media_assets.marketing_media_assets_created_by_fkey: FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
-- CONSTRAINT marketing_media_assets.marketing_media_assets_duration_seconds_check: CHECK (((duration_seconds IS NULL) OR (duration_seconds > (0)::numeric)))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_extension_check: CHECK (((extension)::text = ANY ((ARRAY['jpg'::character varying, 'jpeg'::character varying, 'png'::character varying, 'webp'::character varying, 'mp4'::character varying, 'webm'::character varying])::text[])))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_height_px_check: CHECK (((height_px IS NULL) OR (height_px > 0)))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_kind_check: CHECK (((kind)::text = ANY ((ARRAY['CREATIVE'::character varying, 'PRIVATE'::character varying])::text[])))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_media_type_check: CHECK (((media_type)::text = ANY ((ARRAY['IMAGE'::character varying, 'VIDEO'::character varying])::text[])))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_pkey: PRIMARY KEY (id)
-- CONSTRAINT marketing_media_assets.marketing_media_assets_private_path_key: UNIQUE (private_path)
-- CONSTRAINT marketing_media_assets.marketing_media_assets_public_path_key: UNIQUE (public_path)
-- CONSTRAINT marketing_media_assets.marketing_media_assets_size_bytes_check: CHECK (((size_bytes IS NULL) OR (size_bytes > 0)))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_status_check: CHECK (((status)::text = ANY ((ARRAY['REGISTERED'::character varying, 'UPLOADED'::character varying, 'PUBLISHING'::character varying, 'PUBLISHED'::character varying, 'UNPUBLISHED'::character varying, 'ARCHIVED'::character varying])::text[])))
-- CONSTRAINT marketing_media_assets.marketing_media_assets_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
-- CONSTRAINT marketing_media_assets.marketing_media_assets_width_px_check: CHECK (((width_px IS NULL) OR (width_px > 0)))
-- CONSTRAINT marketing_media_assets.mma_extension_matches_type: CHECK (((((media_type)::text = 'IMAGE'::text) AND ((extension)::text = ANY ((ARRAY['jpg'::character varying, 'jpeg'::character varying, 'png'::character varying, 'webp'::character varying])::text[]))) OR (((media_type)::text = 'VIDEO'::text) AND ((extension)::text = ANY ((ARRAY['mp4'::character varying, 'webm'::character varying])::text[])))))
-- CONSTRAINT marketing_media_assets.mma_publish_requires_creative: CHECK ((((status)::text <> ALL ((ARRAY['PUBLISHING'::character varying, 'PUBLISHED'::character varying])::text[])) OR (((kind)::text = 'CREATIVE'::text) AND (public_path IS NOT NULL))))
-- CONSTRAINT marketing_media_assets.mma_published_video_duration: CHECK (((NOT (((status)::text = 'PUBLISHED'::text) AND ((media_type)::text = 'VIDEO'::text))) OR (duration_seconds IS NOT NULL)))
-- CONSTRAINT marketing_media_assets.mma_size_limits: CHECK (((size_bytes IS NULL) OR (((media_type)::text = 'IMAGE'::text) AND (size_bytes <= 5242880)) OR (((media_type)::text = 'VIDEO'::text) AND (size_bytes <= 52428800))))
-- CONSTRAINT marketing_media_assets.mma_tenant_id_id_key: UNIQUE (tenant_id, id)
-- CONSTRAINT tenant_presentation_screens.tenant_presentation_screens_asset_id_fkey: FOREIGN KEY (asset_id) REFERENCES marketing_media_assets(id) ON DELETE CASCADE
-- CONSTRAINT tenant_presentation_screens.tenant_presentation_screens_image_seconds_check: CHECK (((image_seconds >= (1)::numeric) AND (image_seconds <= (5)::numeric)))
-- CONSTRAINT tenant_presentation_screens.tenant_presentation_screens_media_type_check: CHECK (((media_type)::text = ANY ((ARRAY['IMAGE'::character varying, 'VIDEO'::character varying])::text[])))
-- CONSTRAINT tenant_presentation_screens.tenant_presentation_screens_pkey: PRIMARY KEY (tenant_id)
-- CONSTRAINT tenant_presentation_screens.tenant_presentation_screens_tenant_id_fkey: FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE
-- TRIGGER offers.trg_offers_media_reference: CREATE TRIGGER trg_offers_media_reference BEFORE INSERT OR UPDATE OF media_asset_id ON public.offers FOR EACH ROW EXECUTE FUNCTION _media_reference_check('media_asset_id')
-- TRIGGER promotion_carousels.trg_promotion_carousels_media_reference: CREATE TRIGGER trg_promotion_carousels_media_reference BEFORE INSERT OR UPDATE OF cover_asset_id ON public.promotion_carousels FOR EACH ROW EXECUTE FUNCTION _media_reference_check('cover_asset_id')
-- TRIGGER campaign_cards.trg_campaign_cards_media_reference: CREATE TRIGGER trg_campaign_cards_media_reference BEFORE INSERT OR UPDATE OF media_asset_id ON public.campaign_cards FOR EACH ROW EXECUTE FUNCTION _media_reference_check('media_asset_id')
-- POLICY marketing_media_assets.mma_om_select SELECT is_tenant_owner_or_manager(tenant_id) 
-- POLICY tenant_presentation_screens.presentation_manager_read SELECT (EXISTS ( SELECT 1    FROM tenant_users tu   WHERE ((tu.tenant_id = tenant_presentation_screens.tenant_id) AND (tu.user_id = auth.uid()) AND ((tu.status)::text = 'ACTIVE'::text) AND ((tu.role_id)::text = 'OWNER'::text)))) 
-- RLS marketing_media_assets=true
-- RLS tenant_presentation_screens=true
-- GRANT marketing_media_assets authenticated SELECT
-- GRANT marketing_media_assets service_role TRUNCATE,REFERENCES,TRIGGER
-- GRANT tenant_presentation_screens authenticated SELECT
-- GRANT tenant_presentation_screens service_role REFERENCES,TRIGGER,TRUNCATE

-- ===== FUNCTION register_marketing_asset(uuid,text,text,text,bigint)
-- md5_raw=42e624f767edd3957ec541e29f03b9d6 md5_norm=42e624f767edd3957ec541e29f03b9d6 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.register_marketing_asset(p_tenant_id uuid, p_kind text, p_media_type text, p_extension text, p_declared_size bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_id UUID := gen_random_uuid();
    v_ext TEXT := lower(btrim(COALESCE(p_extension, '')));
    v_type TEXT := upper(btrim(COALESCE(p_media_type, '')));
    v_kind TEXT := upper(btrim(COALESCE(p_kind, '')));
    v_path TEXT;
    v_max BIGINT;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_tenant_owner_or_manager(p_tenant_id) THEN
        RAISE EXCEPTION 'MEDIA_FORBIDDEN: somente OWNER/MANAGER da loja.' USING ERRCODE = '42501';
    END IF;
    IF v_kind NOT IN ('CREATIVE','PRIVATE') OR v_type NOT IN ('IMAGE','VIDEO') THEN
        RAISE EXCEPTION 'MEDIA_INVALID: tipo de mídia inválido.';
    END IF;
    IF NOT ((v_type = 'IMAGE' AND v_ext IN ('jpg','jpeg','png','webp')) OR (v_type = 'VIDEO' AND v_ext IN ('mp4','webm'))) THEN
        RAISE EXCEPTION 'MEDIA_INVALID_EXTENSION: extensão % não permitida para %.', v_ext, v_type;
    END IF;
    v_max := CASE WHEN v_type = 'IMAGE' THEN 5242880 ELSE 52428800 END;
    IF p_declared_size IS NULL OR p_declared_size <= 0 OR p_declared_size > v_max THEN
        RAISE EXCEPTION 'MEDIA_TOO_LARGE: limite de % bytes.', v_max;
    END IF;
    IF NOT public._rate_limit_hit('register_media', public._sha256_hex(auth.uid()::text), p_tenant_id, 60, 3600) THEN
        RAISE EXCEPTION 'RATE_LIMITED: muitos uploads; aguarde.';
    END IF;
    v_path := p_tenant_id::text || '/' || CASE WHEN v_kind = 'CREATIVE' THEN 'drafts' ELSE 'private' END || '/' || v_id::text || '.' || v_ext;
    INSERT INTO public.marketing_media_assets (id, tenant_id, kind, media_type, extension, private_path, created_by)
    VALUES (v_id, p_tenant_id, v_kind, v_type, v_ext, v_path, auth.uid());
    RETURN jsonb_build_object('asset_id', v_id, 'bucket', 'marketing', 'path', v_path, 'max_bytes', v_max);
END;
$function$

;

-- ===== FUNCTION confirm_marketing_upload(uuid,integer,integer,numeric)
-- md5_raw=465821b6c703f5ecc4c972d4cc00e242 md5_norm=465821b6c703f5ecc4c972d4cc00e242 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.confirm_marketing_upload(p_asset_id uuid, p_width integer, p_height integer, p_duration numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'storage', 'pg_temp'
AS $function$
DECLARE
    v public.marketing_media_assets;
    v_obj RECORD;
    v_mime TEXT;
    v_size BIGINT;
BEGIN
    v := public._lock_marketing_asset(p_asset_id);
    IF v.status <> 'REGISTERED' THEN
        RAISE EXCEPTION 'MEDIA_INVALID_STATE: mídia em % não pode ser confirmada.', v.status;
    END IF;
    SELECT o.metadata INTO v_obj FROM storage.objects o WHERE o.bucket_id = 'marketing' AND o.name = v.private_path;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'MEDIA_NOT_UPLOADED: arquivo ainda não enviado.';
    END IF;
    v_mime := lower(v_obj.metadata ->> 'mimetype');
    v_size := NULLIF(v_obj.metadata ->> 'size', '')::bigint;
    IF v_mime IS NULL OR NOT public._mime_matches_extension(v_mime, v.extension) THEN
        RAISE EXCEPTION 'MEDIA_MIME_MISMATCH: tipo do arquivo (%) não confere com a extensão %.', v_mime, v.extension;
    END IF;
    IF v_size IS NULL OR v_size <= 0 OR v_size > (CASE WHEN v.media_type = 'IMAGE' THEN 5242880 ELSE 52428800 END) THEN
        RAISE EXCEPTION 'MEDIA_TOO_LARGE: arquivo acima do limite.';
    END IF;
    IF (p_width IS NOT NULL AND (p_width <= 0 OR p_width > 10000)) OR (p_height IS NOT NULL AND (p_height <= 0 OR p_height > 10000))
       OR (p_duration IS NOT NULL AND (p_duration <= 0 OR p_duration > 600)) THEN
        RAISE EXCEPTION 'MEDIA_INVALID_METADATA: dimensões/duração inválidas.';
    END IF;
    IF v.media_type = 'VIDEO' AND p_duration IS NOT NULL AND p_duration > 300.5 THEN
        RAISE EXCEPTION 'MEDIA_TOO_LONG: vídeo acima de 5 minutos.';
    END IF;
    UPDATE public.marketing_media_assets
    SET status = 'UPLOADED', mime_type = v_mime, size_bytes = v_size, width_px = p_width, height_px = p_height,
        duration_seconds = CASE WHEN media_type = 'VIDEO' THEN p_duration ELSE NULL END,
        aspect_ratio = CASE WHEN p_width IS NOT NULL AND p_height IS NOT NULL THEN left(round(p_width::numeric / p_height, 3)::text, 8) END
    WHERE id = v.id;
    RETURN jsonb_build_object('asset_id', v.id, 'status', 'UPLOADED', 'mime_type', v_mime, 'size_bytes', v_size);
END;
$function$

;

-- ===== FUNCTION request_publish_marketing_asset(uuid)
-- md5_raw=b326a6cfe48d76b68a3508094a8cdc17 md5_norm=b326a6cfe48d76b68a3508094a8cdc17 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.request_publish_marketing_asset(p_asset_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v public.marketing_media_assets;
    v_public TEXT;
BEGIN
    v := public._lock_marketing_asset(p_asset_id);
    IF v.kind <> 'CREATIVE' THEN
        RAISE EXCEPTION 'MEDIA_PRIVATE: mídia PRIVATE nunca é publicada.';
    END IF;
    IF v.status NOT IN ('UPLOADED','UNPUBLISHED') THEN
        RAISE EXCEPTION 'MEDIA_INVALID_STATE: mídia em % não pode ser publicada.', v.status;
    END IF;
    IF v.media_type = 'VIDEO' AND v.duration_seconds IS NULL THEN
        RAISE EXCEPTION 'MEDIA_DURATION_REQUIRED: informe a duração do vídeo antes de publicar.';
    END IF;
    v_public := v.tenant_id::text || '/published/' || v.id::text || '.' || v.extension;
    UPDATE public.marketing_media_assets SET status = 'PUBLISHING', public_path = v_public WHERE id = v.id;
    PERFORM public._log_media_publication(v.id, 'PUBLISH_REQUESTED', v.status, 'PUBLISHING', NULL);
    RETURN jsonb_build_object('asset_id', v.id, 'status', 'PUBLISHING', 'source_bucket', 'marketing', 'source_path', v.private_path,
                              'target_bucket', 'marketing-public', 'target_path', v_public);
END;
$function$

;

-- ===== FUNCTION confirm_publish_marketing_asset(uuid)
-- md5_raw=3fd7fceb07630104965b2a73a2c802d8 md5_norm=3fd7fceb07630104965b2a73a2c802d8 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.confirm_publish_marketing_asset(p_asset_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'storage', 'pg_temp'
AS $function$
DECLARE
    v public.marketing_media_assets;
    v_meta JSONB;
BEGIN
    v := public._lock_marketing_asset(p_asset_id);
    IF v.status <> 'PUBLISHING' THEN
        RAISE EXCEPTION 'MEDIA_INVALID_STATE: mídia em % não está publicando.', v.status;
    END IF;
    SELECT o.metadata INTO v_meta FROM storage.objects o WHERE o.bucket_id = 'marketing-public' AND o.name = v.public_path;
    IF v_meta IS NOT NULL AND lower(v_meta ->> 'mimetype') = v.mime_type AND NULLIF(v_meta ->> 'size', '')::bigint = v.size_bytes THEN
        UPDATE public.marketing_media_assets SET status = 'PUBLISHED', published_at = now(), unpublished_at = NULL WHERE id = v.id;
        PERFORM public._log_media_publication(v.id, 'PUBLISHED', 'PUBLISHING', 'PUBLISHED', NULL);
        RETURN jsonb_build_object('asset_id', v.id, 'status', 'PUBLISHED', 'public_path', v.public_path);
    END IF;
    UPDATE public.marketing_media_assets SET status = 'UPLOADED' WHERE id = v.id;
    PERFORM public._log_media_publication(v.id, 'PUBLISH_FAILED', 'PUBLISHING', 'UPLOADED',
        CASE WHEN v_meta IS NULL THEN 'objeto público ausente' ELSE 'tamanho/tipo divergente do original' END);
    RETURN jsonb_build_object('asset_id', v.id, 'status', 'UPLOADED', 'error', 'PUBLISH_FAILED');
END;
$function$

;

-- ===== FUNCTION unpublish_marketing_asset(uuid,text)
-- md5_raw=02727227201350c0ffa1da7d2e80abd0 md5_norm=02727227201350c0ffa1da7d2e80abd0 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.unpublish_marketing_asset(p_asset_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v public.marketing_media_assets;
BEGIN
    v := public._lock_marketing_asset(p_asset_id);
    IF NULLIF(btrim(COALESCE(p_reason, '')), '') IS NULL OR length(p_reason) > 500 THEN
        RAISE EXCEPTION 'REASON_REQUIRED: informe o motivo da despublicação (até 500 caracteres).';
    END IF;
    IF v.status NOT IN ('PUBLISHED','PUBLISHING') THEN
        RAISE EXCEPTION 'MEDIA_INVALID_STATE: mídia em % não está publicada.', v.status;
    END IF;
    UPDATE public.marketing_media_assets SET status = 'UNPUBLISHED', unpublished_at = now() WHERE id = v.id;
    PERFORM public._log_media_publication(v.id, 'UNPUBLISHED', v.status, 'UNPUBLISHED', p_reason);
    RETURN jsonb_build_object('asset_id', v.id, 'status', 'UNPUBLISHED', 'remove_bucket', 'marketing-public', 'remove_path', v.public_path);
END;
$function$

;

-- ===== FUNCTION archive_marketing_asset(uuid,text)
-- md5_raw=01d09f636101bf9eb59692746433e326 md5_norm=01d09f636101bf9eb59692746433e326 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.archive_marketing_asset(p_asset_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v public.marketing_media_assets;
    v_ref BOOLEAN := false;
BEGIN
    v := public._lock_marketing_asset(p_asset_id);
    IF v.status IN ('PUBLISHED','PUBLISHING') THEN
        RAISE EXCEPTION 'MEDIA_INVALID_STATE: despublique antes de arquivar.';
    END IF;
    IF v.status = 'ARCHIVED' THEN
        RAISE EXCEPTION 'MEDIA_INVALID_STATE: mídia já arquivada.';
    END IF;
    -- Referências ativas (tabelas/colunas criadas pela N4/N5; checagem dinâmica para não depender da ordem)
    IF to_regclass('public.campaign_cards') IS NOT NULL THEN
        EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.campaign_cards WHERE media_asset_id = $1 AND is_active)' INTO v_ref USING v.id;
    END IF;
    IF NOT v_ref AND EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='offers' AND column_name='media_asset_id') THEN
        EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.offers WHERE media_asset_id = $1 AND is_active)' INTO v_ref USING v.id;
    END IF;
    IF NOT v_ref AND to_regclass('public.promotion_carousels') IS NOT NULL THEN
        EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.promotion_carousels WHERE cover_asset_id = $1 AND is_active)' INTO v_ref USING v.id;
    END IF;
    IF v_ref THEN
        RAISE EXCEPTION 'MEDIA_IN_USE: mídia usada por card, oferta ou carrossel ativo.';
    END IF;
    UPDATE public.marketing_media_assets SET status = 'ARCHIVED' WHERE id = v.id;
    PERFORM public._log_media_publication(v.id, 'ARCHIVED', v.status, 'ARCHIVED', p_reason);
    RETURN jsonb_build_object('asset_id', v.id, 'status', 'ARCHIVED');
END;
$function$

;

-- ===== FUNCTION _lock_marketing_asset(uuid)
-- md5_raw=5c3d5b41bd72783cfd01e75e1a893fa5 md5_norm=5c3d5b41bd72783cfd01e75e1a893fa5 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._lock_marketing_asset(p_asset_id uuid)
 RETURNS marketing_media_assets
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v public.marketing_media_assets;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v FROM public.marketing_media_assets WHERE id = p_asset_id FOR UPDATE;
    IF v.id IS NULL OR NOT public.is_tenant_owner_or_manager(v.tenant_id) THEN
        RAISE EXCEPTION 'ASSET_NOT_FOUND: mídia não encontrada.' USING ERRCODE = '42501';
    END IF;
    RETURN v;
END;
$function$

;

-- ===== FUNCTION _log_media_publication(uuid,text,text,text,text)
-- md5_raw=56baf739531e3d8e90956b767ea56b4e md5_norm=56baf739531e3d8e90956b767ea56b4e execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._log_media_publication(p_asset_id uuid, p_action text, p_from text, p_to text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_asset RECORD;
BEGIN
    SELECT tenant_id, public_path INTO v_asset FROM public.marketing_media_assets WHERE id = p_asset_id;
    INSERT INTO public.marketing_media_publication_log (tenant_id, asset_id, action, from_status, to_status, public_path, actor_user_id, reason)
    VALUES (v_asset.tenant_id, p_asset_id, p_action, p_from, p_to, v_asset.public_path, auth.uid(), NULLIF(btrim(COALESCE(p_reason, '')), ''));
    PERFORM public.log_audit_event('MEDIA_' || p_action, 'marketing_media_assets',
        'Mídia ' || p_action || COALESCE(': ' || left(p_reason, 200), ''), p_asset_id::text, p_from, p_to, v_asset.tenant_id);
END;
$function$

;

-- ===== FUNCTION _media_reference_check()
-- md5_raw=60260d1eec7e105eb3847ef7f34fc2c2 md5_norm=60260d1eec7e105eb3847ef7f34fc2c2 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._media_reference_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_asset UUID := NULLIF(to_jsonb(NEW) ->> TG_ARGV[0], '')::uuid;
BEGIN
    IF v_asset IS NULL THEN
        RETURN NEW;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.marketing_media_assets a
                   WHERE a.id = v_asset AND a.tenant_id = NEW.tenant_id AND a.kind = 'CREATIVE' AND a.status <> 'ARCHIVED') THEN
        RAISE EXCEPTION 'MEDIA_REFERENCE_INVALID: a mídia precisa ser CREATIVE, do mesmo tenant e não arquivada.';
    END IF;
    RETURN NEW;
END;
$function$

;

-- ===== FUNCTION _public_media_json(uuid,uuid)
-- md5_raw=2e78dd77f33fca65530141cbdd2b6f20 md5_norm=2e78dd77f33fca65530141cbdd2b6f20 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._public_media_json(p_tenant uuid, p_asset uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT jsonb_build_object('bucket', 'marketing-public', 'path', a.public_path, 'mediaType', a.media_type,
                              'width', a.width_px, 'height', a.height_px, 'durationSeconds', a.duration_seconds)
    FROM public.marketing_media_assets a
    WHERE a.id = p_asset AND a.tenant_id = p_tenant AND a.kind = 'CREATIVE' AND a.status = 'PUBLISHED'
      AND a.public_path IS NOT NULL;
$function$

;

-- ===== FUNCTION is_valid_marketing_path(text,text)
-- md5_raw=23a80f3fecbc3211faeb086f0e2220a7 md5_norm=23a80f3fecbc3211faeb086f0e2220a7 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.is_valid_marketing_path(p_name text, p_bucket text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT p_name IS NOT NULL AND p_bucket IS NOT NULL
       AND p_name !~ '(\.\.|//|\\|%|\s|[[:cntrl:]])'
       AND p_name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/(drafts|private|published)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|webp|mp4|webm)$'
       AND ((p_bucket = 'marketing' AND split_part(p_name, '/', 2) IN ('drafts','private'))
         OR (p_bucket = 'marketing-public' AND split_part(p_name, '/', 2) = 'published'));
$function$

;

-- ===== FUNCTION set_presentation_screen(uuid,uuid,numeric,boolean)
-- md5_raw=010390ed327745be25dde33746fb31aa md5_norm=010390ed327745be25dde33746fb31aa execute=(authenticated)
CREATE OR REPLACE FUNCTION public.set_presentation_screen(p_tenant_id uuid, p_asset_id uuid, p_image_seconds numeric DEFAULT 3, p_once_per_day boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.marketing_media_assets; v_seconds numeric;
BEGIN
 IF auth.uid() IS NULL OR p_tenant_id IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.tenant_users tu WHERE tu.tenant_id = p_tenant_id
     AND tu.user_id = auth.uid() AND tu.status = 'ACTIVE' AND tu.role_id = 'OWNER'
 ) THEN
  RAISE EXCEPTION 'FORBIDDEN: somente dono' USING ERRCODE = '42501';
 END IF;
 PERFORM public.assert_tenant_module_enabled(p_tenant_id, 'store_presentation');

 SELECT * INTO a FROM public.marketing_media_assets WHERE id = p_asset_id AND tenant_id = p_tenant_id;
 IF a.id IS NULL OR a.kind <> 'CREATIVE' OR a.status <> 'PUBLISHED' OR a.public_path IS NULL THEN
  RAISE EXCEPTION 'PRESENTATION_ASSET_INVALID: mídia não publicada ou de outra loja.' USING ERRCODE = '22023';
 END IF;
 IF a.media_type = 'IMAGE' AND (a.size_bytes IS NULL OR a.size_bytes > 3145728) THEN
  RAISE EXCEPTION 'PRESENTATION_IMAGE_TOO_LARGE: a imagem deve ter até 3 MB.' USING ERRCODE = '22023';
 END IF;
 IF a.media_type = 'VIDEO' AND (a.size_bytes IS NULL OR a.size_bytes > 15728640) THEN
  RAISE EXCEPTION 'PRESENTATION_VIDEO_TOO_LARGE: o vídeo deve ter até 15 MB.' USING ERRCODE = '22023';
 END IF;
 IF a.media_type = 'VIDEO' AND (a.duration_seconds IS NULL OR a.duration_seconds > 10) THEN
  RAISE EXCEPTION 'PRESENTATION_VIDEO_TOO_LONG: o vídeo deve ter até 10 segundos.' USING ERRCODE = '22023';
 END IF;
 v_seconds := round(COALESCE(p_image_seconds, 3), 1);
 IF v_seconds < 1 OR v_seconds > 5 THEN
  RAISE EXCEPTION 'PRESENTATION_SECONDS_INVALID: tempo da imagem entre 1 e 5 segundos.' USING ERRCODE = '22023';
 END IF;
 INSERT INTO public.tenant_presentation_screens AS s (tenant_id, asset_id, media_type, image_seconds, once_per_day, enabled, updated_by, updated_at)
 VALUES (p_tenant_id, a.id, a.media_type, v_seconds, COALESCE(p_once_per_day, false), true, auth.uid(), now())
 ON CONFLICT (tenant_id) DO UPDATE SET asset_id = EXCLUDED.asset_id, media_type = EXCLUDED.media_type,
  image_seconds = EXCLUDED.image_seconds, once_per_day = EXCLUDED.once_per_day, enabled = true,
  updated_by = EXCLUDED.updated_by, updated_at = now();
 RETURN jsonb_build_object('tenantId', p_tenant_id, 'assetId', a.id, 'mediaType', a.media_type,
  'imageSeconds', v_seconds, 'oncePerDay', COALESCE(p_once_per_day, false));
END $function$

;

-- ===== FUNCTION clear_presentation_screen(uuid)
-- md5_raw=e832eb230401fb24181376f1a63691b8 md5_norm=e832eb230401fb24181376f1a63691b8 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.clear_presentation_screen(p_tenant_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF auth.uid() IS NULL OR p_tenant_id IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.tenant_users tu WHERE tu.tenant_id = p_tenant_id
     AND tu.user_id = auth.uid() AND tu.status = 'ACTIVE' AND tu.role_id = 'OWNER'
 ) THEN
  RAISE EXCEPTION 'FORBIDDEN: só o dono da loja altera a tela inicial.' USING ERRCODE = '42501';
 END IF;
 PERFORM public.assert_tenant_module_enabled(p_tenant_id, 'store_presentation');
 DELETE FROM public.tenant_presentation_screens WHERE tenant_id = p_tenant_id;
END $function$

;

-- ===== FUNCTION _presentation_store_base(text)
-- md5_raw=511e7f3c1df6a2001091e6fb5adc9594 md5_norm=511e7f3c1df6a2001091e6fb5adc9594 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._presentation_store_base(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE result jsonb; tenant uuid; carousels jsonb;
BEGIN
 result:=public._carousel_store_base(p_slug);
 IF result IS NULL THEN RETURN result; END IF;
 SELECT id INTO tenant FROM public.tenants WHERE slug=p_slug;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'order',c.display_order,
 'cover',public._public_media_json(c.tenant_id,c.cover_asset_id),'startDate',c.start_at,'endDate',c.end_at,
 'items',COALESCE((SELECT jsonb_agg(jsonb_build_object(
  'id',i.id,'productId',p.id,'price',p.price,'effectivePrice',v.price,'isPromotional',v.price<p.price,
  'isAvailable',true,'order',i.display_order,'startDate',i.start_at,'endDate',i.end_at,
  'remainingUnits',LEAST(CASE WHEN i.unit_limit IS NULL THEN p.stock_quantity ELSE LEAST(p.stock_quantity,i.unit_limit-i.units_sold) END,
   COALESCE((SELECT min(floor(cp.stock_quantity/k.quantity)) FROM public.carousel_kit_components k JOIN public.products cp ON cp.tenant_id=k.tenant_id AND cp.id=k.product_id WHERE k.item_id=i.id),p.stock_quantity)),
  'product',jsonb_build_object('id',p.id,'tenantId',p.tenant_id,'name',p.name,'description',p.description,'price',p.price,
    'imageUrl',p.image_url,'unit',p.unit,'isActive',p.is_active,'isAvailable',true,'carouselOnly',p.carousel_only)
 ) ORDER BY i.display_order,i.id)
 FROM public.promotion_carousel_items i JOIN public.products p ON p.tenant_id=i.tenant_id AND p.id=i.product_id
 CROSS JOIN LATERAL(SELECT round(CASE i.discount_type WHEN 'PERCENTAGE' THEN p.price*(1-i.discount_value/100)
 WHEN 'FIXED_AMOUNT' THEN p.price-i.discount_value WHEN 'PROMOTIONAL_PRICE' THEN i.discount_value ELSE p.price END,2) price) v
 WHERE i.carousel_id=c.id AND i.tenant_id=c.tenant_id AND i.is_active AND p.is_active AND p.stock_quantity>0
 AND (i.start_at IS NULL OR i.start_at<=now()) AND (i.end_at IS NULL OR i.end_at>now())
 AND (i.unit_limit IS NULL OR i.units_sold<i.unit_limit) AND v.price>0 AND v.price<=p.price
 AND NOT EXISTS(SELECT 1 FROM public.carousel_kit_components k JOIN public.products cp ON cp.tenant_id=k.tenant_id AND cp.id=k.product_id
 WHERE k.item_id=i.id AND (NOT cp.is_active OR cp.stock_quantity<k.quantity))), '[]'::jsonb)
 ) ORDER BY c.display_order,c.id),'[]'::jsonb) INTO carousels
 FROM public.promotion_carousels c WHERE c.tenant_id=tenant AND c.is_active AND c.show_in_store
 AND (c.start_at IS NULL OR c.start_at<=now()) AND (c.end_at IS NULL OR c.end_at>now());
 result:=jsonb_set(result,'{products}',COALESCE((SELECT jsonb_agg(x) FROM jsonb_array_elements(COALESCE(result->'products','[]')) x
 WHERE NOT EXISTS(SELECT 1 FROM public.products p WHERE p.tenant_id=tenant AND p.id=(x->>'id')::uuid AND p.carousel_only)),'[]'::jsonb));
 RETURN jsonb_set(result,'{carousels}',carousels);
END $function$

;

-- ===== FUNCTION get_pdv_design(uuid)
-- md5_raw=613329f3cfb83f57fb88ae2f1d42797f md5_norm=613329f3cfb83f57fb88ae2f1d42797f execute=(authenticated)
CREATE OR REPLACE FUNCTION public.get_pdv_design(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,true);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant;
 RETURN jsonb_build_object('version',coalesce(r.version,0),'design',coalesce(r.published,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb));
END
$function$

;

-- ===== FUNCTION _pdv_design_require(uuid,boolean)
-- md5_raw=e9c30d19355f4984c1ee8cc9ef79b5bf md5_norm=e9c30d19355f4984c1ee8cc9ef79b5bf execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._pdv_design_require(t uuid, selling boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED: Entre para continuar.'; END IF;
 IF public._pdv_v2_enabled(t) IS NOT TRUE THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV indisponível nesta loja.'; END IF;
 IF (public.has_store_permission(t,'pdv_manage_design') OR (selling AND public.has_store_permission(t,'pdv_sell'))) IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN: Você não tem permissão para acessar a aparência deste PDV.'; END IF;
END
$function$

;

-- ===== FUNCTION _pdv_design_valid(jsonb)
-- md5_raw=da82e5132f823a926ecd5f0f4d88cc68 md5_norm=da82e5132f823a926ecd5f0f4d88cc68 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._pdv_design_valid(doc jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE c jsonb;
BEGIN
 IF jsonb_typeof(doc) IS DISTINCT FROM 'object' OR octet_length(doc::text)>16384 THEN RETURN false; END IF;
 IF doc - 'overrides' <> '{"schema_version":1,"model_id":"classico"}'::jsonb THEN RETURN false; END IF;
 c := public._pdv_design_merge(public._pdv_design_default(),doc->'overrides','')->'colors';
 RETURN c IS NOT NULL AND NOT EXISTS (
 SELECT FROM (VALUES ('background','text'),('panel','text'),('primary','primaryText'),
 ('danger','dangerText'),('accent','accentText'),('card','cardText'),('card','price')) pairs(a,b)
 WHERE public._channel_contrast(c->>a,c->>b)<4.5);
END
$function$

;

-- ===== FUNCTION _pdv_design_merge(jsonb,jsonb,text)
-- md5_raw=5a77989afefd279eff59a03d246edd6c md5_norm=5a77989afefd279eff59a03d246edd6c execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._pdv_design_merge(base jsonb, patch jsonb, parent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 k text; v jsonb; s text; n numeric; options jsonb;
 enums constant jsonb := $enum${
 "shell": [
  "TOP_TABS",
  "SIDE_RAIL",
  "BOTTOM_BAR",
  "THREE_COLUMN",
  "STAGE"
 ],
 "order_side": [
  "RIGHT",
  "LEFT"
 ],
 "catalog": [
  "GRID",
  "LIST",
  "PHOTO_WALL",
  "BIG_TOUCH"
 ],
 "categories": [
  "TABS_TOP",
  "RAIL_LEFT",
  "CHIPS",
  "NONE"
 ],
 "total": [
  "ORDER_FOOTER",
  "HEADER_BAND",
  "HERO",
  "FLOATING"
 ],
 "fkeys": [
  "COLUMN",
  "BAR",
  "MENU"
 ],
 "rest_panel": [
  "LOGO",
  "PRODUCTS"
 ],
 "density": [
  "COMFORT",
  "COMPACT"
 ],
 "tile": [
  "CARD",
  "FLAT",
  "OUTLINE",
  "PHOTO_FULL"
 ],
 "family": [
  "inherit",
  "system-ui",
  "Arial",
  "Inter",
  "Roboto"
 ],
 "numeric": [
  "TABULAR",
  "MONO"
 ],
 "mode": [
  "DARK",
  "LIGHT"
 ],
 "motion": [
  "NONE",
  "SUBTLE",
  "LIVELY"
 ],
 "content": [
  "LOGO",
  "IMAGES",
  "VIDEO",
  "OFF"
 ],
 "timeout_seconds": [
  0,
  15,
  30,
  60
 ],
 "after_sale_seconds": [
  5
 ],
 "sound": [
  "MUTED",
  "ON"
 ],
 "logoMotion": [
  "FLOAT",
  "NONE"
 ]
}$enum$;
BEGIN
 IF jsonb_typeof(patch) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
 FOR k,v IN SELECT * FROM jsonb_each(patch) LOOP
  IF NOT base ? k THEN RETURN NULL; END IF;
  s := v #>> '{}';
  options := enums -> (CASE WHEN parent='logo' AND k='motion' THEN 'logoMotion' ELSE k END);
  IF jsonb_typeof(base->k)='object' THEN
   v := public._pdv_design_merge(base->k,v,k);
   IF v IS NULL THEN RETURN NULL; END IF;
  ELSIF options IS NOT NULL THEN
   IF NOT EXISTS(SELECT FROM jsonb_array_elements(options) x WHERE x=v) THEN RETURN NULL; END IF;
  ELSIF parent='brand' AND k IN ('logo','logo_dark') THEN
   IF v <> 'null' AND (jsonb_typeof(v)<>'string' OR length(s)>500 OR s !~ '^https://[^[:space:]/]+(/[^[:space:]]*)?$') THEN RETURN NULL; END IF;
  ELSIF k='slide_id' THEN
   IF v <> 'null' AND s !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN RETURN NULL; END IF;
  ELSIF jsonb_typeof(base->k)<>jsonb_typeof(v) THEN RETURN NULL;
  ELSIF parent='colors' AND s !~ '^#[0-9a-fA-F]{6}$' THEN RETURN NULL;
  ELSIF parent='brand' AND length(s)> (CASE k WHEN 'name' THEN 60 ELSE 80 END) THEN RETURN NULL;
  ELSIF jsonb_typeof(v)='number' THEN
   n := s::numeric;
   IF (k NOT IN ('scale','total_size') AND trunc(n)<>n) OR NOT (
    CASE k WHEN 'grid_columns' THEN n BETWEEN 3 AND 6 WHEN 'radius' THEN n BETWEEN 0 AND 32
     WHEN 'elevation' THEN n BETWEEN 0 AND 3 WHEN 'scale' THEN n BETWEEN 0.875 AND 1.5
     WHEN 'total_size' THEN n BETWEEN 2 AND 8 WHEN 'volume' THEN n BETWEEN 0 AND 100
     WHEN 'image_seconds' THEN n BETWEEN 1 AND 60 ELSE false END
   ) THEN RETURN NULL; END IF;
  END IF;
  base := jsonb_set(base,ARRAY[k],v);
 END LOOP;
 RETURN base;
END
$function$

;

-- ===== FUNCTION _pdv_v2_enabled(uuid)
-- md5_raw=5eb4689ab87f088a58683aa9203a5e68 md5_norm=5eb4689ab87f088a58683aa9203a5e68 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._pdv_v2_enabled(p_tenant uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.tenant_modules m JOIN public.tenants t ON t.id = m.tenant_id
    WHERE m.tenant_id = p_tenant AND m.module_key = 'pos' AND m.enabled AND t.status = 'ACTIVE'
      AND COALESCE(m.config, '{}'::jsonb) -> 'pdv_v2' = 'true'::jsonb);
$function$

;

-- ===== FUNCTION _rate_limit_hit(text,text,uuid,integer,integer)
-- md5_raw=8fa760466f555cd9b9f59bcbaac7cf26 md5_norm=8fa760466f555cd9b9f59bcbaac7cf26 execute=(nenhum de anon/authenticated/service_role)
CREATE OR REPLACE FUNCTION public._rate_limit_hit(p_scope text, p_subject text, p_tenant uuid, p_limit integer, p_window_s integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_window TIMESTAMPTZ;
    v_hits INT;
BEGIN
    IF p_subject IS NULL OR p_subject = '' THEN
        RETURN true;
    END IF;
    v_window := to_timestamp(floor(extract(epoch FROM now()) / GREATEST(p_window_s, 1)) * GREATEST(p_window_s, 1));
    INSERT INTO public.security_rate_limits (scope, subject_key, tenant_id, window_start, hits)
    VALUES (p_scope, p_subject, p_tenant, v_window, 1)
    ON CONFLICT (scope, subject_key, window_start) DO UPDATE SET hits = public.security_rate_limits.hits + 1
    RETURNING hits INTO v_hits;
    -- limpeza oportunista (retenção de 24 h)
    IF random() < 0.01 THEN
        DELETE FROM public.security_rate_limits WHERE window_start < now() - interval '24 hours';
    END IF;
    RETURN v_hits <= p_limit;
END;
$function$

;

-- ===== FUNCTION _store_user_permission(uuid,uuid,text)
-- md5_raw=0d7ca007867afe09eed48ac2fcff3429 md5_norm=0d7ca007867afe09eed48ac2fcff3429 execute=(service_role)
CREATE OR REPLACE FUNCTION public._store_user_permission(p_user uuid, p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.tenant_users tu JOIN public.tenants t ON t.id=tu.tenant_id
 WHERE tu.user_id=p_user AND tu.tenant_id=p_tenant AND tu.status='ACTIVE' AND t.status='ACTIVE'
 AND p_perm=ANY(public._store_role_defaults('OWNER'))
 AND (tu.role_id='OWNER' OR (p_perm NOT IN('view_finances','manage_subscription')
 AND (tu.role_id<>'KITCHEN' OR (p_perm='manage_kitchen' AND public._store_tool_enabled(p_tenant,'kitchen')))
 AND (tu.role_id<>'WAITER' OR p_perm IN('waiter','manage_tables'))
 AND (tu.role_id<>'DRIVER' OR p_perm IN('view_assigned_orders','deliver_orders'))
 AND (tu.role_id<>'WAITER' OR public._store_tool_enabled(p_tenant,'waiter'))
 AND (p_perm<>'manage_kitchen' OR public._store_tool_enabled(p_tenant,'kitchen'))
 AND (p_perm<>'waiter' OR public._store_tool_enabled(p_tenant,'waiter'))
 AND COALESCE((SELECT rp.enabled FROM public.store_role_permissions rp WHERE rp.tenant_id=p_tenant AND rp.role=tu.role_id AND rp.permission=p_perm),p_perm=ANY(public._store_role_defaults(tu.role_id))))));
$function$

;

-- ===== FUNCTION has_store_permission(uuid,text)
-- md5_raw=03a05644eb43ea278e2d8e56b43894d9 md5_norm=03a05644eb43ea278e2d8e56b43894d9 execute=(authenticated)
CREATE OR REPLACE FUNCTION public.has_store_permission(p_tenant uuid, p_perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT public._store_user_permission(auth.uid(),p_tenant,p_perm); $function$

;
