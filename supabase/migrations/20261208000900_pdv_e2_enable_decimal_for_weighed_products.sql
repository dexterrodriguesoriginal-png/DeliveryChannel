BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

DO $guard$
BEGIN
  IF (SELECT format_type(atttypid, atttypmod) FROM pg_attribute
      WHERE attrelid = 'public.order_items'::regclass AND attname = 'quantity')
      IS DISTINCT FROM 'numeric(14,3)' THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: E2 requires numeric(14,3) order_items.quantity';
  END IF;
END;
$guard$;

CREATE TABLE private.pdv_e2_step_9_restore (
  signature text PRIMARY KEY,
  definition text NOT NULL,
  applied_definition text NOT NULL
);
ALTER TABLE private.pdv_e2_step_9_restore ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.pdv_e2_step_9_restore FROM PUBLIC, anon, authenticated, service_role;

DO $patch$
DECLARE
  f record;
  edit record;
  live text;
  changed text;
BEGIN
  FOR f IN
    SELECT signature, expected_md5, array_agg(ARRAY[old_text, new_text] ORDER BY ordinal) AS edits
    FROM (VALUES
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, NULL, $e2text$  v_key text;$e2text$, $e2text$  v_key text;
  v_weighed boolean;
  v_weighed_ids uuid[] := ARRAY[]::uuid[];$e2text$, 1),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, NULL, $e2text$    IF jsonb_typeof(v_elem -> 'quantity') IS DISTINCT FROM 'number'
       OR (v_elem ->> 'quantity') !~ '^[0-9]+$'
       OR (v_elem ->> 'quantity')::numeric NOT BETWEEN 1 AND 999 THEN
      RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.';
    END IF;
$e2text$, $e2text$    SELECT p.sold_by_weight INTO v_weighed FROM public.products p
    WHERE p.id = (v_elem ->> 'productId')::uuid AND p.tenant_id = p_tenant;
    IF NOT coalesce(v_weighed, false) OR v_elem ->> 'source' = 'campaign' THEN
      IF jsonb_typeof(v_elem -> 'quantity') IS DISTINCT FROM 'number'
         OR (v_elem ->> 'quantity') !~ '^[0-9]+$'
         OR (v_elem ->> 'quantity')::numeric NOT BETWEEN 1 AND 999 THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.';
      END IF;
    ELSIF jsonb_typeof(v_elem -> 'quantity') IS DISTINCT FROM 'number'
       OR scale((v_elem ->> 'quantity')::numeric) > 3
       OR (v_elem ->> 'quantity')::numeric NOT BETWEEN 0.001 AND 9999.999 THEN
      RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade de produto vendido por peso deve ter no máximo 3 casas decimais e estar entre 0,001 e 9999,999.';
    ELSE
      v_weighed_ids := array_append(v_weighed_ids, (v_elem ->> 'productId')::uuid);
    END IF;
$e2text$, 2),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, NULL, $e2text$  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) e
    GROUP BY e.value ->> 'productId'
    HAVING sum((e.value ->> 'quantity')::integer) > 999
  ) THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: quantidade máxima por produto é 999.';
  END IF;

$e2text$, $e2text$  -- Preserve the legacy per-product cap for regular and campaign cart lines.
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) e
    LEFT JOIN public.products p ON p.id = (e.value ->> 'productId')::uuid AND p.tenant_id = p_tenant
    WHERE NOT coalesce(p.sold_by_weight, false) OR e.value ->> 'source' = 'campaign'
    GROUP BY e.value ->> 'productId'
    HAVING sum((e.value ->> 'quantity')::numeric) > 999
  ) THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: quantidade máxima por produto é 999.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) e
    JOIN public.products p ON p.id = (e.value ->> 'productId')::uuid AND p.tenant_id = p_tenant
    WHERE p.sold_by_weight
    GROUP BY p.id
    HAVING sum((e.value ->> 'quantity')::numeric) > 9999.999
  ) THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade de produto vendido por peso deve ter no máximo 3 casas decimais e estar entre 0,001 e 9999,999.';
  END IF;

