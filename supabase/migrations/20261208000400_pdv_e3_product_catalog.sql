BEGIN;
SET LOCAL lock_timeout = '5s';

-- The composite FKs below need UNIQUE (tenant_id, id) on products; n1 foundations (products_tenant_id_id_key) and stock phase 1 already created it.
-- Reuse it instead of building a duplicate index, and fail closed if an environment does not have it.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.products'::regclass AND contype = 'u'
          AND conkey = ARRAY[
              (SELECT attnum FROM pg_attribute WHERE attrelid = 'public.products'::regclass AND attname = 'tenant_id'),
              (SELECT attnum FROM pg_attribute WHERE attrelid = 'public.products'::regclass AND attname = 'id')]
    ) THEN
        RAISE EXCEPTION 'PRECONDITION_FAILED: products precisa de UNIQUE (tenant_id, id) (n1 foundations).';
    END IF;
END $$;

-- unit (varchar(16)) and categories.image_url already exist in the original catalog. The column type is left
-- alone on purpose: the live stock_product_defaults trigger (UPDATE OF unit) forbids ALTER COLUMN ... TYPE.
ALTER TABLE public.products
    ADD COLUMN sold_by_weight boolean NOT NULL DEFAULT false,
    ADD COLUMN scale_plu text CHECK (scale_plu ~ '^[0-9]{4,6}$'),
    ADD COLUMN barcode text CHECK (barcode <> '' AND barcode = btrim(barcode)),
    ADD CONSTRAINT products_pdv_unit_check CHECK (
        unit IN ('un', 'kg', 'g') OR (NOT sold_by_weight AND scale_plu IS NULL AND barcode IS NULL)
    ),
    -- Weighed products are priced per kg or g, and a scale PLU only makes sense for them.
    ADD CONSTRAINT products_pdv_weight_check CHECK (NOT sold_by_weight OR unit IN ('kg', 'g')),
    ADD CONSTRAINT products_pdv_plu_check CHECK (scale_plu IS NULL OR sold_by_weight);
CREATE UNIQUE INDEX products_tenant_scale_plu_key
    ON public.products (tenant_id, scale_plu) WHERE scale_plu IS NOT NULL;
ALTER TABLE public.categories ADD COLUMN color text;

CREATE TABLE public.product_barcodes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    product_id uuid NOT NULL,
    code text NOT NULL CHECK (code <> '' AND code = btrim(code)),
    kind text NOT NULL DEFAULT 'OTHER',
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, code),
    FOREIGN KEY (tenant_id, product_id) REFERENCES public.products (tenant_id, id) ON DELETE CASCADE
);
CREATE INDEX product_barcodes_product_idx ON public.product_barcodes (tenant_id, product_id);

ALTER TABLE public.product_barcodes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_barcodes FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_barcodes TO authenticated, service_role;

CREATE POLICY product_barcodes_staff_read ON public.product_barcodes
    FOR SELECT TO authenticated USING (public.has_tenant_scoped_role(
        tenant_id, ARRAY['OWNER', 'MANAGER', 'OPERATOR', 'CASHIER', 'DELIVERY_MANAGER', 'DRIVER']
    ));
CREATE POLICY product_barcodes_staff_write ON public.product_barcodes
    FOR ALL TO authenticated USING (
        public.has_store_permission(tenant_id, 'manage_catalog')
    ) WITH CHECK (
        public.has_store_permission(tenant_id, 'manage_catalog')
    );

-- A single unique index arbitrates both sources, including concurrent writes.
CREATE TABLE public.pdv_product_barcode_keys (
    tenant_id uuid NOT NULL,
    code text NOT NULL,
    CONSTRAINT pdv_product_barcode_keys_pkey PRIMARY KEY (tenant_id, code)
);
ALTER TABLE public.pdv_product_barcode_keys ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pdv_product_barcode_keys FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._pdv_sync_barcode_key() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    old_code text;
    new_code text;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        old_code := to_jsonb(OLD)->>TG_ARGV[0];
    END IF;
    IF TG_OP <> 'DELETE' THEN
        new_code := to_jsonb(NEW)->>TG_ARGV[0];
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.tenant_id = NEW.tenant_id AND old_code IS NOT DISTINCT FROM new_code THEN
        RETURN NULL;
    END IF;
    IF old_code IS NOT NULL THEN
        DELETE FROM public.pdv_product_barcode_keys WHERE tenant_id = OLD.tenant_id AND code = old_code;
    END IF;
    IF new_code IS NOT NULL THEN
        INSERT INTO public.pdv_product_barcode_keys (tenant_id, code) VALUES (NEW.tenant_id, new_code);
    END IF;
    RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public._pdv_sync_barcode_key() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER pdv_product_main_barcode_key
    AFTER INSERT OR UPDATE OF barcode, tenant_id OR DELETE ON public.products
    FOR EACH ROW EXECUTE FUNCTION public._pdv_sync_barcode_key('barcode');
CREATE TRIGGER pdv_product_extra_barcode_key
    AFTER INSERT OR UPDATE OF code, tenant_id OR DELETE ON public.product_barcodes
    FOR EACH ROW EXECUTE FUNCTION public._pdv_sync_barcode_key('code');

NOTIFY pgrst, 'reload schema';
COMMIT;
