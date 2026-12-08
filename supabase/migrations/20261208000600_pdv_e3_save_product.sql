BEGIN;

-- Keep product, barcode and cost-history writes in the same transaction.
CREATE FUNCTION public.pdv_save_catalog_product(
    p_tenant_id uuid, p_product_id uuid, p_fields jsonb, p_extra_codes text[]
) RETURNS public.products
LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
    current_product public.products;
    fields public.products;
BEGIN
    IF NOT public.has_store_permission(p_tenant_id, 'manage_catalog') THEN
        RAISE EXCEPTION 'FORBIDDEN: sem permissão para editar o catálogo.' USING ERRCODE = '42501';
    END IF;

    IF p_product_id IS NOT NULL THEN
        SELECT * INTO current_product FROM public.products
        WHERE tenant_id = p_tenant_id AND id = p_product_id FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'NOT_FOUND: produto não encontrado.';
        END IF;
    END IF;

    fields := jsonb_populate_record(current_product, p_fields);
    IF (p_product_id IS NULL OR fields.unit IS DISTINCT FROM current_product.unit)
        AND (fields.unit IS NULL OR fields.unit NOT IN ('un', 'kg', 'g')) THEN
        RAISE EXCEPTION 'INVALID_UNIT: selecione unidade, quilograma ou grama.';
    END IF;
    IF fields.category_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.categories WHERE id = fields.category_id AND tenant_id = p_tenant_id
    ) THEN
        RAISE EXCEPTION 'INVALID_CATEGORY: selecione uma categoria desta loja.';
    END IF;

    IF p_product_id IS NULL THEN
        INSERT INTO public.products (
            tenant_id, category_id, name, description, price, promotional_price, cost_price, sku,
            image_url, is_active, is_featured, stock_quantity, min_stock_alert, unit,
            stock_is_resale, sold_by_weight, scale_plu, barcode
        ) VALUES (
            p_tenant_id, fields.category_id, fields.name, fields.description, fields.price,
            fields.promotional_price, fields.cost_price, fields.sku, fields.image_url,
            fields.is_active, fields.is_featured, fields.stock_quantity, fields.min_stock_alert,
            fields.unit, fields.stock_is_resale, fields.sold_by_weight, fields.scale_plu, fields.barcode
        ) RETURNING * INTO current_product;
    ELSE
        DELETE FROM public.product_barcodes
        WHERE tenant_id = p_tenant_id AND product_id = p_product_id
          AND NOT (code = ANY(p_extra_codes));

        UPDATE public.products
        SET category_id = fields.category_id, name = fields.name, description = fields.description,
            price = fields.price, promotional_price = fields.promotional_price, cost_price = fields.cost_price,
            sku = fields.sku, image_url = fields.image_url, is_active = fields.is_active,
            is_featured = fields.is_featured, min_stock_alert = fields.min_stock_alert, unit = fields.unit,
            stock_is_resale = fields.stock_is_resale, sold_by_weight = fields.sold_by_weight,
            scale_plu = fields.scale_plu, barcode = fields.barcode, is_demo = false, updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = p_product_id
        RETURNING * INTO current_product;
    END IF;

    INSERT INTO public.product_barcodes (tenant_id, product_id, code)
    SELECT p_tenant_id, current_product.id, extra.code
    FROM unnest(p_extra_codes) AS extra(code)
    WHERE NOT EXISTS (
        SELECT 1 FROM public.product_barcodes b
        WHERE b.tenant_id = p_tenant_id AND b.product_id = current_product.id AND b.code = extra.code
    );
    RETURN current_product;
END;
$$;
REVOKE ALL ON FUNCTION public.pdv_save_catalog_product(uuid, uuid, jsonb, text[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pdv_save_catalog_product(uuid, uuid, jsonb, text[]) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
