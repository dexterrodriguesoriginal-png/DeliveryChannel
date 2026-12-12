BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL search_path=pg_catalog;

DO $$
BEGIN
 IF to_regclass('public.tenant_pdv_design') IS NULL
 OR to_regclass('public.marketing_media_assets') IS NULL
 OR to_regclass('public.pdv_screensaver_media') IS NOT NULL
 OR to_regclass('private.pdv_e10_restore') IS NOT NULL
 OR to_regprocedure('public._media_reference_check()') IS NULL
 OR to_regprocedure('public._pdv_design_require(uuid,boolean)') IS NULL
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: Confira N3, E9 e a instalação da E10.'; END IF;
END $$;

CREATE TABLE private.pdv_e10_restore(fingerprint text NOT NULL);
REVOKE ALL ON private.pdv_e10_restore FROM PUBLIC, anon, authenticated, service_role;
CREATE TABLE public.pdv_screensaver_media(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
 asset_id uuid NOT NULL,
 FOREIGN KEY(tenant_id,asset_id) REFERENCES public.marketing_media_assets(tenant_id,id) ON DELETE CASCADE,
 position int NOT NULL CHECK(position BETWEEN 0 AND 9),
 UNIQUE(tenant_id,position) DEFERRABLE INITIALLY DEFERRED,
 media_type text NOT NULL CHECK(media_type IN ('IMAGE','VIDEO')),
 duration_seconds int,
 CHECK((media_type='IMAGE' AND duration_seconds IS NOT NULL AND duration_seconds BETWEEN 3 AND 30)
    OR (media_type='VIDEO' AND duration_seconds IS NULL)),
 active boolean NOT NULL DEFAULT true,
 starts_at timestamptz, ends_at timestamptz, CHECK(ends_at>starts_at),
 title text CHECK(length(title)<=60), created_by uuid,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.pdv_screensaver_media ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pdv_screensaver_media FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER screensaver_reference BEFORE INSERT OR UPDATE OF asset_id ON public.pdv_screensaver_media
 FOR EACH ROW EXECUTE FUNCTION public._media_reference_check('asset_id');

CREATE FUNCTION public.get_pdv_screensaver(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,true);
 RETURN (SELECT jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
 'id',m.id,'media_type',m.media_type,'url','/storage/v1/object/public/marketing-public/'||a.public_path,
 'duration_seconds',m.duration_seconds,'position',m.position,'width_px',a.width_px,'height_px',a.height_px,
 'video_seconds',a.duration_seconds,'ends_at',m.ends_at) ORDER BY m.position),'[]'::jsonb))
 FROM public.pdv_screensaver_media m JOIN public.marketing_media_assets a
 ON (a.tenant_id,a.id)=(m.tenant_id,m.asset_id) WHERE m.tenant_id=p_tenant
 AND m.active AND (m.starts_at IS NULL OR m.starts_at<=now()) AND (m.ends_at IS NULL OR m.ends_at>now())
 AND a.status='PUBLISHED' AND a.kind='CREATIVE' AND a.public_path IS NOT NULL);
END $$;
REVOKE ALL ON FUNCTION public.get_pdv_screensaver(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_pdv_screensaver(uuid) TO authenticated;

CREATE FUNCTION public.list_pdv_screensaver_media_admin(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 RETURN (SELECT jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(m)||
 jsonb_build_object('asset_status',a.status,'public_path',a.public_path) ORDER BY m.position),'[]'::jsonb))
 FROM public.pdv_screensaver_media m JOIN public.marketing_media_assets a
 ON (a.tenant_id,a.id)=(m.tenant_id,m.asset_id) WHERE m.tenant_id=p_tenant);
