# E11 · Aparência do PDV

## Entrada e acesso

Em Ferramentas, abra **PDV / Caixa → Aparência do PDV**. O endereço interno é `#/painel/est-pdv-appearance`. A entrada e a rota verificam o interruptor da loja e consultam `has_store_permission` para `pdv_manage_design` com a sessão do painel. A tela aguarda a resposta e bloqueia o acesso se a verificação falhar. As RPCs administrativas continuam responsáveis pela autorização.

## Rascunho e publicação

1. O editor carrega a aparência e a lista administrativa. O rascunho tem preferência sobre a versão publicada. O Clássico completa os valores ausentes.
2. Marca, Cores, Layout e Tela parada atualizam a prévia imediatamente. O histórico local guarda até 50 alterações. O aviso de contraste identifica pares abaixo de 4,5 e impede a gravação até a correção.
3. Após 1,5 s sem mudanças, o editor valida o documento e chama `saveDraft`. Uma edição durante o envio continua pendente até a próxima gravação. Em caso de erro, use **Tentar de novo**. O painel e o navegador avisam ao sair com alterações pendentes.
4. **Publicar** pede confirmação, grava a cópia exibida e chama `publish` com a versão devolvida pela gravação. O primeiro rascunho cria a versão 1. Em conflito, o editor atualiza os dados do servidor e preserva a cópia local para revisão. A versão protege a publicação. O rascunho é compartilhado e a última gravação prevalece.
5. **Descartar** pede confirmação, chama `discard` e restaura a aparência publicada. Publicar ou descartar reinicia o histórico.

## Prévia e protetor

O painel usa uma moldura isolada com larguras de 1366, 820 e 390 px. Em telas estreitas, alterne entre Controles e Prévia. O componente SaleScreen recebe produtos e carrinho de exemplo, sem consultar o operador, assumir o foco ou registrar atalhos. Simule Parado, Venda, Item atual e Ver produtos. O destaque do item é ilustrativo. A grade usa o catálogo de exemplo.

Em Tela parada, escolha Parado para ver o protetor após 3 s na moldura, exceto com Nunca ou Desligado. O tempo real do caixa continua independente. A moldura fica muda. **Ver protetor agora** abre o Screensaver sobre o painel com o volume configurado. Toque ou pressione qualquer tecla para fechar. O navegador pode impedir a reprodução com som.

A E9 aceita posição do pedido, densidade, raio, fonte, painel em repouso, colunas e tamanho do total. Largura do pedido, tamanho dos botões, proporção da foto, exibição de preço e estoque e ajustes do item atual ainda não têm campos próprios no documento.

## Mídia

As logos e os arquivos do protetor usam o envio N3. A logo entra no documento como endereço público. Para o protetor, o editor valida JPG, PNG ou WebP até 5 MB e MP4 ou WebM até 30 MB e 60 s. Depois do envio, vincula o arquivo com `upsertItem`. Há até dez itens. A duração padrão vale para novas imagens. Cada imagem pode durar de 3 a 30 s.

**A lista é independente do rascunho.** Inclusão, edição, ordenação e exclusão alteram a lista usada pelos caixas na próxima atualização. Descartar a aparência não desfaz essas ações. Cada operação usa a lista devolvida pela E10. Arraste ou use as setas para ordenar. Os horários usam o fuso local do navegador e seguem em ISO para o servidor. A prévia considera publicação, ativação e validade. Se o vídeo selecionado ficar indisponível, o protetor exibe a logo.
