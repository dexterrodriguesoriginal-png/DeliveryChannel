BEGIN;
SET LOCAL lock_timeout = '5s';

-- The backfill row is derived from products.cost_price; anything else is real history.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.product_cost_history WHERE source <> 'backfill') THEN
        RAISE EXCEPTION 'ROLLBACK_REFUSED: existe histórico de custo gravado depois da E3.';
    END IF;
END $$;


DROP TRIGGER pdv_product_cost_update ON public.products;
DROP TRIGGER pdv_product_cost_insert ON public.products;
DROP FUNCTION public._pdv_record_product_cost();
DROP TABLE public.product_cost_history;

NOTIFY pgrst, 'reload schema';
COMMIT;
