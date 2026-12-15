# Codex — PDV v2, Etapa E6: `pos_sale_v3` (venda do PDV novo com caixa, pagamentos divididos e custo)

## 0. PRIMEIRO PASSO (obrigatório, antes de qualquer coisa)
```
git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e6 origin/feat/pdv-v2
```
- Trabalhe SOMENTE no branch `codex/pdv-e6`; abra o PR para `feat/pdv-v2` (NUNCA para `main`, nunca push em main/feat direto, nunca force push).
- Commits pequenos por etapa (migração → testes PGlite → repositório TS → docs). Se a cota acabar, o que já foi commitado não se perde.
- Não toque produção nem staging. Não coloque segredos/chaves/URLs de banco em nenhum arquivo.
- Leia antes: `docs/pdv/plano_pdv.md` (seções 4.3, 4.4, 5.1–5.3 e a linha E6 da tabela de etapas) e as migrações `20261208000100` (staff), `000200` (E4 caixas/aparelhos), `000300` (E5 sessões de caixa), `000400–000600` (E3 produto/custo/peso) e `000700–000900` (E2 quantidade decimal).
- Definições VIVAS do staging (lidas hoje, após E2) das funções/tabelas que esta etapa usa: `docs/pdv/codex/E6_live_definitions_staging.sql`. Elas são a fonte da verdade para qualquer patch guardado. Se precisar de uma definição que não está lá, PARE e diga qual (não invente).

## 1. Objetivo
Nova RPC `public.pos_sale_v3` para o PDV novo (tela cheia). A RPC antiga `process_pos_sale_atomic`/`_v2` continua igual, byte a byte (o PDV atual `PDVModal.tsx` segue usando-a). Escopo só servidor + repositório TS + testes; NENHUMA tela nesta etapa.

## 2. Banco (migrações novas a partir de `20261208001000`, cada uma com rollback em `supabase/rollback/*_down.sql`)
Padrão obrigatório (igual E2/E3/E4/E5): `BEGIN; SET LOCAL lock_timeout='5s'; SET LOCAL search_path=pg_catalog;`, pré-condições que abortam com `PRECONDITION_FAILED: ...`, objetos com nome qualificado, `SECURITY DEFINER SET search_path=''`, `REVOKE ALL ... FROM PUBLIC, anon` e `GRANT EXECUTE` explícito só a `authenticated`. Função viva que precisar mudar: patch GUARDADO (md5/fragmento exato do texto vivo do anexo, como em `20261208000700`), guardando o texto original numa tabela `private.pdv_e6_*_restore` para o rollback restaurar byte a byte. Rollbacks recusam (`ROLLBACK_REFUSED: ...`) quando houver perda de dados (ex.: já existem vendas v3 / pagamentos).

### 2.1 ATENÇÃO: `public.order_payments` JÁ EXISTE
É a tabela dos pagamentos ONLINE por provedor (Mercado Pago/PagBank/PIX manual: provider, provider_payment_id, status 'creating', brcode, lease_until...). NÃO altere nem reutilize. Crie uma tabela nova:
- `public.pdv_sale_payments`: `id uuid pk default gen_random_uuid(), tenant_id uuid not null, order_id uuid not null references orders, cash_session_id uuid not null references pdv_cash_sessions, method text not null check (method in ('CASH','PIX','CREDIT_CARD','DEBIT_CARD','OTHER')), amount numeric(12,2) not null check (amount > 0), received_amount numeric(12,2) null, change_amount numeric(12,2) not null default 0 check (change_amount >= 0), reference text null (<= 120), created_by uuid not null, created_at timestamptz not null default now()`; checks: só CASH pode ter troco/received; `received_amount = amount + change_amount` quando informado. Só anexar: trigger que bloqueia UPDATE/DELETE (mesmo padrão de `_pdv_cash_movements_immutable`). RLS ligada; SELECT: operador só da própria sessão, gerente/dono via a mesma regra de `_pdv_can_view_cash`; nenhuma escrita direta (sem políticas de INSERT/UPDATE/DELETE; sem GRANT de escrita a anon/authenticated). Índices por (tenant_id, order_id) e (cash_session_id).

