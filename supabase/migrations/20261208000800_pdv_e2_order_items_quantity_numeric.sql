BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

LOCK TABLE public.order_items IN ACCESS EXCLUSIVE MODE;
DO $guard$
DECLARE
  quantity_column smallint;
  table_oid oid := 'public.order_items'::regclass;
BEGIN
  SELECT attnum INTO quantity_column FROM pg_attribute
  WHERE attrelid = table_oid AND attname = 'quantity' AND atttypid = 'integer'::regtype AND NOT attisdropped;
  IF quantity_column IS NULL
    OR to_regclass('public.menu_best_sellers_items_idx') IS NULL
    OR NOT EXISTS (SELECT FROM pg_constraint WHERE conrelid = table_oid
                   AND conname = 'order_items_quantity_check' AND contype = 'c') THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: unexpected order_items quantity, constraint or index';
  END IF;
  IF EXISTS (
    SELECT FROM pg_depend d
    WHERE d.refclassid = 'pg_class'::regclass AND d.refobjid = table_oid AND d.refobjsubid = quantity_column
      AND NOT (
        (d.classid = 'pg_class'::regclass AND d.objid = 'public.menu_best_sellers_items_idx'::regclass)
        OR (d.classid = 'pg_constraint'::regclass AND EXISTS (
          SELECT FROM pg_constraint c WHERE c.oid = d.objid AND c.conrelid = table_oid
            AND (c.conname = 'order_items_quantity_check' OR c.contype = 'n')
        ))
      )
  ) THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: unexpected dependency on order_items.quantity';
  END IF;
END;
$guard$;

-- Rewrites order_items and rebuilds its indexes under ACCESS EXCLUSIVE.
-- Re-create the check from its source text so a rollback restores the exact original definition
-- (ALTER TYPE alone would leave CHECK (((quantity)::numeric > (0)::numeric)) after a round trip).
ALTER TABLE public.order_items
  DROP CONSTRAINT order_items_quantity_check,
  ALTER COLUMN quantity TYPE numeric(14,3) USING quantity::numeric(14,3),
  ADD CONSTRAINT order_items_quantity_check CHECK (quantity > 0);
COMMIT;
