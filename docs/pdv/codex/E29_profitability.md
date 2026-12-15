# E29 · Rentabilidade

Em Financeiro → Relatórios, abra Rentabilidade (`?report=profit`). Só o proprietário acessa a aba. As duas RPCs exigem sessão e `has_store_permission(p_tenant,'view_finances')`. Os auxiliares privados não têm permissão de execução para os clientes.

## Leitura dos números

- As vendas seguem a E23. O intervalo inclui o início e exclui o fim, com limite de 366 dias. A comparação usa a mesma duração imediatamente anterior. A série mostra períodos com movimento em São Paulo, por hora até dois dias e por dia nos demais casos.
- O desconto já aplicado ao item faz parte de `total_price`. O desconto do pedido é rateado pelo subtotal antes dos filtros de produto ou categoria. A maior linha recebe o ajuste de centavos, com desempate pelo identificador.
- O custo unitário positivo gravado na venda prevalece. Depois vale o custo vigente na venda; se ele for zero ou desconhecido, a linha fica Sem custo (nunca se usa um custo mais antigo). Quando só existe o ponto inicial posterior, a linha recebe o selo Estimado e o detalhe informa a data local do backfill. O custo atual do catálogo não entra no cálculo.
- Itens sem produto ou sem custo recuperável entram na receita. Lucro e margem usam apenas linhas com custo. A margem fica indefinida quando o denominador é zero. A cobertura é a participação da receita líquida com custo na receita líquida total. O anel separa as origens e a legenda mostra os valores líquidos, inclusive negativos em períodos com devoluções. O selo indica a origem mais frequente nas linhas.
- A devolução entra na data em que ocorreu, mesmo para venda anterior. O valor devolvido reduz a receita. A reposição estorna o custo original e a avaria mantém o custo como perda.
- Conforme a definição da E23 em `E29_live_definitions_staging.sql`, para o mesmo período e canal, **receita E29 + entregas = net_revenue E23**. Somar também as devoluções recupera `revenue` bruto da E23. A igualdade direta com o bruto vale quando não há devoluções. A E23 seleciona pedidos inteiros por produto e a E29 seleciona linhas.
- Cliente usa o identificador apenas no agrupamento interno. A saída mostra primeiro nome e inicial final, ou Sem cadastro. Detalhes de produto abrangem todos os canais do período, conforme a assinatura da RPC.

## Consulta e exportação

`report_profitability` recebe loja, início, fim e filtros JSON. As visões são PRODUCT, CATEGORY, CUSTOMER e PERIOD. O limite de margem baixa é estrito e inicia em 20%. A lista traz até dez produtos. As barras representam até oito grupos da página. `report_profitability_detail` recebe loja, início, fim, produto e página.

Ambas as consultas usam páginas de 50. Exportar CSV busca todas as páginas da visão ou do produto, com progresso. A folha para impressão ou PDF usa os indicadores do período e os cartões da página exibida.

## Aplicação e reversão

Ordem acumulada em produção **E6 → E9 → E10 → E16 → E17 → E15 → E18 → E21 → E22 → E23 → E26 → E27 → E28 → E29**.

Aplicar `supabase/migrations/20261224000100_pdv_e29_report_profitability.sql` após E28. Para reverter, retirar a aba e executar `supabase/rollback/20261224000100_pdv_e29_report_profitability_down.sql`. Se o digest da definição ou das permissões divergir, investigar antes de prosseguir. Nenhum dado de venda é regravado.

Validação local com `node supabase/tests/pdv_reports/run_e29_pglite.mjs` e `npx vitest run src/components/reports src/repositories/profitability.test.ts src/components/charts`.
