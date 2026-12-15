BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
DECLARE def text;
BEGIN
 IF to_regclass('private.pdv_e30_restore') IS NULL THEN RAISE EXCEPTION 'ROLLBACK_REFUSED'; END IF;
 IF (SELECT count(*) FROM private.pdv_e30_restore r JOIN pg_proc p ON p.oid=to_regprocedure(r.signature)
     WHERE r.digest=md5(pg_get_functiondef(to_regprocedure(r.signature))||coalesce(p.proacl::text,'')))<>6 THEN
  RAISE EXCEPTION 'ROLLBACK_REFUSED: definição ou ACL divergente';
 END IF;
 FOR def IN SELECT original FROM private.pdv_e30_restore WHERE original IS NOT NULL LOOP EXECUTE def; END LOOP;
END $$;
DROP FUNCTION public.pdv_set_v2(uuid,boolean);
DROP FUNCTION public.pdv_migration_checklist(uuid);
DROP FUNCTION private._pdv_v2_allowlisted(uuid);
DROP TABLE private.pdv_v2_allowlist, private.pdv_e30_restore;
NOTIFY pgrst,'reload schema';
COMMIT;
