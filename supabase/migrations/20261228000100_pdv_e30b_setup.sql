BEGIN;
SET LOCAL lock_timeout = '5s';
DO $guard$
BEGIN
 IF to_regclass('private.pdv_e31_restore') IS NULL
 OR to_regclass('private.pdv_v2_allowlist') IS NULL
 OR to_regclass('private.pdv_e30b_restore') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='private'::regnamespace
            AND proname IN ('_pdv_setup_allowed','_pdv_setup_require','pdv_platform_release'))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END
$guard$;

CREATE TABLE private.pdv_e30b_restore (
 signature text PRIMARY KEY, original text NOT NULL, applied_md5 text NOT NULL
);
ALTER TABLE private.pdv_e30b_restore ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.pdv_e30b_restore FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private._pdv_setup_allowed(t uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT public._pdv_v2_enabled(t) OR (
   private._pdv_v2_allowlisted(t) AND EXISTS (
     SELECT FROM public.tenant_modules m JOIN public.tenants s ON s.id=m.tenant_id
     WHERE m.tenant_id=t AND m.module_key='pos' AND m.enabled AND s.status='ACTIVE'
   )
 )
$$;

CREATE FUNCTION private._pdv_setup_require(t uuid, perm text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT public._store_user_permission(auth.uid(),t,perm) THEN
  RAISE EXCEPTION 'FORBIDDEN: Você não tem acesso a este caixa.';
 END IF;
 IF NOT private._pdv_setup_allowed(t) THEN
  RAISE EXCEPTION 'PDV_V2_NOT_RELEASED: o PDV novo ainda não foi liberado para sua loja.';
 END IF;
END
$$;

CREATE FUNCTION private.pdv_platform_release(p_tenant uuid, p_allowed boolean, p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE was_allowed boolean;
BEGIN
 IF p_allowed IS NULL OR p_tenant IS NULL THEN RAISE EXCEPTION 'INVALID_INPUT'; END IF;
 PERFORM FROM public.tenants WHERE id=p_tenant AND (NOT p_allowed OR status='ACTIVE') FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'TENANT_UNAVAILABLE'; END IF;
 -- Same module lock as pdv_set_v2. Check open sessions only after acquiring it.
 PERFORM FROM public.tenant_modules WHERE tenant_id=p_tenant AND module_key='pos' FOR UPDATE;
 was_allowed := private._pdv_v2_allowlisted(p_tenant);
 IF p_allowed THEN
  INSERT INTO private.pdv_v2_allowlist AS a(tenant_id,note) VALUES(p_tenant,p_note)
  ON CONFLICT (tenant_id) DO UPDATE SET note=excluded.note WHERE a.note IS DISTINCT FROM excluded.note;
 ELSE
  IF EXISTS (SELECT FROM public.pdv_cash_sessions WHERE tenant_id=p_tenant AND status='OPEN')
  THEN RAISE EXCEPTION 'CASH_SESSION_OPEN'; END IF;
  DELETE FROM private.pdv_v2_allowlist WHERE tenant_id=p_tenant;
  UPDATE public.tenant_modules SET config=config-'pdv_v2', updated_at=now(), updated_by=NULL
   WHERE tenant_id=p_tenant AND module_key='pos' AND jsonb_typeof(config)='object' AND config ? 'pdv_v2';
 END IF;
 PERFORM public.log_audit_event('PDV_V2_RELEASE','tenant_modules','Liberação do PDV novo','pos',
   was_allowed::text,p_allowed::text,p_tenant);
 RETURN jsonb_build_object('allowlisted',p_allowed,'enabled',public._pdv_v2_enabled(p_tenant));
END
$$;
REVOKE ALL ON FUNCTION private._pdv_setup_allowed(uuid), private._pdv_setup_require(uuid,text),
 private.pdv_platform_release(uuid,boolean,text) FROM PUBLIC, anon, authenticated, service_role;

DO $patch$
DECLARE r record; original_def text; patched text;
BEGIN
 FOR r IN SELECT * FROM (VALUES
    ('public._pdv_design_require(uuid,boolean)', 'e9c30d19355f4984c1ee8cc9ef79b5bf'),
    ('public._pdv_require_manager(uuid)', 'a7a3a0e176b3536de9352b2a6b28280d'),
    ('public.pdv_get_cash_settings(uuid)', '27682e976557412281abfdb8b2a3026a'),
    ('public.pdv_get_scale_settings(uuid)', '96b28cb5a40db38e64b597d98b64aa06'),
    ('public.pdv_redeem_pairing_code(text,text,text)', 'a28dc5b7879e6969dc94e6cbd537538a'),
    ('public.pdv_save_cash_settings(uuid,jsonb)', '40dcfc89feab6f4b051714f0736d9e8a'),
    ('public.pdv_save_scale_settings(uuid,jsonb)', '8f85dd795ad41311b43320816d6a69ce')
 ) AS targets(sig,expected) LOOP
  original_def := pg_get_functiondef(to_regprocedure(r.sig));
  IF md5(replace(original_def,chr(13),'')) IS DISTINCT FROM r.expected THEN
   RAISE EXCEPTION 'PRECONDITION_FAILED: %',r.sig;
  END IF;
  IF r.sig='public._pdv_design_require(uuid,boolean)' THEN
   patched := replace(original_def,'IF public._pdv_v2_enabled(t) IS NOT TRUE THEN',
    $body$IF selling IS FALSE THEN
  IF NOT private._pdv_setup_allowed(t) THEN
   RAISE EXCEPTION 'PDV_V2_NOT_RELEASED: o PDV novo ainda não foi liberado para sua loja.';
  END IF;
 ELSIF public._pdv_v2_enabled(t) IS NOT TRUE THEN$body$);
  ELSE
   patched := replace(original_def,'public._pdv_e17_require(','private._pdv_setup_require(');
   patched := replace(patched,'public._pdv_v2_enabled(','private._pdv_setup_allowed(');
   patched := replace(patched,'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.',
    'PDV_V2_NOT_RELEASED: o PDV novo ainda não foi liberado para sua loja.');
  END IF;
  IF patched=original_def THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',r.sig; END IF;
  EXECUTE patched;
  INSERT INTO private.pdv_e30b_restore VALUES
   (r.sig,original_def,md5(replace(pg_get_functiondef(r.sig::regprocedure),chr(13),'')));
 END LOOP;
END
$patch$;
NOTIFY pgrst, 'reload schema';
COMMIT;
