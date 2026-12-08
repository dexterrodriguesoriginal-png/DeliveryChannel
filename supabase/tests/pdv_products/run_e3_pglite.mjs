import { createDb, extractFn, IDS, read, strip } from '../pdv_registers/bootstrap.mjs';

const catalog = '20261208000400_pdv_e3_product_catalog';
const costs = '20261208000500_pdv_e3_product_cost_history';
const save = '20261208000600_pdv_e3_save_product';
const initial = 'supabase/migrations/20260922000001_initial_schema.sql';
const permissions = 'supabase/migrations/20261103000100_entrega1.sql';
const { db, ok, q, as, expectErr, done } = await createDb();
const { T, O, OWNER, OTHER_OWNER, MANAGER, CASHIER } = IDS;
const sql = read(initial);
await db.exec(sql.slice(sql.indexOf('CREATE TABLE IF NOT EXISTS public.categories'), sql.indexOf('-- Tabela 11:')));
await db.exec(extractFn(
  'supabase/migrations/20261006000100_n1_foundations_preflight_order_hardening_payment_settings.sql',
  'CREATE OR REPLACE FUNCTION public.has_tenant_scoped_role(',
));
await db.exec(extractFn(
  'supabase/migrations/20260924000008_email_confirmation_first_tenant.sql',
  'CREATE OR REPLACE FUNCTION public.has_tenant_role(',
));
await db.exec(extractFn(initial, 'CREATE OR REPLACE FUNCTION public.is_ceo('));
await db.exec(`
  ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
  GRANT SELECT, INSERT, UPDATE, DELETE ON public.products TO authenticated;
  GRANT SELECT ON public.categories TO authenticated; -- a base real já concede; a fatia do teste não
`);
await db.exec(sql.slice(sql.indexOf('CREATE POLICY "products_staff_select"')).split('-- ----')[0]);
await db.exec('ALTER TABLE public.products ADD COLUMN stock_is_resale boolean NOT NULL DEFAULT false, ADD COLUMN is_demo boolean NOT NULL DEFAULT false');
// Base real do estoque (fase 1): colunas, UNIQUE (tenant_id, id) e o gatilho UPDATE OF unit que bloqueia ALTER TYPE (visto no staging).
await db.exec(`ALTER TABLE public.products
  ADD COLUMN stock_unit varchar(2) NOT NULL DEFAULT 'un' CHECK (stock_unit IN ('un', 'kg', 'g', 'l', 'ml')),
  ADD COLUMN min_stock numeric(14,3) NOT NULL DEFAULT 5 CHECK (min_stock >= 0),
  ADD CONSTRAINT products_tenant_id_id_key UNIQUE (tenant_id, id),
  ADD CONSTRAINT products_tenant_id_id_stock_key UNIQUE (tenant_id, id)`);
await db.exec(extractFn('supabase/migrations/20261020003100_stock_phase1.sql', 'CREATE OR REPLACE FUNCTION public._stock_product_defaults()', '$$;'));
await db.exec(`CREATE TRIGGER stock_product_defaults BEFORE INSERT OR UPDATE OF unit, min_stock_alert ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._stock_product_defaults()`);
await db.exec(read(permissions).split('\n').filter(line => /^CREATE POLICY entrega1_.* ON public\.products /.test(line)).join('\n'));

