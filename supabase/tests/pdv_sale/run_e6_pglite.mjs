import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readdirSync } from 'node:fs';
import { createDb, IDS, read, root } from '../pdv_registers/bootstrap.mjs';
import { prepareDecimalDb } from '../pdv_decimal/bootstrap.mjs';

const { db, ok, q, as, expectErr, done } = await createDb();
const { T, O, OWNER, MANAGER, OTHER_OWNER, CASHIER, CASHIER2, KITCHEN } = IDS;
const one = async p => (await p).rows[0];
const { product, weighed } = await prepareDecimalDb(db);
const migrations = 'supabase/migrations/';
const files = readdirSync(root+'/'+migrations).filter(f=>/^2026120800(0[2-9]|10)00_/.test(f)).sort();
assert.equal(files.length,9);
const up = read(migrations + files.pop());
const down = read('supabase/rollback/20261208001000_pdv_e6_sale_down.sql');
const live = read('docs/pdv/codex/E6_live_definitions_staging.sql');
const constraint = live.match(/CONSTRAINT store_role_permissions_permission_check .*/)[0];
await db.exec(`
  ALTER TABLE store_role_permissions ADD ${constraint};
  ALTER TABLE order_items ADD CHECK ((item_kind='CUSTOM')=(product_id IS NULL));
  ALTER TABLE products DROP COLUMN sold_by_weight, ADD COLUMN cost_price numeric(14,4), ADD UNIQUE(tenant_id,id);
`);
for (const f of files) {
  await db.exec(read(migrations+f));
  if(f.includes('product_catalog')) await q('UPDATE products SET sold_by_weight=true WHERE id=$1',[weighed]);
}
await q('UPDATE products SET cost_price=22.1234 WHERE id=$1',[weighed]);
const defaults = "SELECT pg_get_functiondef('public._store_role_defaults(text)'::regprocedure) def";
await db.exec((await one(q(defaults))).def.replaceAll('\n','\r\n'));
const snapshot = async () => {
  const result = [];
  for (const sql of [
    "SELECT pg_get_functiondef(oid),proacl FROM pg_proc WHERE pronamespace IN ('public'::regnamespace,'private'::regnamespace) AND prokind='f' ORDER BY oid",
    "SELECT relname,relacl FROM pg_class WHERE relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY relname",
    "SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname",
    "SELECT * FROM information_schema.columns WHERE table_schema='public' ORDER BY table_name,ordinal_position",
    "SELECT conname,pg_get_constraintdef(oid) FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conrelid,conname",
  ]) result.push((await q(sql)).rows);
  return result;
};
const unit = { productId:product, quantity:2 };
async function golden() {
  await db.exec('BEGIN');
  try {
    await db.exec("ALTER TABLE orders ALTER COLUMN id SET DEFAULT '70000000-0000-0000-0000-000000000001'");
    return await as('authenticated',OWNER,async()=>{
      const result=[];
      for (const suffix of ['', '_v2']) {
        await db.exec('SAVEPOINT sale');
        const sale = await one(q(`SELECT process_pos_sale_atomic${suffix}($1,$2,'CASH') summary`,[T,JSON.stringify([unit])]));
        result.push(sale);
        await db.exec('RESET ROLE');
        result.push(await one(q(`SELECT product_id,quantity,total_price,stock_quantity FROM order_items i JOIN products p ON p.id=i.product_id`)));
        await db.exec('ROLLBACK TO sale');
      }
      return result;
    });
  } finally { await db.exec('ROLLBACK'); }
}
const original = (await one(q(defaults))).def;
await db.exec(original.replace("WHEN 'OWNER'", "WHEN 'ALTERADO'"));
await expectErr('recusa definição divergente',()=>db.exec(up),/PRECONDITION_FAILED/);
await db.exec('ROLLBACK');
await db.exec(original);
const before = await snapshot();
const legacy = await golden();
await db.exec(up);
await db.exec(down);
assert.deepEqual(await snapshot(),before);
ok('down restaura catálogo, ACLs, policies e função com CRLF',true);
await db.exec(up);
assert.deepEqual(await golden(),legacy);
ok('golden das duas RPCs legadas',true);
const refuse = async () => {
  await expectErr('rollback protegido',()=>db.exec(down),/ROLLBACK_REFUSED/);
  await db.exec('ROLLBACK');
};
await db.exec(`INSERT INTO order_items(order_id,product_id,item_kind,quantity,unit_cost)
  SELECT id,NULL,'CUSTOM',1,1 FROM orders LIMIT 1`);
