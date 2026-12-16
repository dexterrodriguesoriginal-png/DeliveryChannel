BEGIN;
SET LOCAL lock_timeout='5s';
DO $guard$
BEGIN
 IF to_regclass('private.pdv_e30_restore') IS NULL OR to_regclass('private.pdv_e31_restore') IS NOT NULL
 OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='private'::regnamespace AND proname='_pdv_model_base')
 OR EXISTS (SELECT FROM (VALUES
   ('public._pdv_design_merge(jsonb,jsonb,text)','5a77989afefd279eff59a03d246edd6c'),
   ('public._pdv_design_valid(jsonb)','da82e5132f823a926ecd5f0f4d88cc68'),
   ('public.pdv_display_poll(text,bigint)','ec62f49f29ec571682bbe6111ee3f169')
 ) expected(sig,digest)
 WHERE md5(replace(pg_get_functiondef(to_regprocedure(sig)),E'\r','')) IS DISTINCT FROM digest)
 THEN RAISE EXCEPTION 'PRECONDITION_FAILED'; END IF;
END $guard$;

CREATE TABLE private.pdv_e31_restore(signature text PRIMARY KEY, original text NOT NULL, patched text);
REVOKE ALL ON private.pdv_e31_restore FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION private._pdv_model_base(model_id text) RETURNS jsonb
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path='' AS $base$
 SELECT CASE model_id
