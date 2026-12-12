# E6 — Venda no PDV v2

A migração `20261208001000_pdv_e6_sale.sql` depende de E1 a E5. A interface do PDV atual continua nas RPCs antigas. O repositório `createPdvSale` envia uma tentativa para `public.pos_sale_v3`. Cada nova venda precisa de um UUID próprio. Em caso de falha de rede, reenvie a mesma chave e o mesmo conteúdo.

## Caixa e permissões

A sessão aberta deve pertencer ao operador autenticado e à loja do POS. Em aparelho com caixa fixo, o caixa da sessão precisa coincidir. Em aparelho livre, a sessão precisa ter sido aberta nele, com a escolha de caixa da E5. A RPC bloqueia a sessão durante a venda, verifica a flag da E4 e exige vínculo ativo.

Dono e gerente recebem as três permissões por padrão. O caixa recebe `pdv_sell` e `pdv_discount`. A permissão `pdv_price_override` autoriza o avulso. Os demais papéis não recebem novas permissões por padrão. A função da E1 continua aplicando as exceções explícitas por papel. A migração não grava linhas de permissões.

## Itens, pagamentos e repetição

- O cliente remove `soldByWeight` antes de enviar. O banco consulta o produto, valida a quantidade e bloqueia o estoque em `_price_items`. A baixa e o ledger continuam em `_insert_order_lines` e `_carousel_insert_base`. O custo vem do produto bloqueado no INSERT, antes da proteção contra alterações de linhas.
- CUSTOM não tem produto, custo nem baixa. A linha entra no subtotal e fica fora da base e do rateio do cupom. A marca promocional interna serve apenas para o rateio. O resumo não mostra promoção no avulso. O cupom exige `pdv_discount`.
- Cada parcela gera um pagamento em `pdv_sale_payments` e um movimento SALE pelo valor líquido, limitado a R$ 1.000.000 pela E5. A gaveta considera apenas CASH. Os cartões viram CREDIT e DEBIT nos movimentos. A tabela online `order_payments` permanece separada.
- Em `orders.payment_method` vence a maior parcela, com desempate pela primeira. OTHER usa CASH somente nesse campo legado, pois a lista é fechada. Para conciliar, use os pagamentos e movimentos reais. O status segue a venda antiga, com PENDING para PIX predominante e PAID nos demais casos.
- A chave é serializada por loja com o mesmo bloqueio consultivo da RPC anterior. O recibo privado guarda o resumo e o hash do conteúdo, operador e aparelho, sem o token. A repetição autorizada devolve o resumo original, com `replayed=true`, mesmo depois de fechado o caixa. Outra tentativa com conteúdo diferente ou chave já usada na RPC antiga gera `IDEMPOTENCY_CONFLICT`.

## Reversão e validação local

O patch compara o MD5 de `_store_role_defaults` após remover CR e confere a constraint da lista fechada. O texto original fica intacto em `private.pdv_e6_permissions_restore`. O rollback `20261208001000_pdv_e6_sale_down.sql` recusa recibos, pagamentos, custos preenchidos, linhas das novas permissões ou alteração posterior da função.

Execute `node supabase/tests/pdv_sale/run_e6_pglite.mjs`. A base compartilhada com E2 instala os triggers reais de estoque, pedidos, carrossel, opções e salão. O teste de lock verifica o identificador da transação em `xmax` antes da baixa e exercita a disputa pelo último saldo em dois caixas sequencialmente.
