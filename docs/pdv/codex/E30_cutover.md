# E30 · Corte por loja

Aplique o pacote **E29 → E24 → E30** nessa ordem. O retrato versionado registra produção em E28. Este PR não aplica SQL em ambientes remotos, não ativa lojas e não faz o ensaio.

## Antes de publicar

- Compare a versão e as assinaturas com `E30_live_definitions_staging.sql`. A migração exige `private.pdv_e24_restore` e confere as três definições com MD5 sem CR. Aceita as duas listas de módulos de `set_tenant_module`. O caminho de busca permanece como no retrato, público/temporário na venda original e vazio no wrapper v2 e em `set_tenant_module`.
- Aplique `20261226000100_pdv_e30_cutover.sql` antes de distribuir o painel. Em caso de `PRECONDITION_FAILED`, suspenda e compare definições. Mantenha a janela de corte sem vendas em trânsito ou aberturas simultâneas. As guardas verificam o estado na entrada e não cancelam transações já iniciadas.
- A plataforma controla `private.pdv_v2_allowlist` como dona do banco. A carga escolhe mercado-teste-dc. Somente na ausência dessa loja escolhe stg-adega-a, se existir. A lista permite ativação e não altera a configuração vigente. Retirar uma loja da lista não desliga um caixa em operação.
- O dono continua podendo mudar o módulo pos e suas outras opções. A chave protegida só muda pelo fluxo de corte. O estado efetivo ainda depende do módulo ligado e da loja ativa. Não use o desligamento da ferramenta como procedimento de retorno.
- A venda antiga rejeita lojas no PDV novo com `PDV_V2_ACTIVE`. Atualize painéis já abertos em outras abas ou aparelhos após qualquer troca.

## Pré-requisitos e limite da primeira ativação

Em Configurações → Migrar para o PDV novo, dono e gerente conferem quatro requisitos. É preciso um caixa ativo, um aparelho POS pareado e não revogado ligado a um caixa ativo, ao menos um usuário ativo com permissão de venda e as quatro regras persistidas. O fundo é informado por abertura. Não há uma chave de fundo nas regras salvas. Atualize o checklist após ajustes.

**Uma loja desligada sem preparo prévio não consegue se preparar sozinha.** A gestão de caixas, o pareamento e a gravação das regras exigem v2 ativo nas funções existentes. A liberação na lista por si só não resolve essa dependência. As duas pilotos já constam ativas no retrato. Prepare e valide tudo antes de testar a volta. Para lojas novas, aguarde um fluxo de provisionamento autorizado pela plataforma antes de planejar o corte. Não altere a chave manualmente para contornar o checklist.

Abertura anterior, cobertura de produtos com preço positivo e barras ou PLU, aparência, balança para itens por peso, pendências manuais do totem, vendas de origem pos sem sessão nos últimos 30 dias e módulo fiscal são informativos. A contagem de pagamentos usa as condições de validade da fila manual. A nota fiscal e o preenchimento de cliente e CPF ficam para E25. Não migre vendas históricas.

## Ensaio na piloto, somente em janela autorizada

1. Confirme loja, versão, módulo pos, liberação e estado inicial. Mantenha outra loja sem v2 como controle. Se algum dado divergir do previsto, interrompa antes de trocar a versão.
2. Na piloto já ativa, cadastre um caixa, vincule um POS, pareie um aparelho real, confira operadores e salve as regras. Publique aparência e teste leitura, preço, peso e impressão quando aplicáveis. Confira os quatro passos e elimine pendências do totem.
3. Abra Pedidos pelo botão e pelo atalho de Ferramentas. Confira a Frente de caixa, o link de pareamento e a nova aba /pdv. No CRM teste a entrada geral e a venda pelo cliente sem dados na URL. Confirme o aviso. Confira também teclado, contraste e telas pequenas.
4. Com um operador, abra caixa com fundo, registre venda, Pix e devolução, confira comprovante e totais. Teste tela do cliente, abas E24, garçom, cozinha e relatórios. Gere pagamento manual no totem e confira a faixa em Pedidos e o painel. Confirme somente após aprovação na maquininha e verifique impressão única.
5. Confira a recusa das duas vendas antigas na piloto e a recusa de retorno com caixa aberto. Confira o PDVModal, o cliente do CRM e o totem na loja controle. O dono da loja controle não deve ver o botão de ativar.
6. Sem operações em curso, feche todos os caixas, confira saldos e atualize a tela. Como dono, confirme a volta, confira o modal, reative somente com checklist pronto e liberação vigente e confira auditoria e preservação das regras. O gerente só consulta. Registre resultados agregados e deixe a piloto no estado autorizado.

## Retorno

Para uma única loja, prefira Voltar ao PDV antigo com caixas fechados. Para reverter o pacote, interrompa operações, registre a lista privada em local autorizado e confira os estados das lojas. Reverta o painel e use `supabase/rollback/20261226000100_pdv_e30_cutover_down.sql` antes de desfazer E24 e E29. O rollback verifica definições e ACLs, restaura os três textos exatos, remove lista e RPCs da etapa e solicita recarga do PostgREST. Não desfaz configurações por loja nem auditoria. Em caso de `ROLLBACK_REFUSED`, investigue a divergência. A reversão também remove a proteção da chave no módulo genérico.

Mantenha `PDVModal.tsx` e testes até a nota fiscal chegar à main e todas as lojas migrarem. O branch feat/nota-fiscal altera o modal e 37 lojas ainda usam o fluxo antigo no retrato.

## Validação local

Execute `node supabase/tests/pdv_cutover/run_e30_pglite.mjs` na raiz. A suíte usa os fixtures locais de caixa e venda, as definições do retrato E30 e estruturas mínimas para a marca E24, aparência, balança e auditoria. O teste verifica a chamada de auditoria com um coletor local. A execução não substitui ensaio físico nem validação da cadeia completa em um banco real.