### 2.2 `order_items.unit_cost`
`ALTER TABLE public.order_items ADD COLUMN unit_cost numeric(12,4) NULL` (sem default → sem reescrita). É o snapshot de `products.cost_price` no momento da venda (E3). Pedidos antigos ficam NULL. Cuidado: E2 colocou guardas em `order_items.quantity`; não mexa em quantity nem no índice `menu_best_sellers_items_idx`. Rollback: `ROLLBACK_REFUSED` se houver unit_cost não nulo (ou documente e teste a alternativa).

### 2.3 Permissões (plano 4.3)
`store_role_permissions_permission_check` é uma lista fechada (ver anexo). Nesta etapa adicione SOMENTE `pdv_sell`, `pdv_discount`, `pdv_price_override`. Padrões (`_store_role_defaults`, patch guardado): OWNER/MANAGER todas; CASHIER `pdv_sell` + `pdv_discount`; demais papéis nenhuma. Garanta que `has_store_permission`/`_store_user_permission` retornam o esperado para lojas que não têm linhas explícitas (padrões) e para lojas com linhas. Rollback recusa se houver linhas com essas permissões gravadas (ou remove só as que a própria migração inseriu — documente e teste).

### 2.4 `public.pos_sale_v3(p_device_token text, p_items jsonb, p_payments jsonb, p_idempotency_key uuid, p_customer_name text default null, p_customer_phone text default null, p_customer_id uuid default null, p_coupon_code text default null, p_notes text default null) returns jsonb`
Regras (o servidor revalida tudo):
1. Aparelho: `_pdv_device_by_token(p_device_token)` → loja/caixa; aparelho revogado/inválido/kind≠POS → erro. Mesma checagem de flag/ferramenta que as RPCs E4/E5 usam para o PDV v2 (veja como `pdv_open_cash_session` faz e reuse; hoje o PDV v2 está ligado só na loja de teste).
2. Operador = `auth.uid()`; precisa ser membro ativo da loja (staff_profiles/tenant_users como E5) e ter `pdv_sell`.
3. Sessão: exige sessão OPEN do operador NESSE caixa (decisão aprovada: vender só com caixa aberto). Sem sessão → `CASH_SESSION_REQUIRED`. Sessão de outro operador/caixa → erro.
4. Itens: linhas de catálogo passam por `public._price_items` (já aceita decimal para `sold_by_weight`, E2) e pelo MESMO caminho de gravação/estoque da venda atual (`_insert_order_lines` → `_carousel_insert_base`, que faz o baixa de estoque com FOR UPDATE e o ledger). Não duplique a lógica de preço/estoque.
   Item avulso (F10): `{"kind":"CUSTOM","name":"...","unitPrice":12.5,"quantity":1,"notes":"..."}` → `order_items.item_kind='CUSTOM'`, `product_id NULL`, sem estoque; exige `pdv_price_override`; nome 1..80, preço 0.01..99999.99, quantidade inteira 1..999. Verifique as constraints/triggers reais de order_items (`_carousel_order_guard`, `order_item_product_options_snapshot`, dine-in) para item sem produto e teste.
   Desconto/cupom: mesmo cálculo de hoje (`_coupon_*`); itens CUSTOM ficam fora da base do cupom (documente). Desconto manual NÃO entra nesta etapa.