$e2text$, 3),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, NULL, $e2text$sum((line.value ->> 'quantity')::integer)::integer AS qty$e2text$, $e2text$sum((line.value ->> 'quantity')::numeric)::numeric(14,3) AS qty$e2text$, 4),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, NULL, $e2text$'quantity', v_agg.qty);$e2text$, $e2text$'quantity', v_agg.qty::integer);$e2text$, 5),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, NULL, $e2text$    IF NOT v_prod.is_active THEN$e2text$, $e2text$    -- Revalidate if a concurrent product edit turned off weighed sales before the row lock.
    IF NOT v_prod.sold_by_weight AND v_agg.pid = ANY(v_weighed_ids) THEN
      IF EXISTS (
        SELECT FROM jsonb_array_elements(p_items) e
        WHERE (e.value ->> 'productId')::uuid = v_agg.pid
          AND ((e.value ->> 'quantity') !~ '^[0-9]+$'
            OR (e.value ->> 'quantity')::numeric NOT BETWEEN 1 AND 999)
      ) THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: a quantidade do item deve ser um inteiro entre 1 e 999.';
      END IF;
      IF EXISTS (
        SELECT FROM jsonb_array_elements(p_items) e
        WHERE (e.value ->> 'productId')::uuid = v_agg.pid
        GROUP BY e.value ->> 'productId'
        HAVING sum((e.value ->> 'quantity')::numeric) > 999
      ) THEN
        RAISE EXCEPTION 'INVALID_QUANTITY: quantidade máxima por produto é 999.';
      END IF;
    END IF;
    IF NOT v_prod.is_active THEN$e2text$, 10),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, NULL, $e2text$  IF v_line.r_quantity>99$e2text$, $e2text$  IF EXISTS (SELECT FROM public.products p WHERE p.id = v_line.r_product_id
             AND p.tenant_id = v_tenant AND p.sold_by_weight) THEN
   RAISE EXCEPTION 'INVALID_TOTEM_ORDER: produto vendido por peso indisponível no totem' USING ERRCODE='22023';
  END IF;
  IF v_line.r_quantity>99$e2text$, 6),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, NULL, $e2text$v_allocated NUMERIC := 0;$e2text$, $e2text$v_allocated NUMERIC := 0;
    v_eligible_seen NUMERIC := 0;
    v_has_fraction boolean;$e2text$, 7),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, NULL, $e2text$SELECT count(*) INTO v_eligible_left FROM jsonb_array_elements(p_lines) l WHERE NOT (l ->> 'is_promotional')::boolean;$e2text$, $e2text$SELECT count(*), bool_or((l ->> 'quantity')::numeric <> trunc((l ->> 'quantity')::numeric))
    INTO v_eligible_left, v_has_fraction
    FROM jsonb_array_elements(p_lines) l WHERE NOT (l ->> 'is_promotional')::boolean;$e2text$, 8),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, NULL, $e2text$            ELSE
                v_share := round(p_discount * v_total / p_eligible_base, 2);$e2text$, $e2text$            ELSIF v_has_fraction THEN
                v_eligible_seen := v_eligible_seen + v_total;
                v_share := round(p_discount * v_eligible_seen / p_eligible_base, 2) - v_allocated;
            ELSE
                v_share := round(p_discount * v_total / p_eligible_base, 2);$e2text$, 9)
    ) v(signature, expected_md5, old_text, new_text, ordinal)
    GROUP BY signature, expected_md5
  LOOP
    live := pg_get_functiondef(to_regprocedure(f.signature));
    IF live IS NULL OR live IS DISTINCT FROM (SELECT applied_definition FROM private.pdv_e2_step_7_restore WHERE signature = f.signature) THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: definition of %', f.signature;
    END IF;
    changed := live;
    FOR edit IN SELECT f.edits[i][1] AS old_text, f.edits[i][2] AS new_text FROM generate_subscripts(f.edits, 1) i ORDER BY i
    LOOP
      IF strpos(changed, edit.old_text) = 0 OR replace(changed, edit.old_text, edit.new_text) = changed THEN
        RAISE EXCEPTION 'PRECONDITION_FAILED: expected fragment of %', f.signature;
      END IF;
      changed := replace(changed, edit.old_text, edit.new_text);
    END LOOP;
    EXECUTE changed;
    INSERT INTO private.pdv_e2_step_9_restore VALUES (f.signature, live, pg_get_functiondef(f.signature::regprocedure));
  END LOOP;
END;
$patch$;
COMMIT;
