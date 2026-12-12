BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

LOCK TABLE public.order_items IN ACCESS EXCLUSIVE MODE;
DO $guard$
BEGIN
  IF EXISTS (SELECT FROM public.order_items WHERE quantity <> trunc(quantity)
             OR quantity NOT BETWEEN -2147483648 AND 2147483647) THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: order_items.quantity cannot be represented as integer';
  END IF;
  IF to_regclass('private.pdv_e2_step_9_restore') IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: roll back weighed sales before restoring integer quantity';
  END IF;
END;
$guard$;
ALTER TABLE public.order_items
  DROP CONSTRAINT order_items_quantity_check,
  ALTER COLUMN quantity TYPE integer USING quantity::integer,
  ADD CONSTRAINT order_items_quantity_check CHECK (quantity > 0);
COMMIT;
