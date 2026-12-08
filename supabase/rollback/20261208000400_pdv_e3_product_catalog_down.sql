BEGIN;

DROP TRIGGER pdv_product_main_barcode_key ON public.products;
DROP TABLE public.product_barcodes;
DROP FUNCTION public._pdv_sync_barcode_key();
DROP TABLE public.pdv_product_barcode_keys;
DROP INDEX public.products_tenant_scale_plu_key;
ALTER TABLE public.products
    DROP CONSTRAINT products_pdv_unit_check,
    DROP CONSTRAINT products_tenant_id_id_key,
    DROP COLUMN barcode,
    DROP COLUMN scale_plu,
    DROP COLUMN sold_by_weight,
    ALTER COLUMN unit TYPE varchar(16);
ALTER TABLE public.categories DROP COLUMN color;

NOTIFY pgrst, 'reload schema';
COMMIT;
