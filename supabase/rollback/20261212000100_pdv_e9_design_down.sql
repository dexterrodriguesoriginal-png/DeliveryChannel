BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL search_path=pg_catalog;
LOCK TABLE public.store_role_permissions, public.tenant_pdv_design IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
 IF EXISTS(SELECT FROM public.tenant_pdv_design)
 OR EXISTS(SELECT FROM public.store_role_permissions WHERE permission='pdv_manage_design')
 OR EXISTS(SELECT FROM pg_policy WHERE polrelid='public.tenant_pdv_design'::regclass)
 OR EXISTS(SELECT FROM pg_class WHERE oid='public.tenant_pdv_design'::regclass AND NOT relrowsecurity)
 OR (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.store_role_permissions'::regclass
 AND conname='store_role_permissions_permission_check') IS DISTINCT FROM $expected$CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text, 'pdv_manage_design'::text])))$expected$
 OR (SELECT fingerprint FROM private.pdv_e9_restore) IS DISTINCT FROM ((SELECT md5(string_agg(pg_get_functiondef(p.oid)||coalesce(p.proacl::text,''),'' ORDER BY p.oid))
 FROM pg_proc p WHERE p.oid IN (
 'public._pdv_design_default()'::regprocedure,
 'public._pdv_design_merge(jsonb,jsonb,text)'::regprocedure,
 'public._pdv_design_valid(jsonb)'::regprocedure,
 'public._pdv_design_require(uuid,boolean)'::regprocedure,
 'public.get_pdv_design(uuid)'::regprocedure,
 'public.get_pdv_design_admin(uuid)'::regprocedure,
 'public.save_pdv_design_draft(uuid,jsonb)'::regprocedure,
 'public.publish_pdv_design(uuid,int)'::regprocedure,
 'public.discard_pdv_design_draft(uuid)'::regprocedure,
 'public._store_role_defaults(text)'::regprocedure))
 || (SELECT md5(to_jsonb(c)::text) FROM information_schema.tables c WHERE table_schema='public' AND table_name='tenant_pdv_design')
 || (SELECT md5(string_agg(row(attname,atttypid,attnotnull,attnum)::text,',' ORDER BY attnum))
 FROM pg_attribute WHERE attrelid='public.tenant_pdv_design'::regclass AND attnum>0)
 || (SELECT md5(string_agg(pg_get_constraintdef(oid),',' ORDER BY oid)) FROM pg_constraint WHERE conrelid='public.tenant_pdv_design'::regclass))
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED: há dados ou alterações posteriores à E9.'; END IF;
 EXECUTE (SELECT original FROM private.pdv_e9_restore);
END $$;
ALTER TABLE public.store_role_permissions DROP CONSTRAINT store_role_permissions_permission_check,
 ADD CONSTRAINT store_role_permissions_permission_check CHECK ((permission = ANY (ARRAY['view_dashboard'::text, 'view_orders'::text, 'manage_orders'::text, 'manage_catalog'::text, 'manage_team'::text, 'view_reports'::text, 'view_finances'::text, 'manage_subscription'::text, 'manage_cashier'::text, 'manage_tables'::text, 'manage_kitchen'::text, 'manage_inventory'::text, 'dispatch_orders'::text, 'view_assigned_orders'::text, 'deliver_orders'::text, 'waiter'::text, 'pdv_sell'::text, 'pdv_discount'::text, 'pdv_price_override'::text])));
DROP FUNCTION public.discard_pdv_design_draft(uuid);
DROP FUNCTION public.publish_pdv_design(uuid,int);
DROP FUNCTION public.save_pdv_design_draft(uuid,jsonb);
DROP FUNCTION public.get_pdv_design_admin(uuid);
DROP FUNCTION public.get_pdv_design(uuid);
DROP FUNCTION public._pdv_design_require(uuid,boolean);
DROP FUNCTION public._pdv_design_valid(jsonb);
DROP FUNCTION public._pdv_design_merge(jsonb,jsonb,text);
DROP FUNCTION public._pdv_design_default();
DROP TABLE public.tenant_pdv_design;
DROP TABLE private.pdv_e9_restore;
COMMIT;
