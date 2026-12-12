BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL search_path=pg_catalog;
DO $$
BEGIN
 IF to_regprocedure('public._store_role_defaults(text)') IS NULL
 OR to_regprocedure('public._channel_contrast(text,text)') IS NULL
 OR to_regprocedure('public._pdv_v2_enabled(uuid)') IS NULL
 OR to_regprocedure('public._store_tool_enabled(uuid,text)') IS NULL
 OR to_regprocedure('public.has_store_permission(uuid,text)') IS NULL
 OR to_regprocedure('public._rate_limit_hit(text,text,uuid,integer,integer)') IS NULL
 OR to_regclass('public.tenant_pdv_design') IS NOT NULL THEN
  RAISE EXCEPTION 'PRECONDITION_FAILED: confira as dependências da E9.';
 END IF;
END $$;

LOCK TABLE public.store_role_permissions IN ACCESS EXCLUSIVE MODE;
CREATE TABLE private.pdv_e9_restore(original text NOT NULL, fingerprint text);
REVOKE ALL ON private.pdv_e9_restore FROM PUBLIC, anon, authenticated, service_role;
DO $$
DECLARE
 original text := pg_get_functiondef('public._store_role_defaults(text)'::regprocedure);
 normalized text := replace(original,E'\r','');
BEGIN
 IF md5(normalized) <> '7d4d526f651cbcd050dd55f856c5da3d'
 OR (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.store_role_permissions'::regclass
 AND conname='store_role_permissions_permission_check') IS DISTINCT FROM $expected$CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text])))$expected$ THEN
  RAISE EXCEPTION 'PRECONDITION_FAILED: permissões diferentes da E9.';
 END IF;
 INSERT INTO private.pdv_e9_restore(original) VALUES(original);
 -- Só OWNER e MANAGER terminam em pdv_price_override nesta definição.
 EXECUTE replace(normalized,$a$'pdv_price_override']$a$,$b$'pdv_price_override','pdv_manage_design']$b$);
END $$;
ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check,
 ADD CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text])));

