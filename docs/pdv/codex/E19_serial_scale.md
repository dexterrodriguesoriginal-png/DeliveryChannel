# E19 · Balança serial no PDV

## Preparar o aparelho

1. Abra o PDV por HTTPS no Chrome ou Edge do computador. Feche outros programas que usam a porta.
2. Na barra do aparelho, abra **Balança**, marque **Usar balança neste aparelho** e escolha o modelo antes dos ajustes finos. A troca de modelo restaura o formato sugerido.
3. Confira no manual e no visor a unidade, as casas implícitas e os parâmetros da porta. O padrão é 9600 baud, 8 bits de dados, sem paridade e 1 bit de parada. O comando usa pares HEX. Deixe vazio para transmissão contínua.
4. Clique em **Salvar**, depois em **Conectar balança** e selecione a porta. Use **Testar** antes de vender. Para desligar, desmarque a opção e salve.
5. Confira zero, carga conhecida de 350 g, oscilação, retirada da carga e desconexão do cabo. Verifique também uma segunda carga conhecida para descartar erro de unidade. Se algo divergir, desligue a leitura e use a etiqueta ou o teclado.

A configuração começa desligada e fica no armazenamento local, por ID do aparelho. O navegador controla a permissão. Ao abrir o caixa ou reconectar o cabo, o PDV busca uma única porta autorizada com os mesmos IDs USB de fabricante e produto. Sem IDs ou com várias candidatas, selecione novamente. Os IDs identificam o modelo e podem coincidir entre aparelhos. Confira a balança após trocar adaptadores.

## Formatos a homologar

| Modelo | Pedido inicial | Quadro de exemplo | Observações |
| --- | --- | --- | --- |
| Toledo (Prix) | 05 a cada 300 ms | STX 00350 ETX | Variante numérica simples, a homologar |
| Filizola | 05 a cada 300 ms | STX 00350 ETX | Variante numérica simples, a homologar. Confira se termina em CR |
| Elgin (DP) | 05 a cada 300 ms | STX 00350 ETX | Hipótese de compatibilidade, a homologar. Confirme o protocolo do modelo antes de habilitar |
| Genérico | contínuo | ST,0.350 kg CR LF | Primeiro número, a homologar. Use apenas se o peso for o primeiro número |

STX e ETX são 02 e 03 em HEX. CR/LF aceita qualquer um dos dois terminadores. O padrão em kg usa três casas implícitas para inteiros. Com vírgula ou ponto, vale o separador recebido. Para inteiros em gramas, escolha g e zero casas. Um comando incorreto pode alterar o equipamento. Use apenas o comando de consulta documentado pelo fabricante.

Referências públicas de implementação para variantes e indicadores [Toledo](https://github.com/frones/ACBr/blob/master/Fontes/ACBrSerial/ACBrBALToledo.pas) e [Filizola](https://github.com/frones/ACBr/blob/master/Fontes/ACBrSerial/ACBrBALFilizola.pas). O formato Elgin DP ainda precisa de confirmação pelo manual e por amostras reais. Consulte também a [documentação Web Serial](https://developer.chrome.com/docs/capabilities/serial).

## Venda e diagnóstico

Selecione um produto por kg sem informar quantidade. O painel **Peso** exibe a prévia. Com 0,350 kg a R$ 39,90/kg, confira R$ 13,97. Enter confirma peso positivo e estável. Esc cancela. **Digitar peso** permite usar kg ou g. Etiquetas e quantidades explícitas seguem o fluxo anterior. O servidor recalcula o preço.

No genérico, ST inicial indica estabilidade e US indica movimento. Sem indicação, as três últimas leituras devem ficar a até 2 g da atual em 1,5 s. Após 2 s sem nova leitura, a confirmação fica bloqueada. IIIII, NNNNN, SSSSS e OL, zero, negativos e quadros inválidos também bloqueiam a confirmação. Quadros acima de 256 bytes são descartados após registrar o erro.

Em **Diagnóstico**, confira os totais e os últimos 50 quadros com horário UTC, texto, HEX e peso ou motivo de rejeição. **Copiar diagnóstico** coloca esses dados na área de transferência local. Revise antes de compartilhar. O histórico fica em memória até sair ou alterar a configuração. Nenhum quadro é enviado pela integração.

A verificação automatizada usa porta simulada. Ainda faltam homologação física por marca e teste USB-serial em Chrome e Edge reais. Tara e zero remotos ficam fora desta etapa.