END $$;
REVOKE ALL ON FUNCTION public.list_pdv_screensaver_media_admin(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.list_pdv_screensaver_media_admin(uuid) TO authenticated;

CREATE FUNCTION public.upsert_pdv_screensaver_media(p_tenant uuid, p_id uuid, p_asset uuid, p_duration_seconds int, p_active boolean, p_starts_at timestamptz, p_ends_at timestamptz, p_title text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE a public.marketing_media_assets; n int;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 PERFORM 1 FROM public.tenants WHERE id=p_tenant FOR UPDATE;

 IF NOT public._rate_limit_hit('pdv_screensaver',public._sha256_hex(auth.uid()::text),p_tenant,60,60)
 THEN RAISE EXCEPTION 'RATE_LIMITED: Aguarde antes de tentar novamente.'; END IF;
 IF p_id IS NOT NULL AND NOT EXISTS(SELECT FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant AND id=p_id)
 THEN RAISE EXCEPTION 'NOT_FOUND: Item não encontrado.'; END IF;
 SELECT * INTO a FROM public.marketing_media_assets WHERE tenant_id=p_tenant AND id=p_asset
 AND kind='CREATIVE' AND status='PUBLISHED' AND public_path IS NOT NULL FOR SHARE;
 IF NOT FOUND OR a.size_bytes IS NULL OR p_active IS NULL OR length(p_title)>60 OR p_ends_at<=p_starts_at
 OR (a.media_type='VIDEO' AND (a.duration_seconds IS NULL OR a.duration_seconds>60 OR a.size_bytes>31457280))
 OR (a.media_type='IMAGE' AND (a.size_bytes>5242880 OR p_duration_seconds IS NULL OR p_duration_seconds NOT BETWEEN 3 AND 30))
 THEN RAISE EXCEPTION 'INVALID_INPUT: Confira a publicação, o tamanho, a duração e a validade da mídia.'; END IF;
 IF a.media_type='VIDEO' THEN p_duration_seconds:=NULL; END IF;
 IF p_id IS NULL THEN
 SELECT count(*) INTO n FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant;
 IF n>=10 THEN RAISE EXCEPTION 'LIMIT_REACHED: A loja já tem dez itens.'; END IF;
 -- Uma exclusão em cascata do N3 pode deixar lacunas.
 WITH ranked AS (
 SELECT id,row_number() OVER(ORDER BY position)-1 AS pos FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant)
 UPDATE public.pdv_screensaver_media m SET position=r.pos,updated_at=now()
 FROM ranked r WHERE m.id=r.id AND m.position<>r.pos;
 INSERT INTO public.pdv_screensaver_media(tenant_id,asset_id,position,media_type,duration_seconds,active,starts_at,ends_at,title,created_by)
 VALUES(p_tenant,p_asset,n,a.media_type,p_duration_seconds,p_active,p_starts_at,p_ends_at,p_title,auth.uid());
 ELSE
 UPDATE public.pdv_screensaver_media SET asset_id=p_asset,media_type=a.media_type,duration_seconds=p_duration_seconds,
 active=p_active,starts_at=p_starts_at,ends_at=p_ends_at,title=p_title,updated_at=now()
 WHERE tenant_id=p_tenant AND id=p_id;
 END IF;
 RETURN public.list_pdv_screensaver_media_admin(p_tenant);
END $$;
REVOKE ALL ON FUNCTION public.upsert_pdv_screensaver_media(uuid,uuid,uuid,int,boolean,timestamptz,timestamptz,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.upsert_pdv_screensaver_media(uuid,uuid,uuid,int,boolean,timestamptz,timestamptz,text) TO authenticated;

CREATE FUNCTION public.reorder_pdv_screensaver_media(p_tenant uuid, p_ids uuid[]) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 PERFORM 1 FROM public.tenants WHERE id=p_tenant FOR UPDATE;
 IF p_ids IS NULL OR cardinality(p_ids)<>(SELECT count(*) FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant)
 OR cardinality(p_ids)<>(SELECT count(*) FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant AND id=ANY(p_ids))
 THEN RAISE EXCEPTION 'INVALID_INPUT: Envie todos os itens da loja uma única vez.'; END IF;
 UPDATE public.pdv_screensaver_media m SET position=r.pos-1,updated_at=now()
 FROM unnest(p_ids) WITH ORDINALITY r(id,pos) WHERE m.tenant_id=p_tenant AND m.id=r.id;
 RETURN public.list_pdv_screensaver_media_admin(p_tenant);
END $$;
REVOKE ALL ON FUNCTION public.reorder_pdv_screensaver_media(uuid,uuid[]) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reorder_pdv_screensaver_media(uuid,uuid[]) TO authenticated;

CREATE FUNCTION public.delete_pdv_screensaver_media(p_tenant uuid, p_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 PERFORM 1 FROM public.tenants WHERE id=p_tenant FOR UPDATE;
 DELETE FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant AND id=p_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Item não encontrado.'; END IF;
 WITH ranked AS (
 SELECT id,row_number() OVER(ORDER BY position)-1 AS pos FROM public.pdv_screensaver_media WHERE tenant_id=p_tenant)
 UPDATE public.pdv_screensaver_media m SET position=r.pos,updated_at=now()
 FROM ranked r WHERE m.id=r.id AND m.position<>r.pos;
 RETURN public.list_pdv_screensaver_media_admin(p_tenant);
END $$;
REVOKE ALL ON FUNCTION public.delete_pdv_screensaver_media(uuid,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delete_pdv_screensaver_media(uuid,uuid) TO authenticated;
DO $$
DECLARE tbl regclass:='public.pdv_screensaver_media';
BEGIN
 INSERT INTO private.pdv_e10_restore VALUES ((SELECT md5(string_agg(pg_get_functiondef(oid)||coalesce(proacl::text,''),'' ORDER BY oid))
 FROM pg_proc WHERE oid IN (
 'public.get_pdv_screensaver(uuid)'::regprocedure,
 'public.list_pdv_screensaver_media_admin(uuid)'::regprocedure,
 'public.upsert_pdv_screensaver_media(uuid,uuid,uuid,int,boolean,timestamptz,timestamptz,text)'::regprocedure,
 'public.reorder_pdv_screensaver_media(uuid,uuid[])'::regprocedure,
 'public.delete_pdv_screensaver_media(uuid,uuid)'::regprocedure))
 || (SELECT md5(row(relacl,relrowsecurity,relforcerowsecurity,relowner)::text) FROM pg_class WHERE oid=tbl)
 || (SELECT md5(string_agg(row(attname,atttypid,attnotnull,attnum,attacl,atttypmod,attidentity,attgenerated)::text,',' ORDER BY attnum))
 FROM pg_attribute WHERE attrelid=tbl AND attnum>0)
 || (SELECT md5(string_agg(pg_get_constraintdef(oid),',' ORDER BY oid)) FROM pg_constraint WHERE conrelid=tbl)
 || (SELECT md5(string_agg(pg_get_triggerdef(oid),',' ORDER BY oid)) FROM pg_trigger WHERE tgrelid=tbl AND NOT tgisinternal)
 || (SELECT md5(string_agg(pg_get_expr(adbin,adrelid),',' ORDER BY adnum)) FROM pg_attrdef WHERE adrelid=tbl)
 || (SELECT md5(string_agg(pg_get_indexdef(indexrelid),',' ORDER BY indexrelid)) FROM pg_index WHERE indrelid=tbl));
END $$;
COMMIT;
