# E22 — Tela do cliente

## Configurar e usar

Com o PDV v2 ligado, habilite **Tela do cliente** em Configurações → Caixas e aparelhos. Vincule o PDV ao mesmo caixa da tela. Entre como operador com permissão para vender e abra o caixa.

- **Segundo monitor** — no desktop, escolha **Tela do cliente** no menu da venda. Permita a janela, arraste para o monitor e pressione F11. A rota `/pdv/cliente?local=1` recebe o ID do caixa da janela de origem e solicita o estado atual pelo BroadcastChannel `pdv-display:<registerId>`. Não pede token nem consulta o banco. Tablet e celular não exibem o botão.
- **Aparelho separado** — gere o código de Tela do cliente para esse caixa no painel. Abra `/pdv/cliente` no aparelho e informe o código. O PDV também reconhece esse pareamento em `/pdv`. Após recarregar, toque na tela para ativar tela cheia, manter a tela acordada quando compatível e liberar o som configurado. O toque não altera a venda.
- **Desconectar** — revogue no painel. A próxima consulta limpa o vínculo e volta ao pareamento. Se desligar a tela no caixa, a consulta para. Recarregue a tela após religar. O PDV revalida o contexto a cada minuto enquanto visível.

## Dados e operação

O PDV projeta até 60 itens, preserva o item selecionado e calcula os totais com a venda inteira. Remove fotos e reduz a lista se necessário para caber em 16 KiB. PIX usa o mesmo BR Code e gerador local da E15. A confirmação permanece em destaque por mais 1,1 s após a E15 para cobrir o intervalo de leitura. Obrigado dura 5 s. Em repouso a tela usa a marca e o protetor publicados. Se desligado, mostra imagens disponíveis ou a marca.

O publicador espera 150 ms, agrupa alterações e repete o último estado a cada minuto. Com a opção ligada, publica no servidor mesmo sem janela local, pois o caixa não possui um indicador de aparelho remoto conectado. A janela local funciona sem essa resposta. Falhas de envio não interrompem a venda.

A tabela tem RLS sem políticas e nenhum acesso direto dos clientes. A publicação exige sessão aberta, dispositivo POS vinculado e permissão pdv_sell. Uma subtransação executa a validação da E16 e libera o bloqueio e o consumo da cota do caixa. A cota própria de publicação é 240/min por aparelho. O banco reconstrói o JSON com campos públicos. Não há histórico de vendas na tabela. O último estado permanece armazenado até ser substituído ou o caixa removido, mas após três minutos sem atualização a leitura retorna IDLE com sequência zero.

A leitura aceita apenas CUSTOMER_DISPLAY ativo da mesma loja e caixa. Não exige login de operador. Busca marca, cores, configuração e mídia publicada na primeira consulta e a cada minuto. Demais consultas enviam a sequência conhecida. Intervalos de 1,5 s em primeiro plano e 10 s em segundo plano, com recuo até 30 s e retomada ao voltar. Em falha de rede conserva o último estado e sinaliza reconexão. O QR com vencimento deixa de ser exibido mesmo sem rede. Não há canal Realtime.

## Aplicar e reverter

Ordem acumulada em produção após aprovação da loja — E6 → E9 → E10 → E16 → E17 → E15 → E18 → E21 → **E22**.

Aplique `supabase/migrations/20261219000100_pdv_e22_customer_display.sql` antes do cliente. O rollback `supabase/rollback/20261219000100_pdv_e22_customer_display_down.sql` verifica definições e permissões das duas RPCs e remove o estado descartável. Se a guarda falhar, investigue a divergência. Nenhuma função preexistente foi substituída.

## Conferência

Execute `node supabase/tests/pdv_display/run_e22_pglite.mjs`, `npx vitest run src/pdv src/lib/pwa`, `npx tsc --noEmit` e o build com configuração de teste. A suíte usa pareamento e abertura reais em PGlite, a função de autorização da E16 e tabelas auxiliares mínimas para marca, mídia e pré-condição da E21.

Em homologação, verifique dois caixas ao mesmo tempo, gesto de áudio, reprodução de vídeo, suspensão e retorno, QR por aplicativo bancário, confirmação, expiração, desligamento e revogação. Confira a legibilidade a dois metros em TV e tablet físicos e a janela em monitor estendido.
