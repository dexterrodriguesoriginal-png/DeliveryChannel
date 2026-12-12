BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

CREATE TABLE private.pdv_e2_step_7_restore (
  signature text PRIMARY KEY,
  definition text NOT NULL,
  applied_definition text NOT NULL
);
ALTER TABLE private.pdv_e2_step_7_restore ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.pdv_e2_step_7_restore FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION pg_temp.pdv_e2_recreate(p_signature text, p_definition text)
RETURNS void LANGUAGE plpgsql AS $body$
DECLARE
  original record;
  entry record;
  recipient text;
BEGIN
  SELECT proowner, proacl INTO STRICT original FROM pg_proc WHERE oid = p_signature::regprocedure;
  IF original.proowner <> current_user::regrole THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: run as owner of %', p_signature;
  END IF;
  EXECUTE format('DROP FUNCTION %s', p_signature);
  EXECUTE p_definition;
  IF (SELECT proacl FROM pg_proc WHERE oid = p_signature::regprocedure) IS NOT DISTINCT FROM original.proacl THEN
    RETURN;
  END IF;
  FOR entry IN
    SELECT DISTINCT grantee FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner)))
    WHERE p.oid = p_signature::regprocedure
  LOOP
    recipient := CASE WHEN entry.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(entry.grantee::regrole::text) END;
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %s', p_signature, recipient);
  END LOOP;
  FOR entry IN SELECT * FROM aclexplode(coalesce(original.proacl, acldefault('f', original.proowner)))
  LOOP
    IF entry.grantor <> original.proowner THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: unexpected grantor on %', p_signature;
    END IF;
    recipient := CASE WHEN entry.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(entry.grantee::regrole::text) END;
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %s%s', p_signature, recipient,
      CASE WHEN entry.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
  IF (SELECT proacl FROM pg_proc WHERE oid = p_signature::regprocedure) IS DISTINCT FROM original.proacl THEN
    RAISE EXCEPTION 'PRECONDITION_FAILED: could not preserve ACL of %', p_signature;
  END IF;
END;
$body$;

-- Accepted md5s: repository-built definition, plus live staging where the deployed text differs (read 2026-12-11).
-- Fingerprints are taken after removing CR characters (production had CRLF in six functions).
DO $patch$
DECLARE
  f record;
  edit record;
  live text;
  norm text;
  changed text;
