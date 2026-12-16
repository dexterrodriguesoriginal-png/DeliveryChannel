BEGIN;
SET LOCAL lock_timeout = '5s';
DO $restore$
DECLARE r record;
BEGIN
 IF to_regclass('private.pdv_e30b_restore') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
 IF (SELECT count(*) FROM private.pdv_e30b_restore)<>7 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
 FOR r IN SELECT * FROM private.pdv_e30b_restore LOOP
  IF md5(replace(pg_get_functiondef(to_regprocedure(r.signature)),chr(13),'')) IS DISTINCT FROM r.applied_md5
  THEN RAISE EXCEPTION 'PRECONDITION_FAILED: %',r.signature; END IF;
  EXECUTE r.original;
  IF pg_get_functiondef(to_regprocedure(r.signature)) IS DISTINCT FROM r.original
  THEN RAISE EXCEPTION 'RESTORE_FAILED: %',r.signature; END IF;
 END LOOP;
END
$restore$;
DROP FUNCTION private.pdv_platform_release(uuid,boolean,text);
DROP FUNCTION private._pdv_setup_require(uuid,text);
DROP FUNCTION private._pdv_setup_allowed(uuid);
DROP TABLE private.pdv_e30b_restore;
NOTIFY pgrst, 'reload schema';
COMMIT;