await refuse();
await db.exec('DELETE FROM order_items WHERE unit_cost IS NOT NULL');
const permission = (uid,perm)=>one(as('authenticated',uid,()=>q('SELECT has_store_permission($1,$2) allowed',[T,perm]))).then(r=>r.allowed);
for(const user of [OWNER,MANAGER,CASHIER,KITCHEN]){
  for(const perm of ['pdv_sell','pdv_discount','pdv_price_override']){
    ok(perm+' '+user,await permission(user,perm)===(user!==KITCHEN && (user!==CASHIER || perm!=='pdv_price_override')));
  }
}
await q("INSERT INTO store_role_permissions VALUES ($1,'CASHIER','pdv_sell',false)",[T]);
await refuse();
ok('negação explícita',!(await permission(CASHIER,'pdv_sell')));
await db.exec("DELETE FROM store_role_permissions WHERE permission='pdv_sell'");
const save = (uid, number, name, tenant = T) => as('authenticated', uid, () => q(`SELECT public.pdv_save_register($1,NULL,$2,$3) id`, [tenant, number, name])).then(r => r.rows[0].id);
const R1 = await save(OWNER, 1, 'Caixa 1'); const R2 = await save(OWNER, 2, 'Caixa 2'); const R3 = await save(OWNER, 3, 'Caixa 3');
const RO = await save(OTHER_OWNER, 1, 'Caixa da Outra', O);
let ipN = 1;
const pair = async (uid, reg, kind = 'POS', tenant = T) => {
  const c = (await one(as('authenticated', uid, () => q(`SELECT public.pdv_create_pairing_code($1,$2,$3,NULL) c`, [tenant, kind, reg])))).c;
  const r = (await one(as('anon', null, () => q(`SELECT public.pdv_redeem_pairing_code($1,NULL,NULL) r`, [c.code]), `198.51.100.${ipN++}`))).r;
  if (!r.ok) throw new Error('pareamento falhou ' + JSON.stringify(r));
  return r;
};
const P1 = await pair(OWNER, R1); const P2 = await pair(OWNER, R2); const PFREE = await pair(OWNER, null);
const PDISPLAY = await pair(OWNER, R3, 'CUSTOMER_DISPLAY'); const PO = await pair(OTHER_OWNER, RO, 'POS', O);
const open = (uid, token, amount, reg = null) => as('authenticated', uid, () => q(`SELECT public.pdv_open_cash_session($1,$2,$3) s`, [token, amount, reg])).then(r => r.rows[0].s);
const pix = amount=>({method:'PIX',amount});
const cash = (amount,received)=>({method:'CASH',amount,received});
const custom = {kind:'CUSTOM',name:'Avulso',unitPrice:3,quantity:1};
const sell = async ({uid=CASHIER,device=P1,items=[unit],payments=[pix(2)],key=randomUUID(),coupon=null}={})=>
  (await one(as(uid?'authenticated':'anon',uid,()=>q(
    'SELECT pos_sale_v3($1,$2,$3,$4,p_coupon_code=>$5) result',
    [device.device_token, JSON.stringify(items), JSON.stringify(payments),key,coupon])))).result;