BEGIN
  FOR f IN
    SELECT signature, expected_md5, array_agg(ARRAY[old_text, new_text] ORDER BY ordinal) AS edits
    FROM (VALUES
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, $e2text$1971e689f9a6fd7cd0a58eb2b96c02d2$e2text$, $e2text$r_quantity integer$e2text$, $e2text$r_quantity numeric(14,3)$e2text$, 1),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, $e2text$1971e689f9a6fd7cd0a58eb2b96c02d2$e2text$, $e2text$r_stock integer$e2text$, $e2text$r_stock numeric(14,3)$e2text$, 2),
    ($e2text$public._price_items(uuid, jsonb, boolean)$e2text$, $e2text$1971e689f9a6fd7cd0a58eb2b96c02d2$e2text$, $e2text$v_agg.qty, now(), p_lock$e2text$, $e2text$v_agg.qty::integer, now(), p_lock$e2text$, 3),
    ($e2text$public._resolve_promotional_terms(uuid, uuid, uuid, uuid, integer, boolean)$e2text$, $e2text$d5d25fa1eb1451f9d1df76f422b7ea31$e2text$, $e2text$r_stock integer$e2text$, $e2text$r_stock numeric(14,3)$e2text$, 4),
    ($e2text$public._checkout_core(text, text, text, text, jsonb, text, text, text, text, jsonb, text, uuid, uuid, text, boolean)$e2text$, $e2text$7fed345bedd69b661b6d39b45c67c9e3$e2text$, $e2text$v_line.r_name, v_line.r_stock, v_line.r_quantity$e2text$, $e2text$v_line.r_name, trim_scale(v_line.r_stock), trim_scale(v_line.r_quantity)$e2text$, 5),
    ($e2text$public._checkout_core(text, text, text, text, jsonb, text, text, text, text, jsonb, text, uuid, uuid, text, boolean)$e2text$, $e2text$7fed345bedd69b661b6d39b45c67c9e3$e2text$, $e2text$'quantity', v_line.r_quantity$e2text$, $e2text$'quantity', trim_scale(v_line.r_quantity)$e2text$, 6),
    ($e2text$public.process_pos_sale_atomic(uuid, jsonb, text, text, text, uuid, text, uuid, text)$e2text$, $e2text$b4969089301b1df258cf09008a8936c5$e2text$, $e2text$v_line.r_name, v_line.r_stock, v_line.r_quantity$e2text$, $e2text$v_line.r_name, trim_scale(v_line.r_stock), trim_scale(v_line.r_quantity)$e2text$, 7),
    ($e2text$public.process_pos_sale_atomic(uuid, jsonb, text, text, text, uuid, text, uuid, text)$e2text$, $e2text$b4969089301b1df258cf09008a8936c5$e2text$, $e2text$'quantity', v_line.r_quantity$e2text$, $e2text$'quantity', trim_scale(v_line.r_quantity)$e2text$, 8),
    ($e2text$public.submit_round(jsonb, uuid, uuid, uuid)$e2text$, $e2text$04ea25d079b05124aabe1394a3de33fb$e2text$, $e2text$'quantity', x.r_quantity$e2text$, $e2text$'quantity', trim_scale(x.r_quantity)$e2text$, 9),
    ($e2text$public.submit_round(jsonb, uuid, uuid, uuid)$e2text$, $e2text$04ea25d079b05124aabe1394a3de33fb$e2text$, $e2text$round(sum(x.r_unit_price * x.r_quantity), 2)$e2text$, $e2text$sum(round(x.r_unit_price * x.r_quantity, 2))$e2text$, 10),
    ($e2text$public.validate_coupon_pos(uuid, text, jsonb, uuid)$e2text$, $e2text$14b9671961c3309cb83a3d462f9222d8$e2text$, $e2text$sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional)$e2text$, $e2text$CASE WHEN bool_or(r_quantity <> trunc(r_quantity)) FILTER (WHERE NOT r_is_promotional)
                         THEN sum(round(r_unit_price * r_quantity, 2)) FILTER (WHERE NOT r_is_promotional)
                         ELSE sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional) END$e2text$, 11),
    ($e2text$private.antibot_validate_coupon(text, text, jsonb)$e2text$, $e2text$43fe31ddfa471808b9c3ca15ccff97b5$e2text$, $e2text$sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional)$e2text$, $e2text$CASE WHEN bool_or(r_quantity <> trunc(r_quantity)) FILTER (WHERE NOT r_is_promotional)
                         THEN sum(round(r_unit_price * r_quantity, 2)) FILTER (WHERE NOT r_is_promotional)
                         ELSE sum(r_unit_price * r_quantity) FILTER (WHERE NOT r_is_promotional) END$e2text$, 12),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, $e2text$5ad1c9e12566776688d3de3473ffdf16$e2text$, $e2text$v_qty integer$e2text$, $e2text$v_qty numeric(14,3)$e2text$, 13),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, $e2text$5ad1c9e12566776688d3de3473ffdf16$e2text$, $e2text$'quantity',v_line.r_quantity$e2text$, $e2text$'quantity',trim_scale(v_line.r_quantity)$e2text$, 14),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, $e2text$5ad1c9e12566776688d3de3473ffdf16$e2text$, $e2text$quantity integer)$e2text$, $e2text$quantity numeric(14,3))$e2text$, 15),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, $e2text$5ad1c9e12566776688d3de3473ffdf16$e2text$, $e2text$v_total+v_line.r_quantity*v_line.r_unit_price$e2text$, $e2text$v_total+round(v_line.r_quantity*v_line.r_unit_price,2)$e2text$, 16),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, $e2text$5ad1c9e12566776688d3de3473ffdf16$e2text$, $e2text$(v_item->>'quantity')::integer*(v_item->>'unit_price')::numeric$e2text$, $e2text$round((v_item->>'quantity')::numeric*(v_item->>'unit_price')::numeric,2)$e2text$, 17),
    ($e2text$public._carousel_totem_base(text, jsonb, uuid)$e2text$, $e2text$5ad1c9e12566776688d3de3473ffdf16$e2text$, $e2text$(v_item->>'quantity')::integer$e2text$, $e2text$(v_item->>'quantity')::numeric(14,3)$e2text$, 18),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, $e2text$b07855d7576f6094411d97762354253a$e2text$, $e2text$v_qty INT;$e2text$, $e2text$v_qty numeric(14,3);$e2text$, 19),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, $e2text$b07855d7576f6094411d97762354253a$e2text$, $e2text$(v_line ->> 'quantity')::int$e2text$, $e2text$(v_line ->> 'quantity')::numeric$e2text$, 20),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, $e2text$b07855d7576f6094411d97762354253a$e2text$, $e2text$v_line ->> 'name', v_prev, v_qty;$e2text$, $e2text$v_line ->> 'name', v_prev, trim_scale(v_qty);$e2text$, 21),
    ($e2text$public._carousel_insert_base(uuid, uuid, jsonb, numeric, numeric, text)$e2text$, $e2text$b07855d7576f6094411d97762354253a$e2text$, $e2text$'quantity', v_qty$e2text$, $e2text$'quantity', trim_scale(v_qty)$e2text$, 22),
    ($e2text$public._carousel_restock_base(uuid, text)$e2text$, $e2text$7b7e70d22c38950730caa15da1a9e67e$e2text$, $e2text$sum(oi.quantity)::int AS qty$e2text$, $e2text$sum(oi.quantity) AS qty$e2text$, 23),
    ($e2text$private.antibot_process_promotional_checkout_atomic(text, uuid, uuid, uuid, integer, text, text, text, jsonb, text, text, text, text, uuid, boolean)$e2text$, $e2text$906fb87b44fce154222663933b5fbc49$e2text$, $e2text$v_terms.r_name, v_terms.r_stock, p_quantity$e2text$, $e2text$v_terms.r_name, trim_scale(v_terms.r_stock), p_quantity$e2text$, 24),
    ($e2text$public._checkout_order_summary(uuid, boolean)$e2text$, $e2text$48ac1c8329865a8cadc8ecfbd2111e17$e2text$, $e2text$'quantity', oi.quantity$e2text$, $e2text$'quantity', trim_scale(oi.quantity)$e2text$, 25),
    ($e2text$public.get_my_tab(uuid)$e2text$, $e2text$9819f8f621390e1cba5dc46f887997b2,3d93f9d51f68bc17c0f3b5620cfa9c0d$e2text$, $e2text$'quantity', oi.quantity$e2text$, $e2text$'quantity', trim_scale(oi.quantity)$e2text$, 26),
    ($e2text$public.kitchen_list_orders(uuid)$e2text$, $e2text$65e42cb1f2544c257703a4bfab840be5$e2text$, $e2text$'quantity', i.quantity$e2text$, $e2text$'quantity', trim_scale(i.quantity)$e2text$, 27),
    ($e2text$public.reserve_tab_receipt(uuid, uuid, text)$e2text$, $e2text$92776c62232f555e65061877a58468f7,79e5e3c1ef502cefdaa0130bb5c37284$e2text$, $e2text$'quantity',i.quantity$e2text$, $e2text$'quantity',trim_scale(i.quantity)$e2text$, 28),
    ($e2text$public.get_promo_offer_performance(uuid, timestamp with time zone, timestamp with time zone)$e2text$, $e2text$642340d8aec0adb16edf7c35ead18cd1,535794054ab2f033def1d5742169a0b8$e2text$, $e2text$'redeemed_units', COALESCE(a.redeemed_units, 0)$e2text$, $e2text$'redeemed_units', trim_scale(COALESCE(a.redeemed_units, 0))$e2text$, 29),
    ($e2text$public.get_tenant_reports_summary(uuid, timestamp with time zone, timestamp with time zone)$e2text$, $e2text$ba80bccfe8f147f54aafbbd4160f42cb,50f4188dd3c8f088c0598f1ac64eb640$e2text$, $e2text$'quantitySold', qty_sum$e2text$, $e2text$'quantitySold', trim_scale(qty_sum)$e2text$, 30),
    ($e2text$public.get_upsell_stats(uuid)$e2text$, $e2text$2eafb822faaec6b66391787bbe01870c,7fab89675d32ba0a4bb19e18d2a66b9e$e2text$, $e2text$'itemsSold',coalesce((SELECT sum(quantity) FROM sales),0)$e2text$, $e2text$'itemsSold',trim_scale(coalesce((SELECT sum(quantity) FROM sales),0))$e2text$, 31),
    ($e2text$public.get_upsell_stats(uuid)$e2text$, $e2text$2eafb822faaec6b66391787bbe01870c,7fab89675d32ba0a4bb19e18d2a66b9e$e2text$, $e2text$'itemsSold',quantity$e2text$, $e2text$'itemsSold',trim_scale(quantity)$e2text$, 32),
    ($e2text$public.get_customer_order_by_id(uuid)$e2text$, NULL, $e2text$'quantity', oi.quantity$e2text$, $e2text$'quantity', trim_scale(oi.quantity)$e2text$, 33),
    ($e2text$public.export_my_customer_data()$e2text$, NULL, $e2text$'quantity',i.quantity$e2text$, $e2text$'quantity',trim_scale(i.quantity)$e2text$, 34),
    ($e2text$public.get_session_reorder_items(uuid)$e2text$, NULL, $e2text$'quantity',i.quantity$e2text$, $e2text$'quantity',trim_scale(i.quantity)$e2text$, 35),
    ($e2text$public._stock_order_reservation_lifecycle()$e2text$, $e2text$5846a4d5d6518b039bd01265412e5f7f$e2text$, $e2text$v_product.name, v_product.stock_quantity, v_item.quantity;$e2text$, $e2text$v_product.name, v_product.stock_quantity, trim_scale(v_item.quantity);$e2text$, 36)
    ) v(signature, expected_md5, old_text, new_text, ordinal)
    GROUP BY signature, expected_md5
  LOOP
    -- 'live' is kept byte-for-byte (including any CR from a Windows-edited deploy) for rollback;
    -- 'norm' is the same text with CR removed and is what is fingerprinted and patched.
    live := pg_get_functiondef(to_regprocedure(f.signature));
    norm := replace(live, E'\r', '');
    IF live IS NULL OR (f.expected_md5 IS NOT NULL AND md5(regexp_replace(norm, '[[:blank:]]+$', '', 'gn')) <> ALL (string_to_array(f.expected_md5, ','))) THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: definition of %', f.signature;
    END IF;
    changed := norm;
    FOR edit IN SELECT f.edits[i][1] AS old_text, f.edits[i][2] AS new_text FROM generate_subscripts(f.edits, 1) i ORDER BY i
    LOOP
      IF strpos(changed, edit.old_text) = 0 OR replace(changed, edit.old_text, edit.new_text) = changed THEN
        RAISE EXCEPTION 'PRECONDITION_FAILED: expected fragment of %', f.signature;
      END IF;
      changed := replace(changed, edit.old_text, edit.new_text);
    END LOOP;
    IF split_part(f.signature, '(', 1) IN ('public._price_items', 'public._resolve_promotional_terms') THEN
      PERFORM pg_temp.pdv_e2_recreate(f.signature, changed);
    ELSE
      EXECUTE changed;
    END IF;
    INSERT INTO private.pdv_e2_step_7_restore VALUES (f.signature, live, pg_get_functiondef(f.signature::regprocedure));
  END LOOP;

  -- Keep antibot's independent rollback from restoring the old quantity handling.
  FOR f IN SELECT signature, definition, applied_definition FROM private.pdv_e2_step_7_restore WHERE signature LIKE 'private.antibot_%'
  LOOP
    UPDATE private.antibot_originals
       SET definition = replace(definition, split_part(f.definition, '$function$', 2),
                                            split_part(f.applied_definition, '$function$', 2))
     WHERE split_part(private_signature, '(', 1) = split_part(f.signature, '(', 1)
       AND strpos(definition, split_part(f.definition, '$function$', 2)) > 0
    RETURNING definition INTO changed;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'PRECONDITION_FAILED: antibot snapshot for %', f.signature;
    END IF;
  END LOOP;
END;
$patch$;
DROP FUNCTION pg_temp.pdv_e2_recreate(text, text);
COMMIT;
