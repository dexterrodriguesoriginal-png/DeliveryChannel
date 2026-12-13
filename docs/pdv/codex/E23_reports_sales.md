# E23 · Relatórios de vendas

Em **Financeiro → Relatórios**, Visão geral mantém o resumo por tipo de atendimento e o CSV anterior. Vendas usa a permissão `view_reports`. O link preserva a rota do painel e usa `report=sales`, `period`, `from`, `to` e os filtros selecionados. Datas personalizadas incluem o último dia. Períodos relativos são recalculados ao abrir o link em horário de São Paulo.

## Contrato

A migração `20261220000100_pdv_e23_report_sales.sql` cria a RPC estável `public.report_sales(uuid,timestamptz,timestamptz,jsonb)`, o classificador imutável, três índices e a guarda de rollback. Somente authenticated pode executar a RPC como cliente. Ela exige JWT e permissão na loja. A referência de esquema é o snapshot E23 de c5f593d.

- Intervalo fechado no início e aberto no fim, até 366 dias. Receita, pedidos e ticket seguem o resumo vivo, excluindo CANCELLED e pagamentos online pendentes. Clientes conta IDs distintos. Itens por venda soma quantidades, inclusive fracionadas.
- Devoluções entram na data da devolução, mesmo quando a venda é anterior. A receita líquida desconta essas devoluções. A comparação usa o intervalo imediatamente anterior de mesma duração. Base zero gera delta nulo. A série preenche lacunas com zero, por hora até dois dias e por dia nos demais casos.
- Os filtros `register_id`, `operator_id`, `cash_session_id`, `payment_method`, `channel`, `category_id` e `product_id` selecionam pedidos inteiros, inclusive para atribuir devoluções. Categoria e produto devem coincidir na mesma linha. Produtos e categorias somam os valores das linhas, que podem diferir do total com frete e desconto.
- O canal prioriza Totem, Mesa/Comanda, Balcão (PDV), Delivery, Retirada e Outros, nessa ordem. Assim, uma retirada de balcão aparece em Balcão. A Visão geral continua agrupando por fulfillment_type.
- Uma forma seleciona a venda se qualquer parcela coincidir. A rosca inclui todas as parcelas pelo valor aplicado, sem troco. Sem parcelas vale a forma do pedido. Vale-refeição tem rótulo reservado. O esquema atual registra OTHER sem distinguir vale de outros meios.
- O ranking usa operador ou garçom e prioriza o nome de equipe na loja. O retorno exclui dados cadastrais de clientes. As opções de equipe e turno vêm dos pedidos considerados, incluindo o intervalo de comparação.
- `page` inicia em 1. O CSV percorre páginas de 50 pedidos com ordenação estável e interrompe a exportação se detectar mudança de contagem ou receita. Cada página repete a agregação. Não há transação compartilhada entre páginas. A folha de impressão usa a opção de PDF do navegador.

## Operação

Ordem acumulada em produção após validação e autorização de implantação

E6 → E9 → E10 → E16 → E17 → E15 → E18 → E21 → E22 → E23

Os três índices são criados na transação com lock_timeout de 5 segundos. Planeje janela para a criação em orders, que pode bloquear escritas durante a construção. Para desfazer, use `supabase/rollback/20261220000100_pdv_e23_report_sales_down.sql`. Se houver divergência de definição ou privilégios, investigue antes de prosseguir.

## Verificação local

Execute `node supabase/tests/pdv_reports/run_e23_pglite.mjs` e as demais suítes PGlite. A suíte usa a definição do resumo do snapshot e simula a identidade e as permissões. Rode Vitest para charts, reports, salesReport, reportsRepository.channels e ReportsPage.e23, além de TypeScript e build. Valide separadamente o aspecto em telas reais, impressão, Excel pt-BR e desempenho em volume representativo.
