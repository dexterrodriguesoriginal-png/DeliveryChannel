import { createDb, extractFn, IDS, read, strip } from '../pdv_registers/bootstrap.mjs';

const catalog = '20261208000400_pdv_e3_product_catalog';
const costs = '20261208000500_pdv_e3_product_cost_history';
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
`);
await db.exec(sql.slice(sql.indexOf('CREATE POLICY "products_staff_select"')).split('-- ----')[0]);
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

for (const name of [catalog, costs]) await db.exec(strip(read(`supabase/migrations/${name}.sql`)));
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

for (const name of [costs, catalog]) await db.exec(strip(read(`supabase/rollback/${name}_down.sql`)));
ok('rollback restaura esquema, permissões e políticas', JSON.stringify(await snapshot()) === JSON.stringify(before));
ok('rollback preserva imagem preexistente', (await q('SELECT image_url FROM categories WHERE id = $1', [category])).rows[0]?.image_url === '/bebidas.png');
await db.close();
done();
