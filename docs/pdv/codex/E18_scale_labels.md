# E18 · Balança e etiquetas

## Configurar a loja

1. No cadastro do produto vendido por peso, confira o preço por kg e o PLU de 4 a 6 dígitos.
2. Em **Regras do caixa → Balança e etiquetas**, escolha o prefixo, o tamanho do PLU, a unidade do valor e o tamanho do valor. O último dígito é o verificador EAN-13.
3. Cole uma etiqueta no testador mesmo com a leitura desligada. Confira o produto, o peso e o subtotal. O testador simula a interpretação da balança. Na venda, um código de barras principal, alternativo ou SKU exato tem prioridade.
4. Ligue a leitura, salve e reabra a tela de venda. O aparelho consulta o formato com o caixa aberto e o mantém em memória para evitar consumir o limite compartilhado a cada leitura.

A leitura começa desligada. O exemplo original `2 CCCCC VVVVV D` soma 12 dígitos. Para conservar o prefixo e o tamanho do PLU, o padrão usa **2 CCCCC VVVVVV D** em gramas. O campo de seis dígitos pode começar com zero. Outros formatos válidos incluem `20 CCCCC VVVVV D`, `2 CCCCCC VVVVV D`, `2 CCCC VVVVVVV D` e `22 CCCC VVVVVV D` (o valor aceita de 5 a 7 dígitos). Confira o layout programado no equipamento.

| Formato | Exemplo de peso (350 g) | Exemplo de preço (R$ 13,97) |
| --- | --- | --- |
| 2 + 5 + 6 + D | 2001230003500 | 2001230013974 |
| 20 + 5 + 5 + D | 2000123003504 | 2000123013978 |
| 22 + 4 + 6 + D | 2201230003504 | 2201230013978 |
| 2 + 6 + 5 + D | 2000123003504 | 2000123013978 |
| 2 + 4 + 7 + D | 2012300003504 | 2012300013978 |

São exemplos sintéticos com verificador válido. Na comparação, `00123` e `0123` viram `123`. Se ambos existirem, corrija a duplicidade antes de vender. A mensagem preserva o PLU impresso.

## Vender

Leia o código e pressione Enter. Em modo preço, o PDV divide os centavos pelo preço vigente em centavos/kg e arredonda ao grama. Se houver diferença, mostra também o valor impresso. O servidor recalcula o preço em `pos_sale_v3`.

Para pesar manualmente, escolha o produto e digite em kg ou gramas inteiras. Confira a prévia, confirme com Enter ou cancele com Esc. O intervalo é de 0,001 a 9999,999 kg.

## Banco e verificação

A migração `20261217000100_pdv_e18_scale_labels.sql` cria somente a tabela com RLS sem políticas e três RPCs. Leitura e gravação administrativas exigem, respectivamente, `pdv_view_other_registers` e `pdv_reconcile`. O aparelho usa o tenant da sessão validada por `_pdv_cash_lock`. Os controles existentes verificam `_pdv_v2_enabled`.

**O rollback apaga todos os formatos salvos.** Preserve os dados necessários antes de executar `supabase/rollback/20261217000100_pdv_e18_scale_labels_down.sql`. Ele confere a assinatura do catálogo gravada no comentário da tabela e recusa divergências. A reaplicação volta ao padrão desligado.

Para reproduzir localmente, execute `node supabase/tests/pdv_scale/run_e18_pglite.mjs` e `npx vitest run src/pdv/sale src/repositories/pdvScaleRepository.test.ts CashAdmin.test.tsx`. A suíte usa as definições fornecidas em `E18_live_definitions_staging.sql`. A homologação com balança, leitor, etiquetas físicas, navegador e celular reais continua pendente. Conexão serial está fora da E18.
