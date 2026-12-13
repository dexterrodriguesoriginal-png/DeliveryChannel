BEGIN;
SET LOCAL lock_timeout='5s';
DO $$ BEGIN
 IF (SELECT count(*) FROM private.pdv_e22_restore g JOIN pg_proc p ON p.oid=to_regprocedure(g.signature)
 WHERE g.digest=md5(pg_get_functiondef(to_regprocedure(g.signature))||p.proacl::text))<>2 THEN
 RAISE EXCEPTION 'PRECONDITION_FAILED: E22 drift'; END IF;
END $$;
DROP FUNCTION public.pdv_display_publish(text,jsonb),public.pdv_display_poll(text,bigint);
DROP TABLE public.pdv_display_state,private.pdv_e22_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