-- BEGIN presets
  WHEN 'boutique' THEN '{"layout":{"shell":"TOP_TABS","order_side":"RIGHT","catalog":"GRID","categories":"TABS_TOP","total":"ORDER_FOOTER","fkeys":"MENU","rest_panel":"LOGO","density":"COMFORT","grid_columns":4},"shape":{"radius":2,"tile":"FLAT","elevation":0,"borders":false},"type":{"family":"serif","scale":1,"total_size":4,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#090909","panel":"#191815","text":"#fcf6ea","muted":"#cfd6e8","primary":"#e8c277","primaryText":"#090909","danger":"#462d19","dangerText":"#ffe0ac","accent":"#e8c277","accentText":"#090909","card":"#191815","cardText":"#fcf6ea","price":"#e8c277","status":"#fcf6ea","success":"#e8c277"},"motion":"SUBTLE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'claro' THEN '{"layout":{"shell":"SIDE_RAIL","order_side":"RIGHT","catalog":"GRID","categories":"RAIL_LEFT","total":"ORDER_FOOTER","fkeys":"MENU","rest_panel":"PRODUCTS","density":"COMFORT","grid_columns":4},"shape":{"radius":14,"tile":"OUTLINE","elevation":0,"borders":true},"type":{"family":"system-ui","scale":1,"total_size":4,"numeric":"TABULAR"},"colors":{"mode":"LIGHT","background":"#f5f8fc","panel":"#ffffff","text":"#153252","muted":"#49617e","primary":"#0758ba","primaryText":"#f5f8fc","danger":"#462d19","dangerText":"#ffe0ac","accent":"#0758ba","accentText":"#f5f8fc","card":"#ffffff","cardText":"#153252","price":"#0758ba","status":"#153252","success":"#0758ba"},"motion":"SUBTLE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'classico' THEN public._pdv_design_default()
  WHEN 'lanchonete' THEN '{"layout":{"shell":"TOP_TABS","order_side":"RIGHT","catalog":"PHOTO_WALL","categories":"CHIPS","total":"ORDER_FOOTER","fkeys":"BAR","rest_panel":"PRODUCTS","density":"COMFORT","grid_columns":3},"shape":{"radius":18,"tile":"PHOTO_FULL","elevation":0,"borders":true},"type":{"family":"system-ui","scale":1,"total_size":4,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#35130e","panel":"#541f14","text":"#fff6eb","muted":"#cfd6e8","primary":"#ffaa59","primaryText":"#35130e","danger":"#462d19","dangerText":"#ffe0ac","accent":"#ffaa59","accentText":"#35130e","card":"#541f14","cardText":"#fff6eb","price":"#ffaa59","status":"#fff6eb","success":"#ffaa59"},"motion":"SUBTLE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'mercado' THEN '{"layout":{"shell":"BOTTOM_BAR","order_side":"RIGHT","catalog":"LIST","categories":"NONE","total":"HEADER_BAND","fkeys":"BAR","rest_panel":"LOGO","density":"COMPACT","grid_columns":5},"shape":{"radius":6,"tile":"FLAT","elevation":0,"borders":false},"type":{"family":"Arial","scale":1,"total_size":4,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#071f21","panel":"#103032","text":"#ffffff","muted":"#cfd6e8","primary":"#83edbc","primaryText":"#071f21","danger":"#462d19","dangerText":"#ffe0ac","accent":"#83edbc","accentText":"#071f21","card":"#103032","cardText":"#ffffff","price":"#83edbc","status":"#ffffff","success":"#83edbc"},"motion":"NONE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'neon' THEN '{"layout":{"shell":"TOP_TABS","order_side":"RIGHT","catalog":"GRID","categories":"CHIPS","total":"FLOATING","fkeys":"BAR","rest_panel":"PRODUCTS","density":"COMFORT","grid_columns":4},"shape":{"radius":20,"tile":"OUTLINE","elevation":0,"borders":true},"type":{"family":"system-ui","scale":1,"total_size":6,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#0c0521","panel":"#211337","text":"#f4edff","muted":"#cfd6e8","primary":"#36ffe0","primaryText":"#0c0521","danger":"#462d19","dangerText":"#ffe0ac","accent":"#36ffe0","accentText":"#0c0521","card":"#211337","cardText":"#f4edff","price":"#36ffe0","status":"#f4edff","success":"#36ffe0"},"motion":"LIVELY","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'palco' THEN '{"layout":{"shell":"STAGE","order_side":"RIGHT","catalog":"GRID","categories":"CHIPS","total":"HERO","fkeys":"MENU","rest_panel":"LOGO","density":"COMFORT","grid_columns":4},"shape":{"radius":22,"tile":"CARD","elevation":1,"borders":true},"type":{"family":"system-ui","scale":1,"total_size":7,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#120c22","panel":"#281b44","text":"#ffffff","muted":"#cfd6e8","primary":"#d6baff","primaryText":"#120c22","danger":"#462d19","dangerText":"#ffe0ac","accent":"#d6baff","accentText":"#120c22","card":"#281b44","cardText":"#ffffff","price":"#d6baff","status":"#ffffff","success":"#d6baff"},"motion":"SUBTLE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'teclado' THEN '{"layout":{"shell":"TOP_TABS","order_side":"RIGHT","catalog":"LIST","categories":"NONE","total":"ORDER_FOOTER","fkeys":"COLUMN","rest_panel":"PRODUCTS","density":"COMPACT","grid_columns":3},"shape":{"radius":0,"tile":"OUTLINE","elevation":0,"borders":true},"type":{"family":"monospace","scale":1,"total_size":4,"numeric":"MONO"},"colors":{"mode":"DARK","background":"#000000","panel":"#101010","text":"#ffffff","muted":"#cfd6e8","primary":"#ffea00","primaryText":"#000000","danger":"#462d19","dangerText":"#ffe0ac","accent":"#ffea00","accentText":"#000000","card":"#101010","cardText":"#ffffff","price":"#ffea00","status":"#ffffff","success":"#ffea00"},"motion":"NONE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'toque' THEN '{"layout":{"shell":"BOTTOM_BAR","order_side":"RIGHT","catalog":"BIG_TOUCH","categories":"RAIL_LEFT","total":"FLOATING","fkeys":"MENU","rest_panel":"PRODUCTS","density":"COMFORT","grid_columns":3},"shape":{"radius":28,"tile":"CARD","elevation":1,"borders":true},"type":{"family":"system-ui","scale":1.15,"total_size":5,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#111636","panel":"#202956","text":"#ffffff","muted":"#cfd6e8","primary":"#ffc961","primaryText":"#111636","danger":"#462d19","dangerText":"#ffe0ac","accent":"#ffc961","accentText":"#111636","card":"#202956","cardText":"#ffffff","price":"#ffc961","status":"#ffffff","success":"#ffc961"},"motion":"SUBTLE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
  WHEN 'tres-colunas' THEN '{"layout":{"shell":"THREE_COLUMN","order_side":"RIGHT","catalog":"GRID","categories":"RAIL_LEFT","total":"ORDER_FOOTER","fkeys":"BAR","rest_panel":"PRODUCTS","density":"COMPACT","grid_columns":5},"shape":{"radius":10,"tile":"CARD","elevation":1,"borders":true},"type":{"family":"system-ui","scale":1,"total_size":3.5,"numeric":"TABULAR"},"colors":{"mode":"DARK","background":"#102138","panel":"#203454","text":"#ffffff","muted":"#cfd6e8","primary":"#91d4ff","primaryText":"#102138","danger":"#462d19","dangerText":"#ffe0ac","accent":"#91d4ff","accentText":"#102138","card":"#203454","cardText":"#ffffff","price":"#91d4ff","status":"#ffffff","success":"#91d4ff"},"motion":"NONE","brand":{"logo":null,"logo_dark":null,"name":"","tagline":""},"screensaver":{"content":"LOGO","timeout_seconds":30,"after_sale_seconds":5,"sound":"MUTED","volume":50,"logo":{"show_name":true,"show_tagline":true,"motion":"FLOAT"},"images":{"image_seconds":6,"shuffle":false,"show_logo_corner":true},"video":{"slide_id":null}}}'::jsonb
-- END presets
  ELSE NULL END
$base$;
REVOKE ALL ON FUNCTION private._pdv_model_base(text) FROM PUBLIC,anon,authenticated,service_role;

DO $patch$
DECLARE sig text; src text;
BEGIN
 FOREACH sig IN ARRAY ARRAY['public._pdv_design_merge(jsonb,jsonb,text)','public._pdv_design_valid(jsonb)','public.pdv_display_poll(text,bigint)'] LOOP
  src := pg_get_functiondef(sig::regprocedure);
  INSERT INTO private.pdv_e31_restore VALUES(sig,src,NULL);
  src := replace(src,E'\r','');
  IF sig LIKE '%design_merge%' THEN
    src := replace(src,'"Roboto"','"Roboto", "serif", "monospace"');
  ELSIF sig LIKE '%design_valid%' THEN
    src := replace(src,$old$'{"schema_version":1,"model_id":"classico"}'::jsonb$old$,
      $new$jsonb_build_object('schema_version',1,'model_id',doc->>'model_id')
      OR private._pdv_model_base(doc->>'model_id') IS NULL$new$);
    src := replace(src,'public._pdv_design_default()',$new$private._pdv_model_base(doc->>'model_id')$new$);
  ELSE
    src := replace(src,'overrides jsonb;', 'overrides jsonb; model text;');
    src := replace(src,$old$published->'overrides' INTO overrides$old$,
      $new$published->'overrides',published->>'model_id' INTO overrides,model$new$);
    src := replace(src,'''classico''','coalesce(model,''classico'')');
  END IF;
  EXECUTE src;
  UPDATE private.pdv_e31_restore SET patched=md5(pg_get_functiondef(sig::regprocedure)) WHERE signature=sig;
 END LOOP;
END $patch$;
COMMIT;
