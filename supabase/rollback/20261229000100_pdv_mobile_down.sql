BEGIN;
DO $$
DECLARE
 fn regprocedure := 'public.pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text)';
 saved private.pdv_mobile_restore;
BEGIN
 SELECT * INTO STRICT saved FROM private.pdv_mobile_restore;
 IF md5(replace(pg_get_functiondef(fn),E'\r','')) IS DISTINCT FROM saved.applied THEN RAISE EXCEPTION 'pos_sale_v3 changed'; END IF;
 EXECUTE saved.original;
 IF pg_get_functiondef(fn) IS DISTINCT FROM saved.original THEN RAISE EXCEPTION 'restore failed'; END IF;
END $$;
DROP FUNCTION public.pdv_mobile_settings(uuid,text,jsonb),public.pdv_mobile_today(text);
DROP TABLE private.pdv_mobile_config,private.pdv_mobile_restore;
COMMIT;