const denied = (input,code)=>expectErr(code,()=>sell(input),new RegExp(code));
await denied({},'CASH_SESSION_REQUIRED');
await open(CASHIER,P1.device_token,0);
await denied({items:{}},'INVALID_ITEMS');
await denied({payments:{}},'INVALID_PAYMENTS');
await q("UPDATE tenant_modules SET enabled=false WHERE tenant_id=$1 AND module_key='pos'",[T]);
await denied({},'PDV_V2_DISABLED');
await q("UPDATE tenant_modules SET enabled=true WHERE tenant_id=$1 AND module_key='pos'",[T]);
await q("UPDATE staff_profiles SET active=false WHERE user_id=$1",[CASHIER]);
await denied({},'POS_FORBIDDEN');
await q("UPDATE staff_profiles SET active=true WHERE user_id=$1",[CASHIER]);
await denied({uid:null},'permission denied');
await denied({uid:CASHIER2},'CASH_SESSION_REQUIRED');
await denied({device:P2},'CASH_SESSION_REQUIRED');
await denied({device:PFREE},'CASH_SESSION_REQUIRED');
await denied({device:PDISPLAY},'DEVICE_NOT_PAIRED');
await denied({device:PO},'POS_FORBIDDEN');
await denied({uid:KITCHEN},'POS_FORBIDDEN');
await denied({items:[custom]},'PRICE_OVERRIDE_REQUIRED');
const key=randomUUID();
const sale=await sell({key});
assert.deepEqual(await sell({key}),{...sale,replayed:true});
await db.exec('BEGIN');
try {
  await q("UPDATE pdv_cash_sessions SET status='CLOSED', closed_at=now() WHERE id=$1",[sale.cashSessionId]);
  assert.deepEqual(await sell({key}),{...sale,replayed:true});
  ok('replay apos fechar caixa',true);
} finally { await db.exec('ROLLBACK'); }
ok('replay e quantidade inteira',sale.items[0].quantity===2 && sale.total_amount===2);
await denied({key,items:[{...unit,quantity:1}]},'IDEMPOTENCY_CONFLICT');
ok('sem duplicação', (await one(q('SELECT count(*)::int n FROM pdv_sale_payments'))).n===1);
const split = await sell({items:[{productId:weighed,quantity:0.3}],payments:[cash(10,20),pix(4.97)]});
assert.deepEqual(split.payments,[
  {method:'CASH',amount:10,received:20,change:10},
  {method:'PIX',amount:4.97,received:null,change:0},
]);
ok('0,300 kg e troco', split.total_amount===14.97 && split.payment.method==='CASH');
const checkSale = async (name,sql,id=split.order_id)=>ok(name,(await one(q(sql,[id]))).valid);
await checkSale('custo e estoque',`SELECT unit_cost=22.1234 AND quantity=0.3 AND stock_quantity=4.7 valid
  FROM order_items i JOIN products p ON p.id=i.product_id WHERE order_id=$1`);
await q('UPDATE products SET cost_price=30 WHERE id=$1',[weighed]);
await checkSale('snapshot permanece após mudança de custo','SELECT unit_cost=22.1234 valid FROM order_items WHERE order_id=$1');
await checkSale('ledger exato',`SELECT count(*)=1 AND sum(quantity)=-0.3 AND max(previous_stock)=5 AND min(new_stock)=4.7 valid
  FROM inventory_movements WHERE reference_id=$1`);
await checkSale('pagamentos',`SELECT count(*)=2 AND sum(amount)=14.97 AND sum(change_amount)=10 valid
  FROM pdv_sale_payments WHERE order_id=$1`);
await checkSale('gaveta',`SELECT count(*)=2 AND sum(amount)=14.97 AND sum(amount) FILTER(WHERE method='CASH')=10 valid
  FROM pdv_cash_movements WHERE kind='SALE' AND order_id=$1`);
await checkSale('pedido e histórico',`SELECT operator_id='${CASHIER}' AND register_id='${R1}' AND pdv_device_id IS NOT NULL
  AND cash_session_id='${split.cashSessionId}' AND o.status='DELIVERED' AND h.note='Venda registrada no PDV' valid
  FROM orders o JOIN order_status_history h ON h.order_id=o.id WHERE o.id=$1`);
