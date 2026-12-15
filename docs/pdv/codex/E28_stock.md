# E28 · Produtos e Estoque

A aba **Financeiro → Relatórios → Estoque** abre com `?report=stock`. Os filtros de período, categoria, produto, local, situação e movimento ficam na URL. O saldo é atual. O período seleciona movimentos em intervalo fechado no início e aberto no fim, com calendário de São Paulo e duração máxima de 366 dias. O filtro de movimento restringe fluxos e comparações. O detalhe abre o livro completo do produto no período, em todos os locais.

## Conferência de saldos

A referência é `E28_live_definitions_staging.sql`. A view `stock_location_balances` já calcula o físico e o disponível por produto e local. Para conferir o livro, preserve os sinais originais e observe duas regras.

1. `OPENING_BALANCE` registra a fotografia inicial. Por exemplo, o lançamento de oito unidades tem saldo anterior e novo iguais a oito. Ele aparece no detalhe, fica fora do delta e não infla as entradas do período.
2. `RESERVATION` reduz o saldo do livro enquanto a reserva ativa compensa essa redução no físico. A view soma as reservas `ACTIVE` ao livro e desconta os bloqueios do disponível. O detalhe separa as reservas. Para conferir o físico em um limite de período, considere as reservas ativas naquele limite. O relatório não reconstrói saldos históricos.

A venda e o estorno usam as quantidades registradas. Um lançamento `VENDA` de −3 seguido de `SALE` de zero conta três unidades vendidas. `CANCEL_RELEASE` com zero também não aumenta a devolução. Nenhuma linha do livro é alterada ou excluída.

Como no resumo de `stock_dashboard`, o valor usa o físico positivo multiplicado pelo custo atual e inclui saldos inativos. Os cartões, SKUs e alertas usam produtos ativos. Salões consideram apenas revenda. O indicador de mínimo e o filtro `BELOW_MINIMUM` incluem esgotados. O chip individual prioriza esgotado para disponível menor ou igual a zero. As perdas usam custo atual. A cobertura média considera apenas linhas com venda e divide o disponível não negativo pela saída média diária. Os deltas comparam o período anterior de mesma duração e ficam sem percentual quando a base é zero.

## Acesso e exportação

- `report_stock` e `report_stock_detail` exigem sessão e `view_reports`. O botão **Abrir no Estoque** exige `manage_inventory`.
- `stock_low_summary` aceita também `_stock_staff`. O sino agrupa por produto, usa o local com menor disponibilidade e consulta a cada 15 segundos. Dispensar salva a assinatura dos IDs por loja até a lista mudar. O clique abre o relatório filtrado ou a página de estoque para quem só gerencia inventário. Não há gravação em `owner_notifications`.
- O PDV consulta quantidade e mínimo no catálogo. Os selos mantêm os cartões clicáveis e a validação da venda continua no servidor.
- O CSV carrega lotes de 50 até completar a seleção, com BOM, separador ponto e vírgula e proteção contra fórmulas. A impressão inclui o resumo e gráficos da seleção e os produtos da página visível.

## Aplicação e retorno

Após E27, aplicar `supabase/migrations/20261223000100_pdv_e28_report_stock.sql`. Para reverter, usar `supabase/rollback/20261223000100_pdv_e28_report_stock_down.sql`. O retorno confere as definições e permissões das cinco funções novas e remove os objetos E28, inclusive o índice por loja e data. Em caso de divergência, investigar antes de reaplicar.

Para reproduzir a conferência local, executar `node supabase/tests/pdv_reports/run_e28_pglite.mjs`. A suíte usa a view, o painel e as funções de permissão do arquivo de referência em um banco efêmero.
