# E13 · Item atual

## Operação

A leitura, a inclusão, a edição da quantidade e a troca da linha selecionada
iniciam uma janela de 5 segundos. A busca continua com o foco. Se a grade foi
aberta com F9 ou **Ver produtos**, ela permanece aberta para a próxima inclusão.
Feche com F9 ou Esc para conferir o item pelo tempo restante. Digitar uma busca
também dá prioridade aos resultados, sem pausar o relógio.

Ao vencer o prazo, volta o logo ou a grade de repouso definida em
`layout.rest_panel`. Esvaziar ou cancelar a venda encerra a exibição imediatamente.
Na prévia de Aparência, **Simular → Item atual** mantém o croissant em promoção
na tela sem contagem regressiva.

## Valores e foto

O preço unitário e o subtotal da linha incluem os adicionais. A economia é a
diferença entre tabela e promoção do produto multiplicada pela quantidade,
arredondada em centavos por linha. O percentual usa o preço de tabela do
produto sem adicionais. O subtotal do pedido vem antes do cupom. O total
do pedido já considera o cupom.

A referência prioriza o SKU e depois o primeiro código. Sem ambos, fica oculta.
O espaço 4:3 usa a foto do produto, depois a imagem da categoria e, se ambas
faltarem ou falharem, o ícone com a cor e as iniciais disponíveis.

## Limites

O prazo é fixo em `HERO_REST_MS`. Configurar de 3 a 15 segundos exige uma
etapa futura com campo no PdvDesign, validação SQL e controle no editor.
Desconto manual e pagamento ficam fora da E13.
