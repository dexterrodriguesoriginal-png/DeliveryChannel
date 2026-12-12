# E10 · Protetor de tela do PDV

## Da venda à vitrine

O PdvShell ativa a captura somente em `ready`. A máquina começa em `ACTIVE`.
Com o pedido vazio, `tick` compara o relógio à última atividade. Passados
15, 30 ou 60 segundos, entra em `SAVER`. O valor zero desativa a entrada por
inatividade. Adicionar um item impede a exibição e esvaziar o pedido reinicia
a contagem. Uma configuração pendente entra em vigor com a venda vazia e o
protetor fora da tela.

“Nova venda” e a confirmação de descarte chamam `onSaleEnded`. O pagamento
futuro deverá chamar o mesmo gancho ao esvaziar o carrinho. O prazo passa a
ser de 5 segundos, inclusive em “Nunca”. Nova atividade cancela essa espera.
`OFF` impede ambas as entradas. O bloqueio por PIN da E7 continua independente.

Ao entrar, a venda limpa a pesquisa e fecha o diálogo anterior. Ao sair,
o painel em repouso volta à vista. O primeiro toque é consumido na captura
de `pointerdown`, assim como o clique correspondente. O mouse precisa se
deslocar cerca de 8 pixels. A primeira tecla dispensa imediatamente o protetor.
A captura reúne os caracteres até Enter ou 50 ms de pausa. A venda recebe
o texto antes de consultar o índice e processar Enter. Esc e teclas de função
não geram texto. F2 e F9 executam os atalhos da venda. Sem rede, as vendas
continuam pausadas pela E7.

## Conteúdo e som

A marca usa a logo do design ou do contexto da loja e o nome como reserva.
A animação FLOAT respeita a preferência de movimento reduzido. Em Imagens,
a sequência pode ser embaralhada, inclui vídeos e usa a duração de cada imagem
ou `image_seconds` como reserva. Em Vídeo, `video.slide_id` identifica o vínculo
de vídeo, reproduzido em repetição. Sem mídia válida, durante o carregamento
ou em caso de erro, aparece a marca.

Em Mudo o vídeo já começa silenciado. Com som ligado, o volume é dividido
por 100. Se o navegador bloquear a reprodução com `NotAllowedError`, o PDV
tenta imediatamente sem som. Na próxima abertura tenta novamente com som.
O login pode liberar o áudio. Recarregar sem novo login pode deixar o vídeo
mudo até a próxima interação. No iOS o aparelho controla o volume.

## Dados e permissões

As cinco RPCs recebem `p_tenant uuid`, devolvem `{ items: [...] }` em ordem
de posição e reutilizam `_pdv_design_require` da E9 para validar sessão,
interruptor pdv_v2 e permissão. A tabela tem RLS sem políticas ou acesso direto.

| RPC | Contrato |
| --- | --- |
| get_pdv_screensaver | Cliente do operador com pdv_sell ou pdv_manage_design. Retorna id, media_type, url pública relativa, duration_seconds, position, width_px, height_px, video_seconds e ends_at para expiração local. Apenas criativos publicados, ativos e vigentes. O cliente resolve a URL na origem configurada. |
| list_pdv_screensaver_media_admin | Painel com pdv_manage_design. Inclui todos os vínculos com asset_status e public_path. |
| upsert_pdv_screensaver_media | p_id nulo acrescenta ao fim. Para editar, envie o identificador da loja. Recebe também p_asset, p_duration_seconds, p_active, p_starts_at, p_ends_at e p_title. Até 60 operações por minuto por usuário. |
| reorder_pdv_screensaver_media | p_ids contém exatamente os identificadores da loja, em ordem, sem repetição. |
| delete_pdv_screensaver_media | Remove o vínculo p_id e compacta as posições. O criativo permanece no N3. |

As mutações exigem pdv_manage_design e devolvem a lista administrativa.
O bloqueio da linha da loja serializa as alterações. São até dez posições
por loja. Imagens aceitam 3 a 30 segundos e até 5 MiB. Vídeos usam a duração
do criativo publicado, até 60 segundos e 30 MiB. O editor e o envio cabem à E11.

## Funcionamento sem rede

O PDV lê o último conjunto válido em localStorage por loja e consulta novamente
a cada minuto e ao reconectar. Descarta respostas inválidas e retira mídias
ao atingir ends_at pelo relógio local. Novas publicações e desativações sem
prazo dependem da próxima sincronização.

A mensagem PDV_MEDIA informa ao worker de /pdv a lista de URLs públicas
de marketing-public. O cache pdv-media-v1 prioriza a cópia local, remove
URLs ausentes e guarda apenas respostas completas obtidas sem credenciais.
Um intervalo simples de vídeo é servido da cópia completa com 206. Sem cópia,
a requisição segue para a rede. O cache depende de pré-carregamento e espaço
no navegador. A marca continua disponível pelo nome se a imagem falhar.

## Reversão

A migração 20261213000100 cria somente objetos novos. O arquivo correspondente
em supabase/rollback bloqueia a tabela e recusa a reversão com vínculos ou
divergência de estrutura, permissões ou funções em relação à impressão digital
guardada em private.pdv_e10_restore. Preserve os dados e investigue divergências
antes de qualquer reversão. O ensaio local usa o bootstrap da E9, uma tabela
reduzida de ativos N3 e o gatilho do anexo E10.
