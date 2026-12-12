# E9 · Motor de aparência do PDV

## Documento e modelo

O documento salvo contém a versão do formato, o identificador do modelo e somente os ajustes da loja. A versão de publicação é um contador separado por loja.

```json
{
  "schema_version": 1,
  "model_id": "classico",
  "overrides": {
    "brand": { "name": "Café da praça" },
    "shape": { "radius": 18 },
    "screensaver": { "timeout_seconds": 15 }
  }
}
```

O documento inicial usa `overrides: {}`. O [Clássico completo](../../../src/pdv/design/models/classico.json) preenche layout, forma, tipografia, 15 cores e modo, movimento, marca e repouso. A resolução copia o modelo, mescla objetos recursivamente e ignora campos desconhecidos. Modelo desconhecido ou valor inválido volta ao Clássico. A gravação rejeita campos desconhecidos, inclusive dentro de objetos, e limita o documento a 16 KiB.

As listas estão em `types.ts`. Para campos sem faixa explícita no plano, a E9 adotou raio de 0 a 32 px, elevação de 0 a 3, escala de 0,875 a 1,5, total de 2 a 8 rem e imagens de 1 a 60 segundos. A fonte pode ser herdada, do sistema, Arial, Inter ou Roboto. O nome aceita 60 caracteres, a frase 80 e cada logo HTTPS até 500. Logo e identificador de vídeo podem ficar nulos. O vídeo aceita UUID. O protetor será implementado na E10.

O cálculo WCAG exige 4,5 no mínimo entre texto e fundo, texto e painel, botão e seu texto, perigo e seu texto, destaque e seu texto, cartão e seu texto e cartão e preço. A validação usa os valores hexadecimais resolvidos. No Clássico, o destaque acompanha a identidade do manifesto e o botão mantém a mistura de 34% da cor com branco. O cálculo não avalia gradientes ou o manifesto em tempo de execução. Na venda, os textos pequenos respeitam o piso de 14 px e os controles mantêm o mínimo de 48 px do shell.

## Contrato de acesso

Todas as chamadas recebem `p_tenant uuid` e exigem sessão e módulo com `pdv_v2` ativo (não existe ferramenta `pos` em `store_tools`, cuja CHECK aceita só waiter/kitchen). A tabela mantém RLS sem políticas. Dono e gerente recebem `pdv_manage_design` por padrão.

| RPC | Regra e resultado |
| --- | --- |
| get_pdv_design | Com pdv_sell ou pdv_manage_design, devolve version e design publicado. Sem linha, versão 0 e Clássico. |
| get_pdv_design_admin | Exige gestão, assim como todas as escritas. Devolve version, published e draft. As escritas devolvem esse mesmo formato. |
| save_pdv_design_draft | Recebe p_doc, valida e salva até 60 vezes por minuto por usuário. A primeira gravação cria a versão 1 com Clássico publicado. |
| publish_pdv_design | Bloqueia a linha, verifica p_expected_version opcional, revalida e publica. Incrementa uma vez, limpa o rascunho e registra autor e horário. Sem rascunho retorna NO_DRAFT. Versão divergente retorna VERSION_CONFLICT. |
| discard_pdv_design_draft | Limpa o rascunho sem alterar a publicação. |

O operador usa o cliente de sessão do aparelho. A E11 usará o cliente do painel para gestão. O hook consulta ao entrar na venda, a cada 60 segundos e no evento online. Guarda a publicação em `pdv:design:<loja>:<versão>`, com ponteiro separado por loja. Falha de rede mantém a última publicação válida ou o Clássico. A publicação pendente só entra com o carrinho vazio.

## Evolução e reversão

Na E31, inclua o modelo completo em `models/`, registre em `models/index.ts`, amplie o tipo de identificador e a seleção nos validadores TS e SQL em nova migração. Implemente os slots responsivos em CSS e amplie os snapshots. Até lá, variantes válidas ficam salvas e os atributos de layout seguem o Clássico.

A migração 20261212000100 confere o CHECK e o MD5 da função de permissões sem CR. Preserva o original em `private.pdv_e9_restore`. O rollback confere as definições antes de restaurar o original, inclusive CRLF, e recusa dados de design, permissões explícitas novas ou divergências no esquema protegido. Investigue qualquer recusa antes de prosseguir.

## Verificação local

```sh
npx tsc --noEmit
npx vitest run src/pdv/design src/pdv/sale src/pdv/__tests__
node supabase/tests/pdv_design/run_e9_pglite.mjs
node supabase/tests/pdv_registers/run_e5_pglite.mjs
node supabase/tests/pdv_sale/run_e6_pglite.mjs
```

O PGlite usa o anexo de definições, compara o modelo SQL com o JSON do front e lê os mesmos casos do Vitest em `design/__fixtures__/cases.json`.