CREATE TABLE public.tenant_pdv_design(
 tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
 published jsonb NOT NULL CHECK(octet_length(published::text)<=16384),
 draft jsonb CHECK(octet_length(draft::text)<=16384),
 version int NOT NULL DEFAULT 1 CHECK(version>0),
 updated_by uuid, updated_at timestamptz, published_by uuid, published_at timestamptz
);
ALTER TABLE public.tenant_pdv_design ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tenant_pdv_design FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._pdv_design_default() RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=''
AS $$
BEGIN RETURN $model${
  "layout": {
    "shell": "TOP_TABS",
    "order_side": "RIGHT",
    "catalog": "GRID",
    "categories": "TABS_TOP",
    "total": "ORDER_FOOTER",
    "fkeys": "BAR",
    "rest_panel": "LOGO",
    "density": "COMFORT",
    "grid_columns": 4
  },
  "shape": { "radius": 24, "tile": "CARD", "elevation": 1, "borders": true },
  "type": { "family": "inherit", "scale": 1, "total_size": 4.6, "numeric": "TABULAR" },
  "colors": {
    "mode": "DARK",
    "background": "#030916",
    "panel": "#0e1b30",
    "text": "#ffffff",
    "muted": "#c2cede",
    "primary": "#baf0dc",
    "primaryText": "#050e20",
    "danger": "#462d19",
    "dangerText": "#ffe0ac",
    "accent": "#34d399",
    "accentText": "#050e20",
    "card": "#ffffff",
    "cardText": "#102034",
    "price": "#036044",
    "status": "#cad6eb",
    "success": "#6ee7b7"
  },
  "motion": "SUBTLE",
  "brand": { "logo": null, "logo_dark": null, "name": "", "tagline": "" },
  "screensaver": {
    "content": "LOGO",
    "timeout_seconds": 30,
    "after_sale_seconds": 5,
    "sound": "MUTED",
    "volume": 50,
    "logo": { "show_name": true, "show_tagline": true, "motion": "FLOAT" },
    "images": { "image_seconds": 6, "shuffle": false, "show_logo_corner": true },
    "video": { "slide_id": null }
  }
}$model$::jsonb; END
$$;
REVOKE ALL ON FUNCTION public._pdv_design_default() FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._pdv_design_merge(base jsonb, patch jsonb, parent text) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=''
AS $$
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
$$;
REVOKE ALL ON FUNCTION public._pdv_design_merge(jsonb,jsonb,text) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._pdv_design_valid(doc jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=''
AS $$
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
$$;
REVOKE ALL ON FUNCTION public._pdv_design_valid(jsonb) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._pdv_design_require(t uuid, selling boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED: Entre para continuar.'; END IF;
 IF public._pdv_v2_enabled(t) IS NOT TRUE THEN RAISE EXCEPTION 'PDV_V2_DISABLED: PDV indisponível nesta loja.'; END IF;
 IF public._store_tool_enabled(t,'pos') IS NOT TRUE OR
 (public.has_store_permission(t,'pdv_manage_design') OR (selling AND public.has_store_permission(t,'pdv_sell'))) IS NOT TRUE
 THEN RAISE EXCEPTION 'FORBIDDEN: Você não tem permissão para acessar a aparência deste PDV.'; END IF;
END
$$;
REVOKE ALL ON FUNCTION public._pdv_design_require(uuid,boolean) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.get_pdv_design(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,true);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant;
 RETURN jsonb_build_object('version',coalesce(r.version,0),'design',coalesce(r.published,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb));
END
$$;
REVOKE ALL ON FUNCTION public.get_pdv_design(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_pdv_design(uuid) TO authenticated;

CREATE FUNCTION public.get_pdv_design_admin(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant;
 RETURN jsonb_build_object('version',coalesce(r.version,0),'draft',r.draft,'published',coalesce(r.published,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb));
END
$$;
REVOKE ALL ON FUNCTION public.get_pdv_design_admin(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_pdv_design_admin(uuid) TO authenticated;

CREATE FUNCTION public.save_pdv_design_draft(p_tenant uuid, p_doc jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 IF NOT public._rate_limit_hit('pdv_design',auth.uid()::text,p_tenant,60,60) THEN
  RAISE EXCEPTION 'RATE_LIMITED: Aguarde um minuto antes de salvar novamente.';
 END IF;
 IF NOT public._pdv_design_valid(p_doc) THEN RAISE EXCEPTION 'INVALID_INPUT: Confira os campos e o contraste da aparência.'; END IF;
 INSERT INTO public.tenant_pdv_design(tenant_id,published,draft,updated_by,updated_at)
 VALUES(p_tenant,'{"schema_version":1,"model_id":"classico","overrides":{}}'::jsonb,p_doc,auth.uid(),now())
 ON CONFLICT(tenant_id) DO UPDATE SET draft=p_doc,updated_by=auth.uid(),updated_at=now();
 RETURN public.get_pdv_design_admin(p_tenant);
END
$$;
REVOKE ALL ON FUNCTION public.save_pdv_design_draft(uuid,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.save_pdv_design_draft(uuid,jsonb) TO authenticated;

CREATE FUNCTION public.publish_pdv_design(p_tenant uuid, p_expected_version int DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 SELECT * INTO r FROM public.tenant_pdv_design WHERE tenant_id=p_tenant FOR UPDATE;
 IF r.draft IS NULL THEN RAISE EXCEPTION 'NO_DRAFT: Não há rascunho para publicar.'; END IF;
 IF p_expected_version <> r.version THEN RAISE EXCEPTION 'VERSION_CONFLICT: A aparência mudou. Recarregue antes de publicar.'; END IF;
 IF NOT public._pdv_design_valid(r.draft) THEN RAISE EXCEPTION 'INVALID_INPUT: Revise o rascunho.'; END IF;
 UPDATE public.tenant_pdv_design SET published=draft,draft=NULL,version=version+1,
 published_by=auth.uid(),published_at=now(),updated_by=auth.uid(),updated_at=now() WHERE tenant_id=p_tenant;
 RETURN public.get_pdv_design_admin(p_tenant);
END
$$;
REVOKE ALL ON FUNCTION public.publish_pdv_design(uuid,int) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.publish_pdv_design(uuid,int) TO authenticated;

CREATE FUNCTION public.discard_pdv_design_draft(p_tenant uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE r public.tenant_pdv_design;
BEGIN
 PERFORM public._pdv_design_require(p_tenant,false);
 UPDATE public.tenant_pdv_design SET draft=NULL,updated_by=auth.uid(),updated_at=now() WHERE tenant_id=p_tenant;
 RETURN public.get_pdv_design_admin(p_tenant);
END
$$;
REVOKE ALL ON FUNCTION public.discard_pdv_design_draft(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.discard_pdv_design_draft(uuid) TO authenticated;

UPDATE private.pdv_e9_restore SET fingerprint = (SELECT md5(string_agg(pg_get_functiondef(p.oid)||coalesce(p.proacl::text,''),'' ORDER BY p.oid))
 FROM pg_proc p WHERE p.oid IN (
 'public._pdv_design_default()'::regprocedure,
 'public._pdv_design_merge(jsonb,jsonb,text)'::regprocedure,
 'public._pdv_design_valid(jsonb)'::regprocedure,
 'public._pdv_design_require(uuid,boolean)'::regprocedure,
 'public.get_pdv_design(uuid)'::regprocedure,
 'public.get_pdv_design_admin(uuid)'::regprocedure,
 'public.save_pdv_design_draft(uuid,jsonb)'::regprocedure,
 'public.publish_pdv_design(uuid,int)'::regprocedure,
 'public.discard_pdv_design_draft(uuid)'::regprocedure,
 'public._store_role_defaults(text)'::regprocedure))
 || (SELECT md5(to_jsonb(c)::text) FROM information_schema.tables c WHERE table_schema='public' AND table_name='tenant_pdv_design')
 || (SELECT md5(string_agg(row(attname,atttypid,attnotnull,attnum)::text,',' ORDER BY attnum))
 FROM pg_attribute WHERE attrelid='public.tenant_pdv_design'::regclass AND attnum>0)
 || (SELECT md5(string_agg(pg_get_constraintdef(oid),',' ORDER BY oid)) FROM pg_constraint WHERE conrelid='public.tenant_pdv_design'::regclass);
COMMIT;
