# E31 · Modelos de frente de caixa

Em **Aparência do PDV → Escolha o modelo**, use as setas da galeria ou Tab e Enter para selecionar uma miniatura. O selo **Atual** acompanha o rascunho. Confira a prévia em Desktop, Tablet e Celular. Desfazer e refazer incluem a escolha do modelo. Publicar usa a versão do rascunho salvo e afeta os caixas da loja. A venda em andamento mantém o visual até o caixa estar livre.

| Modelo | Estrutura | Uso |
|---|---|---|
| Clássico | Grade, abas superiores, pedido à direita e total no rodapé | Padrão de lojas sem publicação |
| Claro Minimal | Fundo claro, trilho de ícones e contornos finos | Lojas com visual leve |
| Mercado | Entrada grande, lista compacta, total no alto e barra de teclas | Mercearias com leitor |
| Toque Grande | Três colunas de botões, categorias laterais e pedido em gaveta | Tablet e food truck |
| Lanchonete | Mural de imagens, chips e tons quentes | Lanches, pizzas e açaí |
| Boutique | Preto e dourado, serifas e marca ampliada em repouso | Empórios e presentes |
| Neon | Brilho, movimento e total grande | Bares e adegas |
| Três Colunas | Categorias, grade compacta e pedido lado a lado | Catálogos extensos |
| Palco | Item e total ampliados, catálogo inferior por F9 | Balcões voltados ao cliente |
| Teclado | Listas de alto contraste, fonte monoespaçada e coluna de teclas | Operação sem mouse |

## Persistência e prévia

O documento contém versão de esquema, identificador e ajustes. A troca aplica a estrutura, fonte e formas do novo preset. Conserva marca, cores explícitas e protetor. Se as cores combinadas falharem no contraste de 4,5, a troca aguarda a escolha entre cancelar e **Usar as cores do modelo**. Esta última opção remove os ajustes de cor. O celular continua com Produtos → Carrinho → Pagamento. O visor local recebe a tipografia resolvida. O visor pareado resolve o identificador publicado e recebe apenas ajustes de cores, marca e protetor na consulta completa.

Os arquivos em `src/pdv/design/models` são a fonte dos presets. Execute `node scripts/pdv-models.mjs` para regerar o bloco da migração antes de aplicá-la e `node scripts/pdv-models.mjs --check` para conferir. A base SQL do Clássico chama a função original. Depois de implantar, mudanças em bases exigem nova migração coordenada com o front.

## Implantação e reversão

Ordem do pacote após E28 — **E29 → E24 → E30 → E31**. Aplicar o banco antes de disponibilizar o editor novo. A migração `20261227000100_pdv_e31_models.sql` exige o marcador da E30 e compara as três definições com os hashes normalizados de `E31_live_definitions_staging.sql`. Em caso de PRECONDITION_FAILED, verificar divergências antes de prosseguir. As permissões continuam sob as funções existentes.

Antes de reverter, revisar rascunhos e publicações que usem modelos ou famílias novos. Para compatibilidade com o cliente anterior, voltar ao Clássico e remover ajustes incompatíveis pelo editor. O rollback `supabase/rollback/20261227000100_pdv_e31_models_down.sql` verifica as funções alteradas e restaura o texto original, inclusive quebras de linha. Ele preserva os documentos das lojas.

## Verificação local

- `node supabase/tests/pdv_models/run_e31_pglite.mjs` cobre guardas, permissões, resolução SQL, publicação, visor e rollback.
- `npx vitest run` inclui os snapshots de variáveis CSS e slots nos 120 cenários, testes de teclado, leitor, editor e visor. Cada modelo compartilha os tokens nos doze cenários. O teste verifica essa igualdade em cada renderização.
- `npx tsc --noEmit` e build com as variáveis de placeholder do prompt.
- Na homologação física, conferir leitor, impressora, alternância de orientação, gaveta de pedido, visor pareado, Pix, cancelamento e retorno do protetor.
