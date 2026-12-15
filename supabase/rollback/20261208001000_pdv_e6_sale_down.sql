BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

LOCK TABLE public.pdv_sale_payments, public.order_items, public.store_role_permissions IN ACCESS EXCLUSIVE MODE;
DO $rollback$
DECLARE saved private.pdv_e6_permissions_restore;
BEGIN
    SELECT * INTO saved FROM private.pdv_e6_permissions_restore;
    IF saved.patched IS DISTINCT FROM pg_get_functiondef('public._store_role_defaults(text)'::regprocedure)
       OR EXISTS (SELECT FROM private.pdv_e6_receipts)
       OR EXISTS (SELECT FROM public.pdv_sale_payments)
       OR EXISTS (SELECT FROM public.order_items WHERE unit_cost IS NOT NULL)
       OR EXISTS (SELECT FROM public.store_role_permissions WHERE permission IN ('pdv_sell','pdv_discount','pdv_price_override')) THEN
        RAISE EXCEPTION 'ROLLBACK_REFUSED: há dados da E6 ou alteração posterior nas permissões.';
    END IF;
    EXECUTE saved.original;
END $rollback$;
ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check,
    ADD CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text])));
DROP FUNCTION public.pos_sale_v3(text,jsonb,jsonb,uuid,text,text,uuid,text,text);
DROP TABLE public.pdv_sale_payments;
DROP FUNCTION public._pdv_sale_payments_immutable();
DROP TABLE private.pdv_e6_receipts, private.pdv_e6_permissions_restore;
DROP TRIGGER pdv_sale_cost ON public.order_items;
DROP FUNCTION public._pdv_sale_cost();
ALTER TABLE public.order_items DROP COLUMN unit_cost;
NOTIFY pgrst, 'reload schema';
COMMIT;
