BEGIN;
SET LOCAL lock_timeout = '5s';

-- Refuse to throw away codes, weight settings, colors or long units that were entered after E3.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.product_barcodes)
       OR EXISTS (SELECT 1 FROM public.products
                  WHERE barcode IS NOT NULL OR scale_plu IS NOT NULL OR sold_by_weight OR length(unit) > 16)
       OR EXISTS (SELECT 1 FROM public.categories WHERE color IS NOT NULL) THEN
        RAISE EXCEPTION 'ROLLBACK_REFUSED: existem códigos de barras, PLU, produtos por peso ou cores de categoria cadastrados.';
    END IF;
END $$;


DROP TRIGGER pdv_product_main_barcode_key ON public.products;
DROP TABLE public.product_barcodes;
DROP FUNCTION public._pdv_sync_barcode_key();
DROP TABLE public.pdv_product_barcode_keys;
DROP INDEX public.products_tenant_scale_plu_key;
ALTER TABLE public.products
    DROP CONSTRAINT products_pdv_plu_check,
    DROP CONSTRAINT products_pdv_weight_check,
    DROP CONSTRAINT products_pdv_unit_check,
    DROP CONSTRAINT products_tenant_id_id_key,
    DROP COLUMN barcode,
    DROP COLUMN scale_plu,
    DROP COLUMN sold_by_weight,
    ALTER COLUMN unit TYPE varchar(16);
ALTER TABLE public.categories DROP COLUMN color;

NOTIFY pgrst, 'reload schema';
COMMIT;