5. `unit_cost` = `products.cost_price` da linha no momento (NULL se não houver; CUSTOM = NULL).
6. Pagamentos `p_payments`: array 1..4 de `{"method":"CASH|PIX|CREDIT_CARD|DEBIT_CARD|OTHER","amount":10.00,"received":20.00?,"reference":"..."}`. Soma dos amount == total do pedido exatamente (centavos), senão `PAYMENT_TOTAL_MISMATCH`. Só CASH aceita `received` (>= amount); troco = received − amount. Valores com no máx. 2 casas, como número JSON (string → erro). `orders.payment_method` (lista fechada atual: PIX|CREDIT_CARD|DEBIT_CARD|CASH): use o método de maior valor (empate: o primeiro); OTHER conta como... decida e documente (não amplie a constraint de orders nesta etapa).
7. Na MESMA transação do pedido: `orders.operator_id, register_id, cash_session_id, pdv_device_id` preenchidos; uma linha em `pdv_sale_payments` por pagamento; movimentos `SALE` em `pdv_cash_movements` (veja kinds/colunas reais de E5; para CASH o valor que fica na gaveta é amount, não received). Status do pedido e histórico iguais ao PDV atual (DELIVERED, "Venda registrada no PDV").
8. Idempotência: mesma `p_idempotency_key` + mesmo payload → devolve o mesmo resumo sem duplicar nada; mesma chave com payload diferente → `IDEMPOTENCY_CONFLICT`. Concorrência: duas vendas paralelas não vendem estoque além do disponível (caminho FOR UPDATE atual).
9. Retorno: o mesmo resumo de `_checkout_order_summary` + `payments` (method, amount, received, change) + `cashSessionId`. Quantidades inteiras continuam saindo como `2` (não `2.000`).
10. Mensagens de erro em português, com código prefixado (padrão do projeto). Rate limit como a RPC atual, se ela tiver.

## 3. TypeScript
- `src/repositories/pdvSaleRepository.ts`: `createPdvSale(input)` chamando `pos_sale_v3` com tipos estritos (itens de catálogo, CUSTOM, pagamentos), conversão de erros conhecidos para mensagens; quantidade decimal só para produto vendido por peso (máx. 3 casas) — não altere os arredondamentos de propósito em `fulfillmentPricing.ts`, `purchaseOrigin.ts`, `reorder.ts`, `upsellRepository.ts`.
- Tipos Supabase gerados/manuais: atualize só o necessário. Testes vitest do repositório (mock do client).

## 4. Testes obrigatórios (PGlite, novo `supabase/tests/pdv_sale/run_e6_pglite.mjs` sobre `supabase/tests/pdv_registers/bootstrap.mjs`, aplicando as migrações REAIS até 000900 + as novas; triggers reais de order_items/orders/stock)
1. Up → down → up com `pg_get_functiondef`, ACLs, policies e colunas idênticos ao estado anterior após o down (inclui `_store_role_defaults` byte a byte) e `ROLLBACK_REFUSED` com dados.
2. Venda sem sessão → `CASH_SESSION_REQUIRED`; sessão de outro operador/caixa; aparelho revogado; CUSTOMER_DISPLAY; usuário sem `pdv_sell`; outra loja; anon.
3. Venda inteira e de 0,300 kg (49,90 → 14,97); estoque e ledger exatos; `unit_cost` gravado; CUSTOM sem estoque e só com `pdv_price_override`.
4. Pagamentos: único, dividido (CASH+PIX), CASH com troco, soma diferente, received < amount, troco em não-CASH, 5 pagamentos, string no amount, 3 casas → todos com o erro certo; movimentos SALE e `pdv_sale_payments` coerentes (soma = total; gaveta recebe amount).
5. Idempotência (repetição e conflito) e concorrência (duas conexões ou teste determinístico de lock).
6. Cupom percentual/fixo com item CUSTOM fora da base.
7. A RPC antiga `process_pos_sale_atomic`/`_v2` continua idêntica (golden: mesmo JSON/linhas/estoque antes e depois das migrações E6).
8. Imutabilidade: UPDATE/DELETE em `pdv_sale_payments` falham; authenticated não insere direto; RLS de leitura (operador × gerente × outra loja).
9. Rodadas completas: `npx tsc --noEmit`, `npm test` (vitest inteiro) e TODOS os PGlite em `supabase/tests/**/run*.mjs` verdes. Liste comandos e números no PR. Não enfraqueça asserts existentes.

## 5. Entrega
- PR `codex/pdv-e6` → `feat/pdv-v2` com: lista de migrações e rollbacks, decisões tomadas (OTHER em payment_method, CUSTOM fora do cupom etc.), o que foi checado nas definições vivas, contagem de testes. Não faça merge.
