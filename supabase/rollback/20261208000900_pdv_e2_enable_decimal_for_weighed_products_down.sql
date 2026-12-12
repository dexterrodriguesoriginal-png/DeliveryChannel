BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

DO $restore$
DECLARE f record;
BEGIN

  LOCK TABLE public.order_items IN SHARE ROW EXCLUSIVE MODE;
  IF EXISTS (SELECT FROM public.order_items WHERE quantity <> trunc(quantity)) THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: fractional order item quantities exist';
  END IF;
  FOR f IN SELECT * FROM private.pdv_e2_step_9_restore LOOP
    IF pg_get_functiondef(to_regprocedure(f.signature)) IS DISTINCT FROM f.applied_definition THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: definition of % changed since E2', f.signature;
    END IF;
    EXECUTE f.definition;
  END LOOP;
END;
$restore$;
DROP TABLE private.pdv_e2_step_9_restore;
COMMIT;
