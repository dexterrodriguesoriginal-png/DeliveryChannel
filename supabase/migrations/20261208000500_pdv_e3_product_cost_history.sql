BEGIN;
SET LOCAL lock_timeout = '5s';

CREATE TABLE public.product_cost_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    product_id uuid NOT NULL,
    cost numeric(14,4) CHECK (cost >= 0),
    effective_from timestamptz NOT NULL DEFAULT clock_timestamp(),
    source text NOT NULL,
    created_by uuid,
    FOREIGN KEY (tenant_id, product_id) REFERENCES public.products (tenant_id, id) ON DELETE CASCADE
);
CREATE INDEX product_cost_history_lookup_idx
    ON public.product_cost_history (tenant_id, product_id, effective_from DESC);

-- At most one backfill row per product, so a repeated run can never duplicate it.
CREATE UNIQUE INDEX product_cost_history_one_backfill
    ON public.product_cost_history (tenant_id, product_id) WHERE source = 'backfill';

ALTER TABLE public.product_cost_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_cost_history FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.product_cost_history TO authenticated, service_role;

CREATE POLICY product_cost_history_finance_read ON public.product_cost_history
    FOR SELECT TO authenticated USING (public.has_store_permission(tenant_id, 'view_finances'));

CREATE FUNCTION public._pdv_record_product_cost() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.product_cost_history (tenant_id, product_id, cost, source, created_by)
    VALUES (NEW.tenant_id, NEW.id, NEW.cost_price, lower(TG_OP), auth.uid());
    RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public._pdv_record_product_cost() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER pdv_product_cost_insert
    AFTER INSERT ON public.products FOR EACH ROW
    WHEN (NEW.cost_price IS NOT NULL)
    EXECUTE FUNCTION public._pdv_record_product_cost();
CREATE TRIGGER pdv_product_cost_update
    AFTER UPDATE ON public.products FOR EACH ROW
    WHEN (OLD.cost_price IS DISTINCT FROM NEW.cost_price)
    EXECUTE FUNCTION public._pdv_record_product_cost();

-- Record the current state, including unknown costs, without inventing older prices.
INSERT INTO public.product_cost_history (tenant_id, product_id, cost, effective_from, source)
SELECT tenant_id, id, cost_price, statement_timestamp(), 'backfill' FROM public.products
ON CONFLICT DO NOTHING;

NOTIFY pgrst, 'reload schema';
COMMIT;
