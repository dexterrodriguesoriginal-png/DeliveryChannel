BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

CREATE FUNCTION pg_temp.pdv_e2_recreate(p_signature text, p_definition text)
RETURNS void LANGUAGE plpgsql AS $body$
DECLARE
  original record;
  entry record;
  recipient text;
BEGIN
  SELECT proowner, proacl INTO STRICT original FROM pg_proc WHERE oid = p_signature::regprocedure;
  IF original.proowner <> current_user::regrole THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: run as owner of %', p_signature;
  END IF;
  EXECUTE format('DROP FUNCTION %s', p_signature);
  EXECUTE p_definition;
  IF (SELECT proacl FROM pg_proc WHERE oid = p_signature::regprocedure) IS NOT DISTINCT FROM original.proacl THEN
    RETURN;
  END IF;
  FOR entry IN
    SELECT DISTINCT grantee FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner)))
    WHERE p.oid = p_signature::regprocedure
  LOOP
    recipient := CASE WHEN entry.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(entry.grantee::regrole::text) END;
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %s', p_signature, recipient);
  END LOOP;
  FOR entry IN SELECT * FROM aclexplode(coalesce(original.proacl, acldefault('f', original.proowner)))
  LOOP
    IF entry.grantor <> original.proowner THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: unexpected grantor on %', p_signature;
    END IF;
    recipient := CASE WHEN entry.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(entry.grantee::regrole::text) END;
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %s%s', p_signature, recipient,
      CASE WHEN entry.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
  IF (SELECT proacl FROM pg_proc WHERE oid = p_signature::regprocedure) IS DISTINCT FROM original.proacl THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: could not preserve ACL of %', p_signature;
  END IF;
END;
$body$;

DO $restore$
DECLARE f record;
BEGIN
  IF (SELECT format_type(atttypid, atttypmod) FROM pg_attribute
      WHERE attrelid = 'public.order_items'::regclass AND attname = 'quantity' AND NOT attisdropped)
      IS DISTINCT FROM 'integer' THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: roll back 20261208000800 (integer order_items.quantity) before restoring E2 functions';
  END IF;
  FOR f IN SELECT * FROM private.pdv_e2_step_7_restore LOOP
    IF pg_get_functiondef(to_regprocedure(f.signature)) IS DISTINCT FROM f.applied_definition THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: definition of % changed since E2', f.signature;
    END IF;
    IF split_part(f.signature, '(', 1) IN ('public._price_items', 'public._resolve_promotional_terms') THEN
      PERFORM pg_temp.pdv_e2_recreate(f.signature, f.definition);
    ELSE
      EXECUTE f.definition;
    END IF;

    IF f.signature LIKE 'private.antibot_%' THEN
      UPDATE private.antibot_originals
         SET definition = replace(definition, split_part(f.applied_definition, '$function$', 2),
                                              split_part(f.definition, '$function$', 2))
       WHERE split_part(private_signature, '(', 1) = split_part(f.signature, '(', 1)
         AND strpos(definition, split_part(f.applied_definition, '$function$', 2)) > 0;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'PRECONDITION_FAILED: antibot snapshot for %', f.signature;
      END IF;
    END IF;
  END LOOP;
END;
$restore$;
DROP TABLE private.pdv_e2_step_7_restore;
DROP FUNCTION pg_temp.pdv_e2_recreate(text, text);
COMMIT;
