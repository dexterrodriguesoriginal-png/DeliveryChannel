# E12 · Ver produtos

## Operação

Abra **Ver produtos** com F9 e use **Voltar** ou F9 para fechar. A grade começa em **Todos**.
Cada aba mostra a contagem de produtos. Use Tab para chegar à aba selecionada,
as setas laterais para mudar de categoria e Home ou End para ir à primeira ou à última.

O catálogo do operador determina as abas pelo ID da categoria. Categorias com o mesmo
nome permanecem separadas. A ordem segue a posição cadastrada e depois o nome em
português. **Sem categoria** fica no fim quando há produtos sem vínculo.
**Atualizar catálogo** inclui novos produtos e remove abas vazias. A seleção volta
a **Todos** se a categoria desaparecer. As linhas do pedido permanecem intactas.

## Cartões e busca

O cartão exibe nome, preço por unidade e SKU ou código disponível. Toque em qualquer
parte para adicionar. Produtos por peso e com adicionais usam as janelas da E8.

A área 4:3 reserva espaço para a foto, carregada sob demanda. Se faltar ou falhar,
o cartão tenta a imagem da categoria. Sem as duas imagens, mostra um ícone de pacote
e as iniciais da categoria sobre a cor cadastrada. As fotos exigem HTTPS. A cor
aceita seis dígitos hexadecimais após #. Sem cor válida, o cartão usa o destaque do tema.

Digite nome, SKU ou código. A busca ignora a aba enquanto houver um termo.
Fora da grade, aparecem até oito sugestões. Na grade aparecem todos os resultados.
Use ↑ e ↓ para escolher e Enter para inserir. Sem seleção manual, o código de barras
exato tem prioridade. Limpe o campo para recuperar a categoria anterior.

## Aparência e limites

A prévia em **Aparência do PDV → Ver produtos** usa três categorias fictícias,
com fotos de exemplo do Unsplash e cartões sem foto. A grade segue o tema, a densidade
e as três a seis colunas configuradas. Em telas de até 760 px usa duas colunas.
A E12 não inclui cache offline de fotos, indicação de estoque nem pagamento.

Os testes automatizados usam dados simulados. Ainda falta validar a leitura com
operador real, catálogos grandes e imagens lentas ou quebradas em navegador e celular reais.