const snapshot = async () => (await q(`
  SELECT
    (SELECT jsonb_agg(to_jsonb(a) - 'ordinal_position' ORDER BY table_name, ordinal_position)
       FROM information_schema.columns a WHERE table_schema = 'public') AS columns,
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY tablename, policyname)
       FROM pg_policies p WHERE schemaname = 'public') AS policies,
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY indexname)
       FROM pg_indexes i WHERE schemaname = 'public') AS indexes,
    (SELECT jsonb_agg(pg_get_triggerdef(t.oid) ORDER BY t.tgrelid, t.tgname)
       FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
       WHERE c.relnamespace = 'public'::regnamespace AND NOT t.tgisinternal) AS triggers,
    (SELECT jsonb_agg(pg_get_constraintdef(c.oid) ORDER BY conrelid, conname)
       FROM pg_constraint c WHERE connamespace = 'public'::regnamespace) AS constraints,
    (SELECT jsonb_agg(pg_get_functiondef(p.oid) ORDER BY p.oid::regprocedure::text)
       FROM pg_proc p WHERE pronamespace = 'public'::regnamespace AND prokind = 'f') AS functions,
    (SELECT jsonb_agg(to_jsonb(g) ORDER BY table_name, grantee, privilege_type)
       FROM information_schema.table_privileges g WHERE table_schema = 'public') AS grants
`)).rows[0];
const before = await snapshot();
const insert = async (tenant, cost, unit = 'un') => (await q(`
  INSERT INTO public.products (tenant_id, name, image_url, price, cost_price, unit)
  VALUES ($1, 'Produto', '', 10, $2, $3) RETURNING id
`, [tenant, cost, unit])).rows[0].id;
const a = await insert(T, 2, 'garrafa');
const b = await insert(O, null);
const category = (await q("INSERT INTO categories (tenant_id, name, image_url) VALUES ($1, 'Bebidas', '/bebidas.png') RETURNING id", [T])).rows[0].id;

for (const name of [catalog, costs, save]) await db.exec(strip(read(`supabase/migrations/${name}.sql`)));
const own = (fn) => as('authenticated', OWNER, fn);
const other = (fn) => as('authenticated', OTHER_OWNER, fn);
const extra = (tenant, product, code) => q('INSERT INTO product_barcodes(tenant_id, product_id, code) VALUES ($1, $2, $3)', [tenant, product, code]);
const main = (product, code) => q('UPDATE products SET barcode = $2 WHERE id = $1', [product, code]);
const history = (product) => q('SELECT cost::text, source, created_by FROM product_cost_history WHERE product_id = $1 ORDER BY effective_from', [product]).then(r => r.rows);

ok('backfill preserva custo existente e registra custo desconhecido', (await history(a))[0]?.cost === '2.0000' && (await history(b))[0]?.cost === null);
ok('dono altera produto legado sem trocar a unidade', (await own(() => q("UPDATE products SET name = 'Bebida' WHERE id = $1 RETURNING unit", [a]))).rows[0]?.unit === 'garrafa');
const c = await own(() => insert(T, 0));
const d = await own(() => insert(T, null));
ok('inserção registra zero e ignora custo ausente', (await history(c))[0]?.cost === '0.0000' && (await history(d)).length === 0);
await own(() => q('UPDATE products SET cost_price = 3 WHERE id = $1', [a]));
await own(() => q('UPDATE products SET name = name, cost_price = cost_price WHERE id = $1', [a]));
await own(() => q('UPDATE products SET cost_price = NULL WHERE id = $1', [a]));
const changes = await own(() => history(a));
ok('histórico registra alterações reais e autor, inclusive remoção do custo',
  changes.map(row => row.cost).join('|') === '2.0000|3.0000|' && changes[2].source === 'update' &&
  changes.slice(1).every(row => row.created_by === OWNER));
ok('gerente sem view_finances não lê histórico', (await as('authenticated', MANAGER, () => history(a))).length === 0);
ok('outra loja não lê histórico', (await other(() => history(a))).length === 0);
for (const statement of ['INSERT INTO product_cost_history DEFAULT VALUES', 'UPDATE product_cost_history SET cost = 100', 'DELETE FROM product_cost_history']) {
  await expectErr(`histórico bloqueia ${statement.split(' ')[0]}`, () => own(() => q(statement)), /permission denied/);
}

await own(() => main(c, '00123'));
await other(() => extra(O, b, '00123'));
await own(() => extra(T, c, '00456'));
await other(() => main(b, '00456'));
ok('mesmo código permitido em lojas diferentes', (await q('SELECT * FROM product_barcodes')).rows.length === 2);
await expectErr('principal e extra na mesma loja colidem', () => own(() => extra(T, d, '00123')), /duplicate key/);
await expectErr('extra e principal na mesma loja colidem', () => own(() => main(d, '00456')), /duplicate key/);
await expectErr('dois códigos principais na mesma loja colidem', () => own(() => main(d, '00123')), /duplicate key/);
await expectErr('dois códigos extras na mesma loja colidem', () => own(() => extra(T, d, '00456')), /duplicate key/);
ok('caixa só lê códigos da própria loja', (await as('authenticated', CASHIER, () => q('SELECT code FROM product_barcodes'))).rows.map(row => row.code).join() === '00456');
await expectErr('outra loja não escreve códigos', () => other(() => extra(T, c, '00999')), /row-level security/);
await expectErr('vínculo a produto de outra loja é recusado', () => own(() => extra(T, b, '00999')), /foreign key/);
for (const table of ['product_barcodes', 'product_cost_history']) {
  await expectErr(`anon não lê ${table}`, () => as('anon', null, () => q(`SELECT * FROM ${table}`)), /permission denied/);
}

