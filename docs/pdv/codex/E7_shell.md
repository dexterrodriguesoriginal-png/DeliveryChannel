# E7 · Casca do PDV

## Operação

1. Abra `/pdv` e informe o código de uso único do painel. A tela do cliente permanece reservada em `/pdv/cliente`.
2. Entre com usuário e senha de funcionário. O cliente Supabase do PDV mantém a sessão separada do painel.
3. Se não houver sessão de caixa, selecione um caixa livre quando o aparelho não tiver caixa fixo. Informe o fundo ou escolha **Sem fundo**. A E8 acrescentará a venda.
4. Use **Bloquear** para se afastar. O prazo local aceita 1, 5 (padrão), 15 minutos ou Nunca. Uma sessão restaurada sempre começa bloqueada.
5. Digite o PIN de 4 a 6 dígitos ou escolha **Sem PIN? Usar senha**. Para trocar de operador, saia e entre com usuário e senha. Sair mantém a sessão de caixa aberta.

## Controles

- O contexto valida o aparelho e o interruptor da loja. A casca verifica `has_store_permission` para `pdv_sell` antes de consultar o caixa e revalida o acesso ao voltar à tela e a cada minuto enquanto ativa e visível. Revogação limpa o pareamento.
- O perfil do operador vem de `staff_profiles` com RLS. A RPC `staff_verify_pin` exige sessão e o identificador retornado deve coincidir com o do operador. O bloqueio protege a interface. As permissões das operações continuam sob responsabilidade do servidor.
- A RPC retorna INVALID para PIN incorreto e PIN ausente. A opção de senha fica sempre visível e usa `staff-login` do próprio operador. A lista de equipe exige permissão gerencial e não é consultada. Nenhum patch SQL ou migração.
- A página inicial recebe manifesto genérico. Após validar o contexto, a casca seleciona o manifesto pelo slug público e aplica a identidade da loja. Para instalar com essa identidade, aguarde o pareamento.
- O manifesto declara `start_url` igual a `/pdv` e escopo `/pdv/` conforme especificado. Como a URL inicial fica fora desse prefixo, alguns navegadores podem ignorar o escopo declarado e adotar `/`. O worker usa `/pdv` para cobrir a URL inicial e filtra as navegações exatas.
- O worker tenta preparar o HTML e arquivos estáticos na instalação, prioriza a rede e nunca guarda respostas de APIs. Sem rede, a interface pausa as ações. Não há fila de venda.
- Tela cheia depende do gesto de entrada ou desbloqueio. O Wake Lock é liberado ao bloquear ou ocultar e solicitado ao voltar à operação. Não há restrição de orientação.

## Verificação local

```sh
npx tsc --noEmit
npx vitest run server/pwa/__tests__/pdv.test.ts src/lib/pwa/__tests__/pdvManifest.test.ts src/pdv/shell/shell.test.ts src/pdv/device/__tests__/PdvDeviceApp.test.tsx
```

Em aparelhos reais, conferir instalação em Android, iOS e Windows, identidade após pareamento, tela cheia, rotação, suspensão e retorno, perda de conexão e retomada. Os testes locais usam mocks para autenticação, RPCs e APIs de tela.
