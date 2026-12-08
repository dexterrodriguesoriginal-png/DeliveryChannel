BEGIN;
DROP FUNCTION public.pdv_save_catalog_product(uuid, uuid, jsonb, text[]);
NOTIFY pgrst, 'reload schema';
COMMIT;
