BEGIN;
SET LOCAL lock_timeout='5s';
DO $$ BEGIN
 IF to_regclass('private.pdv_e21_restore') IS NULL OR to_regclass('private.pdv_e22_restore') IS NOT NULL
 OR to_regclass('public.pdv_display_state') IS NOT NULL
 OR to_regprocedure('public.pdv_display_publish(text,jsonb)') IS NOT NULL
 OR to_regprocedure('public.pdv_display_poll(text,bigint)') IS NOT NULL
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $$;
CREATE TABLE public.pdv_display_state(
 register_id uuid PRIMARY KEY REFERENCES public.pdv_registers(id) ON DELETE CASCADE,
 tenant_id uuid NOT NULL, seq bigint NOT NULL, state jsonb NOT NULL CHECK(octet_length(state::text)<=16384),
 updated_at timestamptz NOT NULL DEFAULT now());
ALTER TABLE public.pdv_display_state ENABLE ROW LEVEL SECURITY;
CREATE TABLE private.pdv_e22_restore(signature text PRIMARY KEY, digest text NOT NULL);
REVOKE ALL ON public.pdv_display_state,private.pdv_e22_restore FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.pdv_display_publish(p_device_token text,p_state jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.pdv_cash_sessions; d public.pdv_devices; m text:=p_state->>'mode';
 v jsonb; items jsonb:='[]'; i jsonb; p jsonb:=p_state->'pix'; n bigint;
 denied constant jsonb:='{"ok":false}';
BEGIN
 d:=public._pdv_device_by_token(p_device_token);
 IF d.id IS NULL OR d.kind<>'POS' OR NOT EXISTS(SELECT FROM public.pdv_registers
 WHERE id=d.register_id AND tenant_id=d.tenant_id AND active AND customer_display_enabled)
 THEN RETURN denied; END IF;
 IF NOT public._rate_limit_hit('pdv_display_publish',d.id::text,d.tenant_id,240,60) THEN RETURN denied; END IF;
 -- Retém o resultado da autorização, liberando o lock e a cota compartilhada do caixa.
 BEGIN
  s:=public._pdv_cash_lock(p_device_token,'pdv_sell');
  RAISE SQLSTATE 'Z2201';
 EXCEPTION WHEN SQLSTATE 'Z2201' THEN NULL;
 WHEN OTHERS THEN RETURN denied;
 END;
 IF s.register_id IS DISTINCT FROM d.register_id OR s.tenant_id IS DISTINCT FROM d.tenant_id
 OR m IS NULL OR m NOT IN ('SALE','IDLE','PIX','PAID','THANKS') THEN RETURN denied; END IF;
 v:=jsonb_build_object('mode',m);
 IF m='SALE' THEN
  FOR i IN SELECT value FROM jsonb_array_elements(p_state->'items') LIMIT 60 LOOP
   IF jsonb_typeof(i->'name') IS DISTINCT FROM 'string' THEN RETURN denied; END IF;
   items:=items||jsonb_build_object('name',left(i->>'name',80),
    'quantity',round((i->>'quantity')::numeric,3),'unit',CASE WHEN jsonb_typeof(i->'unit')='string' THEN left(i->>'unit',10) END,
    'unit_price',round((i->>'unit_price')::numeric,2),'total',round((i->>'total')::numeric,2),
    'photo',CASE WHEN length(i->>'photo')<=500 AND i->>'photo' ~ '^https://[^[:space:]/]+(/[^[:space:]]*)?$' THEN i->>'photo' END);
  END LOOP;
  IF items='[]' THEN RETURN denied; END IF;
  v:=v||jsonb_build_object('items',items,'current',least(jsonb_array_length(items)-1,greatest(0,(p_state->>'current')::int)),
   'subtotal',round((p_state->>'subtotal')::numeric,2),'discount',round((p_state->>'discount')::numeric,2),
   'total',round((p_state->>'total')::numeric,2));
 ELSIF m='PIX' THEN
  IF coalesce(p->>'status','') NOT IN ('PENDING','PAID','EXPIRED') OR jsonb_typeof(p->'brcode') IS DISTINCT FROM 'string'
    OR length(p->>'brcode') NOT BETWEEN 1 AND 512 THEN RETURN denied; END IF;
  v:=v||jsonb_build_object('pix',jsonb_build_object('brcode',p->>'brcode','amount',round((p->>'amount')::numeric,2),
    'expires_at',(p->>'expires_at')::timestamptz,'status',p->>'status'));
 END IF;
 IF octet_length(v::text)>16384 THEN RETURN denied; END IF;
 INSERT INTO public.pdv_display_state AS old(register_id,tenant_id,seq,state)
 VALUES(d.register_id,d.tenant_id,1,v) ON CONFLICT(register_id) DO UPDATE
 SET seq=old.seq+1,state=excluded.state,tenant_id=excluded.tenant_id,updated_at=now() RETURNING seq INTO n;
 RETURN jsonb_build_object('ok',true,'seq',n);
EXCEPTION WHEN data_exception THEN RETURN denied;
END $$;

CREATE FUNCTION public.pdv_display_poll(p_device_token text,p_since bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE d public.pdv_devices:=public._pdv_device_by_token(p_device_token);
 r public.pdv_display_state; result jsonb; media jsonb; overrides jsonb;
BEGIN
 IF d.id IS NULL OR d.kind<>'CUSTOMER_DISPLAY' THEN RAISE EXCEPTION 'DEVICE_NOT_PAIRED'; END IF;
 IF NOT public._pdv_v2_enabled(d.tenant_id) THEN RAISE EXCEPTION 'PDV_V2_DISABLED'; END IF;
 IF NOT EXISTS(SELECT FROM public.pdv_registers WHERE id=d.register_id AND tenant_id=d.tenant_id AND active AND customer_display_enabled)
 THEN RAISE EXCEPTION 'DISPLAY_DISABLED'; END IF;
 IF NOT public._rate_limit_hit('pdv_display_poll',d.id::text,d.tenant_id,120,60) THEN RETURN '{"error":"RATE_LIMITED"}'; END IF;
 UPDATE public.pdv_devices SET last_seen_at=now() WHERE id=d.id AND (last_seen_at IS NULL OR last_seen_at<now()-interval '60 seconds');
 SELECT * INTO r FROM public.pdv_display_state WHERE register_id=d.register_id AND tenant_id=d.tenant_id;
 IF r.seq IS NULL OR r.updated_at<now()-interval '3 minutes' THEN
  r.seq:=0; r.state:='{"mode":"IDLE"}';
 END IF;
 result:=jsonb_build_object('seq',r.seq);
 IF p_since IS DISTINCT FROM r.seq THEN result:=result||jsonb_build_object('state',r.state); END IF;
 IF p_since IS NULL THEN
 SELECT published->'overrides' INTO overrides FROM public.tenant_pdv_design WHERE tenant_id=d.tenant_id;
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
 'id',m.id,'media_type',m.media_type,'url','/storage/v1/object/public/marketing-public/'||a.public_path,
 'duration_seconds',m.duration_seconds,'position',m.position,'width_px',a.width_px,'height_px',a.height_px,
 'video_seconds',a.duration_seconds,'ends_at',m.ends_at) ORDER BY m.position),'[]'::jsonb))
 INTO media FROM public.pdv_screensaver_media m JOIN public.marketing_media_assets a
 ON (a.tenant_id,a.id)=(m.tenant_id,m.asset_id) WHERE m.tenant_id=d.tenant_id
 AND m.active AND (m.starts_at IS NULL OR m.starts_at<=now()) AND (m.ends_at IS NULL OR m.ends_at>now())
 AND a.status='PUBLISHED' AND a.kind='CREATIVE' AND a.public_path IS NOT NULL;
 result:=result||media||jsonb_build_object('design',jsonb_build_object('schema_version',1,'model_id','classico',
 'overrides',jsonb_strip_nulls(jsonb_build_object('colors',overrides->'colors','brand',overrides->'brand','screensaver',overrides->'screensaver'))));
 END IF;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.pdv_display_publish(text,jsonb),public.pdv_display_poll(text,bigint) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.pdv_display_publish(text,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pdv_display_poll(text,bigint) TO anon,authenticated;
INSERT INTO private.pdv_e22_restore
 SELECT 'public.'||proname||'('||oidvectortypes(proargtypes)||')',md5(pg_get_functiondef(oid)||proacl::text) FROM pg_proc
 WHERE oid IN ('public.pdv_display_publish(text,jsonb)'::regprocedure,'public.pdv_display_poll(text,bigint)'::regprocedure);
NOTIFY pgrst,'reload schema';
COMMIT;