const plu = (id, code) => q('UPDATE products SET scale_plu = $2, unit = $3, sold_by_weight = true WHERE id = $1', [id, code, 'kg']);
await own(() => plu(c, '0123'));
await other(() => plu(b, '0123'));
await expectErr('PLU único por loja', () => own(() => plu(d, '0123')), /duplicate key/);
await expectErr('PLU exige quatro a seis dígitos', () => own(() => plu(d, 'ABC')), /check constraint/);
await own(() => q('DELETE FROM products WHERE id = $1', [c]));
await own(() => main(d, '00456'));
await own(() => extra(T, d, '00123'));
ok('exclusão libera código principal e extra', true);

const saveProduct = (id, fields, codes) => q(
  'SELECT (public.pdv_save_catalog_product($1, $2, $3::jsonb, $4::text[])).id',
  [T, id, JSON.stringify(fields), codes],
).then(r => r.rows[0]?.id);
const fields = {
  name: 'Queijo', image_url: '', price: 20, cost_price: 7, stock_quantity: 0,
  unit: 'kg', sold_by_weight: true, is_active: true, is_featured: false,
  stock_is_resale: false, scale_plu: '0023', barcode: '00555',
};
const saved = await own(() => saveProduct(null, fields, ['00666']));
ok('formulário salva produto, código adicional e custo inicial', Boolean(saved) && (await history(saved))[0]?.cost === '7.0000');
await own(() => saveProduct(saved, { barcode: '00666' }, ['00555']));
ok('formulário troca código principal e adicional na mesma operação',
  (await q('SELECT barcode FROM products WHERE id = $1', [saved])).rows[0]?.barcode === '00666');
await expectErr('formulário rejeita código já usado', () => own(() => saveProduct(saved, { cost_price: 99 }, ['00123'])), /duplicate key/);
const afterFailedSave = await q('SELECT code FROM product_barcodes WHERE product_id = $1', [saved]);
ok('falha no código preserva códigos e histórico de custos', afterFailedSave.rows[0]?.code === '00555' && (await history(saved)).length === 1);
await expectErr('outra loja não usa a gravação do formulário', () => other(() => saveProduct(saved, {}, [])), /FORBIDDEN/);
await expectErr('anon não executa a gravação do formulário', () => as('anon', null, () => saveProduct(saved, {}, [])), /permission denied/);

// --- Revisão: restrições novas, privilégios exatos, funções SECURITY DEFINER, backfill repetido ---
const weighed = await own(() => insert(T, 1));
await expectErr('produto por peso exige kg ou g', () => own(() => q("UPDATE products SET sold_by_weight = true, unit = 'un' WHERE id = $1", [weighed])), /products_pdv_weight_check/);
await expectErr('PLU exige produto vendido por peso', () => own(() => q("UPDATE products SET scale_plu = '9999' WHERE id = $1", [weighed])), /products_pdv_plu_check/);
await expectErr('código principal exige unidade un, kg ou g', () => own(() => q("UPDATE products SET unit = 'lata', barcode = '777' WHERE id = $1", [weighed])), /products_pdv_unit_check/);
await expectErr('caixa não grava produto pelo formulário', () => as('authenticated', CASHIER, () => saveProduct(null, fields, [])), /FORBIDDEN/);
await expectErr('formulário recusa unidade inválida', () => own(() => saveProduct(null, { ...fields, scale_plu: null, barcode: null, sold_by_weight: false, unit: 'caixa' }, [])), /INVALID_UNIT/);
const foreignCategory = (await q("INSERT INTO categories (tenant_id, name, image_url) VALUES ($1, 'Outra', '') RETURNING id", [O])).rows[0].id;
await expectErr('formulário recusa categoria de outra loja', () => own(() => saveProduct(null, { ...fields, scale_plu: null, barcode: null, sold_by_weight: false, unit: 'un', category_id: foreignCategory }, [])), /INVALID_CATEGORY/);
await expectErr('formulário não edita produto de outra loja', () => own(() => saveProduct(b, { name: 'x' }, [])), /NOT_FOUND/);
ok('caixa não lê histórico de custos', (await as('authenticated', CASHIER, () => history(a))).length === 0);
const privileges = (await q(`SELECT table_name, grantee, privilege_type FROM information_schema.table_privileges
  WHERE table_schema = 'public' AND table_name IN ('product_cost_history', 'product_barcodes', 'pdv_product_barcode_keys')
    AND grantee IN ('anon', 'authenticated', 'service_role', 'PUBLIC') ORDER BY 1, 2, 3`)).rows.map(r => `${r.table_name}:${r.grantee}:${r.privilege_type}`).join();
