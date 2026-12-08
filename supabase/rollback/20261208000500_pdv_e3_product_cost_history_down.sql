BEGIN;

DROP TRIGGER pdv_product_cost_update ON public.products;
DROP TRIGGER pdv_product_cost_insert ON public.products;
DROP FUNCTION public._pdv_record_product_cost();
DROP TABLE public.product_cost_history;

NOTIFY pgrst, 'reload schema';
COMMIT;
