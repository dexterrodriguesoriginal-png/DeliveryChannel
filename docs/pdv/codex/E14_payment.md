# E14 · Pagamento e comprovante

## Do carrinho à confirmação

Abra **Fechamento (F5)** com pelo menos um item. Esc volta à busca com o pedido intacto antes do envio. Use 1 a 4 ou as setas fora dos campos para escolher dinheiro, crédito, débito ou outro. Em dinheiro, informe o recebido ou escolha uma sugestão. O valor padrão é exato.

Para dividir, reduza o **Valor a pagar** da primeira forma e toque em **Adicionar outra forma**. A nova parcela começa com o saldo. Selecione uma parcela no resumo para editar. O valor recebido em dinheiro pode exceder a parcela. O excesso vira troco e não quita outras parcelas.

**Finalizar venda (Enter)** exige internet e a prévia do cupom concluída. Um cupom inválido, sem desconto ou sem permissão pode ser retirado explicitamente. Se o servidor informar divergência, o operador volta ao pedido, o catálogo é recarregado e os preços e a prévia são atualizados. Confira os itens antes de tentar de novo. Para caixa fechado, **Abrir caixa** consulta a sessão pelo fluxo do shell.

## Contrato e repetição

O módulo de pagamento opera em centavos inteiros. A soma de uma a quatro parcelas positivas deve coincidir com o subtotal das linhas menos o desconto. Cada parcela aceita até R$ 1.000.000,00. Na saída, amount e received passam para reais. Somente CASH admite received, no mínimo igual a amount. A observação vira reference de até 120 caracteres, omitida quando vazia. CREDIT_CARD, DEBIT_CARD e OTHER enviam apenas valor, método e eventual observação. PIX fica desabilitado até a E15.

A tela combina buildSaleInput com toPayload e passa o resultado a createPdvSale pelo cliente do operador. A RPC pos_sale_v3 recalcula o pedido. Há uma requisição por vez. O rascunho mantém em memória o corpo da tentativa, a chave criada no primeiro item e a promessa da requisição. O desbloqueio pelo mesmo operador no mesmo caixa retoma a confirmação. Falha incerta trava a edição e **Tentar de novo** reutiliza o corpo original. Uma resposta replayed conclui a venda normalmente. Erros de validação permitem corrigir o pedido. Um conflito exige conferência e não troca a chave automaticamente.

## Pós-venda

O sucesso limpa o carrinho, avisa o protetor e guarda uma cópia das linhas para nomes, quantidades, adicionais e preços. O resumo confirmado fornece número, totais, desconto, pagamentos e troco. **F8** abre a impressão de 80 mm do comprovante sem valor fiscal. A data e hora são locais, registradas ao receber a confirmação. Escolha papel de 80 mm no navegador. **F2**, Enter ou Esc fecham o resumo. O protetor também o fecha quando cobre a venda. O primeiro item seguinte gera uma nova chave.

Não há fila offline, persistência após recarregar a página, reimpressão histórica, integração direta com impressora nem emissão fiscal. Em caso de interrupção da página durante a confirmação, confira o pedido antes de cobrar novamente.

## Verificação local

- `npx vitest run src/pdv/ src/repositories/__tests__/pdvSaleRepository.test.ts --maxWorkers=2`
- `npx tsc --noEmit`

A cobertura de tela usa happy-dom e simula a venda e a impressão. Ainda é preciso validar a RPC com a sessão real do operador, o layout e o teclado em dispositivos reais, e a saída em impressora térmica.
