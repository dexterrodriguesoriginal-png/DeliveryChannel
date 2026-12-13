# PDV v2 · E20 · Venda no tablet e no celular

A largura da janela em pixels CSS define o modo da mesma `SaleScreen`. A rotação é livre. O modo muda sem recriar o carrinho. Sem `matchMedia`, o PDV usa desktop.

| Largura | Operação |
| --- | --- |
| Até 700 px | Produtos → Carrinho → Pagamento. O menu no topo reúne os atalhos. O rodapé mostra a quantidade de linhas, o total e a ação do passo. |
| 701 a 1300 px | Atalhos F1 a F11 em duas filas, controles de pelo menos 48 × 48 px. Em retrato, catálogo acima do pedido. |
| Acima de 1300 px | Fluxo anterior com teclado, leitor USB e balança serial. |

Em Produtos, toque no cartão ou pesquise por referência. Adicionar um item mantém o catálogo aberto. Em Carrinho, selecione a linha para alterar a quantidade ou excluir. Voltar conserva a busca. O pagamento exige um pedido com itens e mantém o fluxo de pagamentos divididos e PIX. Após a conclusão, a próxima venda começa em Produtos. Os atalhos ainda indisponíveis no desktop continuam desabilitados.

## Leitura pela câmera

1. Em HTTPS, toque no ícone de câmera junto à busca e autorize o acesso. A câmera traseira é a preferência. Use **Alternar câmera** para trocar.
2. Enquadre EAN-13, EAN-8, Code 128 ou QR. A confirmação visual e a vibração, quando disponível, indicam leitura. Confira o pedido e eventuais avisos de produto ou etiqueta inválida.
3. Afaste o código após a leitura. O mesmo texto pode entrar novamente depois de dois segundos. Outros códigos podem ser lidos imediatamente.
4. Toque em **Fechar** para continuar digitando. Se o navegador negar acesso, libere a permissão do site. Se a câmera estiver ocupada, feche o outro aplicativo.

A API nativa só é selecionada quando `getSupportedFormats()` confirma todos os formatos. O fallback importa `zxing-wasm/reader` 3.1.9 dinamicamente. O Vite publica o binário local via `?url` e `locateFile` aponta para esse arquivo. A primeira leitura por fallback exige acesso aos arquivos da aplicação. A leitura é local. O serviço não envia imagens ao servidor.

O texto passa pela busca e pelo mesmo `submit` do leitor de teclado. O cadastro exato mantém prioridade sobre a interpretação da etiqueta da E18. Por exemplo, com prefixo 2, PLU de cinco dígitos, seis dígitos de peso e produto configurado para o PLU 0123, `2001230003500` adiciona 0,350 kg. Em tablet e celular, use etiqueta ou peso manual em vez de porta serial.

O serviço encerra trilhas e temporizador e libera o vídeo ao fechar, trocar câmera, sair de Produtos, ocultar a página ou desmontar. Se a autorização chegar depois do fechamento, as trilhas também são encerradas. Para retomar, toque novamente em Câmera.

## Conferência visual

Capturas do Chromium com catálogo e sessão simulados, usando o componente real de venda e o modelo Clássico. O cabeçalho externo foi simplificado na montagem local.

| Produtos · 360 × 800 | Carrinho | Pagamento |
| --- | --- | --- |
| ![Produtos](e20/360.webp) | ![Carrinho](e20/cart.webp) | ![Pagamento](e20/pay.webp) |

- [Tablet em retrato · 768 × 1024 · claro](e20/768.webp)
- [Tablet em paisagem · 1024 × 768 · escuro](e20/1024.webp)
- [Desktop · 1366 × 768](e20/1366.webp)

## Validação em aparelhos

Pendente em celular e tablet físicos, Safari no iOS, Chrome no Android, câmera real, câmera em PC Windows e leitor Bluetooth real. O botão de câmera aparece somente nos modos celular e tablet. Para testar em um PC com câmera, reduza a janela até 1300 px. Verifique o teclado virtual, a rotação, a seleção das duas câmeras e o desligamento do indicador de captura ao sair da tela. Sem mudanças de banco, do service worker ou do protocolo da balança.
