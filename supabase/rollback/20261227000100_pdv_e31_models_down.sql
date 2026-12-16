BEGIN;
SET LOCAL lock_timeout='5s';
DO $restore$
DECLARE r record;
BEGIN
 IF to_regclass('private.pdv_e31_restore') IS NULL THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
 IF (SELECT count(*) FROM private.pdv_e31_restore)<>3 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
 FOR r IN SELECT * FROM private.pdv_e31_restore LOOP
  IF md5(pg_get_functiondef(to_regprocedure(r.signature))) IS DISTINCT FROM r.patched
  THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
  EXECUTE r.original;
  IF pg_get_functiondef(r.signature::regprocedure) IS DISTINCT FROM r.original
  THEN RAISE EXCEPTION 'RESTORE_FAILED'; END IF;
 END LOOP;
END $restore$;
DROP FUNCTION private._pdv_model_base(text);
DROP TABLE private.pdv_e31_restore;
COMMIT;