for(const [payments,code] of [
  [[pix(1)],'PAYMENT_TOTAL_MISMATCH'],[[cash(2,1)],'INVALID_RECEIVED'],
  [[{...pix(2),received:3}],'INVALID_RECEIVED'],[Array(5).fill(pix(0.4)),'INVALID_PAYMENTS'],
  [[pix('2')],'INVALID_PAYMENT'],[[pix(2.001)],'INVALID_PAYMENT'],[[cash(2,2.001)],'INVALID_RECEIVED'],
  [[cash(2,'3')],'INVALID_RECEIVED'],[[{...pix(2),change:1}],'INVALID_PAYMENT'],
  [[], 'INVALID_PAYMENTS'],[[pix(0)],'INVALID_PAYMENT'],
]) await denied({payments},code);
for(const [uid,n] of [[CASHIER,3],[CASHIER2,0],[MANAGER,3],[OTHER_OWNER,0]]) {
  ok('RLS '+uid,(await one(as('authenticated',uid,()=>q('SELECT count(*)::int n FROM pdv_sale_payments')))).n===n);
}
for(const sql of ['UPDATE pdv_sale_payments SET amount=1','DELETE FROM pdv_sale_payments']){
  await expectErr(sql,()=>q(sql),/PAYMENT_IMMUTABLE/);
}
await expectErr('sem insert direto',()=>as('authenticated',OWNER,()=>q('INSERT INTO pdv_sale_payments DEFAULT VALUES')),/permission denied/);
await q("INSERT INTO store_role_permissions VALUES ($1,'CASHIER','pdv_price_override',true)",[T]);
for (const patch of [{name:' '},{unitPrice:0},{quantity:1.5},{quantity:1000},{unitPrice:'3'}]) {
  await denied({items:[{...custom,...patch}]},'INVALID_CUSTOM');
}
const extra=await sell({items:[custom],payments:[{method:'OTHER',amount:3}]});
ok('OTHER compatível',extra.payment.method==='CASH' && extra.payments[0].method==='OTHER');
await checkSale('avulso sem produto, custo, estação ou estoque',`SELECT item_kind='CUSTOM' AND product_id IS NULL
  AND unit_cost IS NULL AND station IS NULL AND NOT EXISTS(SELECT FROM inventory_movements WHERE reference_id=$1::text) valid
  FROM order_items WHERE order_id=$1::uuid`,extra.order_id);
await q("INSERT INTO store_role_permissions VALUES ($1,'CASHIER','pdv_discount',false)",[T]);
await denied({coupon:'PERCENT'},'DISCOUNT_FORBIDDEN');
await q("DELETE FROM store_role_permissions WHERE permission='pdv_discount'");
await q(`INSERT INTO coupons(tenant_id,code,discount_type,discount_value) VALUES
  ($1,'PERCENT','PERCENTAGE',10),($1,'FIXED','FIXED_AMOUNT',4)`,[T]);
for(const [coupon,discount] of [['PERCENT',0.2],['FIXED',2]]){
  const mixed=await sell({items:[unit,custom],coupon,payments:[pix(5-discount)]});
  ok(coupon+' só catálogo',mixed.discount===discount && mixed.items.find(i=>!i.product_id).discount_amount===0);
}
const cards=await sell({payments:['CREDIT_CARD','DEBIT_CARD'].map(method=>({method,amount:1}))});
ok('empate mantém primeiro',cards.payment.method==='CREDIT_CARD');
await checkSale('cartões na E5',`SELECT array_agg(method ORDER BY method)=ARRAY['CREDIT','DEBIT'] valid
  FROM pdv_cash_movements WHERE order_id=$1`,cards.order_id);
// PGlite tem uma conexão. Antes de qualquer UPDATE, xmax comprova o lock da precificação.
await db.exec('BEGIN');
try {
  await q('SELECT * FROM _price_items($1,$2,true)',[T,JSON.stringify([unit])]);
  ok('FOR UPDATE na precificação',(await one(q('SELECT xmax::text=pg_current_xact_id()::text locked FROM products WHERE id=$1',[product]))).locked);
} finally { await db.exec('ROLLBACK'); }
await open(OWNER,PFREE.device_token,0,R3);
const freeSale=await sell({uid:OWNER,device:PFREE});
await checkSale('caixa escolhido na abertura',`SELECT register_id='${R3}' valid FROM orders WHERE id=$1`,freeSale.order_id);
await open(CASHIER2,P2.device_token,0);
await q('UPDATE products SET stock_quantity=2 WHERE id=$1',[product]);
await sell();
await denied({uid:CASHIER2,device:P2},'OUT_OF_STOCK');
ok('último estoque vendido uma vez',(await one(q('SELECT stock_quantity=0 empty FROM products WHERE id=$1',[product]))).empty);
await q('UPDATE pdv_devices SET revoked_at=now() WHERE register_id=$1',[R1]);
await denied({},'DEVICE_NOT_PAIRED');
await db.exec("DELETE FROM store_role_permissions WHERE permission='pdv_price_override'");
await refuse();
done();
