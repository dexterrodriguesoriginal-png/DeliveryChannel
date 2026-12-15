# E16 · Caixa do operador

## Operação

Com o PDV v2 ativo, abra **Caixa** pelo topo da venda, por F1 ou pelo painel **Sair**. Conclua ou descarte a venda antes. Uma tentativa pendente continua no pagamento. Esc volta um nível. O resumo mostra a abertura, a quantidade de vendas, os cinco últimos recibos e as entradas e retiradas manuais.

- **Suprimento** registra reforço de troco ou outro motivo.
- **Sangria** registra cofre, depósito bancário, pagamento de fornecedor, troco para outro caixa ou outro motivo. Acima do dinheiro disponível, o servidor recusa sem informar o saldo.
- **Outro** exige pelo menos três caracteres. O limite da E5 é de 300 caracteres incluindo o prefixo “Outro: ”, restando 293 para o texto.
- **Fechar caixa** aceita dinheiro direto ou a soma de cédulas e moedas de R$ 200 a R$ 0,05. Confira as demais formas na maquininha. Campos opcionais vazios equivalem a zero. Revise a contagem antes de confirmar. O turno fechado não reabre. Imprima o comprovante de 80 mm antes de voltar à abertura de caixa ou trocar de operador.

## Configuração

Use o JSON de `tenant_modules.config` do módulo `pos`. A habilitação continua em `_pdv_v2_enabled`. A interface de configuração fica para a E17.

| Chave | Padrão | Efeito |
| --- | --- | --- |
| `pdv_blind_close` | true | Oculta valores das vendas no resumo e esperado e diferenças numéricas na resposta e no comprovante. |
| `pdv_show_difference` | false | No cego, permite a indicação “Diferença registrada” quando houver divergência. |
| `pdv_withdrawal_limit` | 200 | Acima desse valor em reais a sangria exige aprovação. |
| `pdv_close_diff_limit` | 5 | Acima desse valor absoluto em reais de diferença no dinheiro, o fechamento exige aprovação. |

Tipos incompatíveis e limites negativos usam os padrões. No modo aberto a resposta e o comprovante incluem contagem, esperado e diferença por forma. O esperado soma abertura, vendas líquidas de troco, suprimentos e ajustes assinados e subtrai sangrias e devoluções. A sessão é travada como na venda E6.

## Permissões e auditoria

OWNER, MANAGER e CASHIER recebem por padrão `pdv_cash_movement` e `pdv_close_register`. OWNER e MANAGER recebem também `pdv_approve` e `pdv_view_other_registers` (reservada à E17). As RPCs exigem vínculo e perfil de funcionário ativos. Uma conta sem perfil ativo não opera a gaveta, mesmo que o papel tenha a permissão.

A V1 usa usuário e PIN de outro funcionário com autorização. A senha do Auth não é verificável por SQL. A verificação reutiliza `staff_verify_pin`, inclusive bloqueio e limite por ator. As recusas retornam um resultado para persistir a auditoria. A aprovação dura 60 segundos, é consumida uma vez e guarda apenas o hash do token. O cliente reenvia imediatamente a operação, mantendo a chave UUID do movimento inclusive se a resposta se perder e o operador tentar novamente na mesma tela.

Para WITHDRAWAL, `p_amount` é o valor da sangria. Para CLOSE_DIFFERENCE, é o dinheiro **contado**. O servidor calcula e vincula o valor absoluto da diferença ao operador, sessão e ação. Assim a tela consegue pedir autorização sem receber o esperado. O PIN é apagado do campo ao enviar. O token só vive durante o reenvio.

O sigilo do modo cego cobre as respostas E16 e a interface. As políticas de leitura da E5 e E6 permanecem intactas. Um cliente com acesso direto às próprias linhas pode consultar movimentos ou dados da sessão. Restringir essa leitura também exigiria revisar as permissões anteriores.

## Instalação e reversão

Aplique `supabase/migrations/20261214000100_pdv_e16_cash_close.sql` depois da E10. O guard confere o MD5 sem CR de `_store_role_defaults` e o CHECK com `pdv_manage_design` do anexo vivo. A definição original fica em `private.pdv_e16_restore`. Divergência causa PRECONDITION_FAILED.

Use `supabase/rollback/20261214000100_pdv_e16_cash_close_down.sql` apenas antes do uso. ROLLBACK_REFUSED protege permissões explícitas novas, tentativas de aprovação, suprimentos, sangrias, chaves de movimento, sessões encerradas e alterações posteriores nas definições. Nesse caso preserve o histórico e prepare uma migração corretiva. A suíte `node supabase/tests/pdv_cash/run_e16_pglite.mjs` verifica a restauração integral em LF e CRLF e exercita o fluxo com venda real da E6.