ok('privilégios exatos: histórico só SELECT, códigos CRUD sem anon, chaves fechadas',
  privileges === ['product_barcodes:authenticated:DELETE', 'product_barcodes:authenticated:INSERT', 'product_barcodes:authenticated:SELECT', 'product_barcodes:authenticated:UPDATE',
    'product_barcodes:service_role:DELETE', 'product_barcodes:service_role:INSERT', 'product_barcodes:service_role:SELECT', 'product_barcodes:service_role:UPDATE',
    'product_cost_history:authenticated:SELECT', 'product_cost_history:service_role:SELECT'].join(), privileges);
const definers = (await q(`SELECT proname, prosecdef, proconfig::text cfg FROM pg_proc WHERE pronamespace = 'public'::regnamespace
  AND proname IN ('_pdv_sync_barcode_key', '_pdv_record_product_cost', 'pdv_save_catalog_product') ORDER BY 1`)).rows;
ok('funções do E3 com search_path fixo; gatilhos são DEFINER e a gravação do formulário é INVOKER',
  definers.length === 3 && definers.every(f => /search_path=/.test(f.cfg) && !/public/.test(f.cfg)) &&
  definers.find(f => f.proname === 'pdv_save_catalog_product').prosecdef === false &&
  definers.filter(f => f.proname !== 'pdv_save_catalog_product').every(f => f.prosecdef), JSON.stringify(definers));
const backfillCount = async () => (await q("SELECT count(*)::int n FROM product_cost_history WHERE source = 'backfill'")).rows[0].n;
const backfillSql = read(`supabase/migrations/${costs}.sql`).split('-- Record the current state')[1].split('NOTIFY')[0].replace(/^[^\n]*\n/, '');
await db.exec(backfillSql);
const backfillOnce = await backfillCount();
await db.exec(backfillSql);
ok('backfill repetido não duplica (no máximo uma linha por produto)', backfillOnce === await backfillCount() &&
  (await q("SELECT count(*)::int n FROM (SELECT 1 FROM product_cost_history WHERE source = 'backfill' GROUP BY tenant_id, product_id HAVING count(*) > 1) d")).rows[0].n === 0);

// --- Rollback: recusa com dados novos e volta idêntico sem eles ---
await db.exec(strip(read(`supabase/rollback/${save}_down.sql`)));
for (const name of [costs, catalog]) {
  await expectErr(`rollback ${name.slice(0, 14)} recusa com dados novos`, async () => {
    try { await db.exec(strip(read(`supabase/rollback/${name}_down.sql`))); } finally { await db.exec('ROLLBACK'); }
  }, /ROLLBACK_REFUSED/);
}
await db.exec(`
  DELETE FROM product_barcodes;
  DELETE FROM products WHERE barcode IS NOT NULL OR scale_plu IS NOT NULL OR sold_by_weight;
  DELETE FROM product_cost_history WHERE source <> 'backfill';
`);
for (const name of [costs, catalog]) await db.exec(strip(read(`supabase/rollback/${name}_down.sql`)));

ok('rollback restaura esquema, permissões e políticas', JSON.stringify(await snapshot()) === JSON.stringify(before));
ok('rollback preserva imagem preexistente', (await q('SELECT image_url FROM categories WHERE id = $1', [category])).rows[0]?.image_url === '/bebidas.png');
await db.close();
done();
