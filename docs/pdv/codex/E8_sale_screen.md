# E8 · Venda base no PDV v2

## Operação

Ao abrir ou retomar o caixa, digite uma referência ou bipe com o leitor USB em modo teclado.
Enter procura primeiro o código de barras principal ou extra e depois o SKU.
Use setas e Enter ou toque numa sugestão. Se o SKU se repetir, selecione o produto.
F9 abre a grade filtrável por categoria. O botão de atualização recarrega os produtos.
Em caso de falha, use **Tentar de novo**.

- F2 inicia outra venda após confirmação. F3 ajusta a linha selecionada. F11 pede confirmação para excluir.
- F7 consulta o cupom e permite substituí-lo. **Remover cupom** fica junto do total.
- F5 explica que o pagamento chega em outra etapa. F4, F6, F8, F10 e desconto manual ficam indisponíveis.
- Esc fecha a edição ou a grade. O navegador pode reservar teclas em alguns aparelhos. Use os botões equivalentes.
- O pedido é local à aba, à loja, ao operador e à sessão de caixa. Sobrevive ao bloqueio. Sair descarta o pedido após confirmação e mantém o caixa aberto. Recarregar a página perde o pedido.

## Dados e cálculo

`pdvCatalogApi.ts` exige sessão em `pdvClient()`. O catálogo pagina produtos ativos, exclui itens exclusivos de campanha e omite custo. A consulta de grupos ativos usa `product_options_public_enabled` e inclui opções e vínculos da loja.
Na leitura das migrações, CASHIER tem acesso por `products_staff_select`, `product_barcodes_staff_read` e `categories_staff_select`. A leitura de adicionais usa as políticas `product_option_groups_public_read`, `product_options_public_read` e `product_option_group_links_public_read` para autenticados quando o módulo está ativo. A função `validate_coupon_pos` inclui CASHIER. A validação em banco real permanece pendente.

`cart.ts` mescla produto e opções equivalentes, independentemente da ordem. O limite é de 100 linhas.
Unidades aceitam 1 a 999. Peso aceita 0,001 a 9999,999 com até três casas. Exemplos de entrada são `3*123` e `0,350*123`.
O valor em centavos do produto inclui a promoção direta válida e recebe os adicionais de `optionPriceCents`.
A quantidade em milésimos multiplica esse valor e a linha é arredondada ao centavo antes da soma.
O total é prévio. O servidor confirma preço, campanhas de carrossel, estoque e desconto. Atualizar o catálogo preserva os dados das linhas já incluídas.

O cupom usa apenas `validate_coupon_pos`. A prévia preserva pesos, refaz a consulta após mudanças e ignora respostas antigas. O desconto vem do servidor. O seletor compartilhado valida limites e a tela recalcula as frações ao remover sabores.

## Integração futura

`buildSaleInput(cart, { deviceToken, idempotencyKey, couponCode })` monta `PdvSaleInput` com pagamentos vazios.
Passe a chave gerada no primeiro item e reutilize-a em retentativas. F2 ou remover a última linha encerra a chave.
A E14 deve preencher pagamentos, verificar o cupom e usar `createPdvSale(input, pdvClient())`.
O repositório remove os metadados locais e converte `groupId` e `optionId` em `group_id` e `option_id` para o servidor.
A E8 não chama `pos_sale_v3`, não grava vendas e não altera SQL. Item CUSTOM, desconto manual, balança serial e etiquetas ficam para etapas futuras.

## Verificação local

```sh
npx tsc --noEmit
npx vitest run src/pdv/sale src/repositories/__tests__/pdvSaleRepository.test.ts
```

Chromium com catálogo simulado em 1366×768, 1024×768, 390×844 e 360×640. Entrada simulada a 10 ms por tecla.
Faltam validações com leitor físico, tela cheia e teclas F em equipamento real, Android, iOS e Windows.
