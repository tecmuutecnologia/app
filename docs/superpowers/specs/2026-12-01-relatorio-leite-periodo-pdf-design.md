# Relatório Leite — período, resumo e PDF — desenho

Data: 01/12/2026 · Branch: `feat/relatorio-vendas-animais` (continua a do
relatório de vendas, para saírem juntos).

## Por quê

Mesmo motivo do relatório de vendas: o usuário quer **filtrar por período**
e **enviar em PDF** a produção leiteira, e ver um **resumo da produção** do
período no topo da aba, no mesmo visual da aba de vendas.

## Objetivos

1. Aba **"Relatório Leite"** ganha o **seletor de período** da aba de vendas
   (mesmo componente; Este mês · Mês passado · Este ano (padrão) · Tudo ·
   Personalizar). Filtra pela **data do relatório** (`dtRelatorio`).
2. Logo abaixo, **card de resumo da produção** (aprovado pelo usuário):
   - linha 1 (somas): **Litros no período** · **Recebido** · **Líquido**;
   - linha 2 (médias dos relatórios do período): **Média L/dia** · **Preço
     médio/L** · **Custo médio/L**.
3. Os cards mensais continuam como estão, filtrados pelo período.
4. **Rodapé:** "Novo relatório" e **"Gerar PDF"** lado a lado; PDF
   desabilitado sem relatórios no período.
5. **PDF "Relatório de Produção Leiteira"**, **A4 paisagem**: mesmo
   cabeçalho/rodapé do PDF de vendas (logo + "Tecmuu", título, período;
   "Gerado pelo Tecmuu em… / Página X de Y"), bloco propriedade/técnico,
   cartões com os 6 números, tabela um relatório por linha — **Data · Vacas
   em lactação · Litros no mês · L/dia · Preço/L · Recebido · Despesas ·
   Líquido · Custo/L** — ordem cronológica crescente, linha de **TOTAL**
   (soma de litros, recebido, despesas, líquido; "—" nas colunas de média).

## Fora do escopo / anti-objetivos

- Mudar o formulário de novo/editar relatório ou como os valores são
  gravados. PDF divergente da tela. Depender de internet.

## Abordagens

- **Escolhida:** reaproveitar o que o relatório de vendas criou — o período
  (`PeriodoVendas`/atalhos, já genérico) vira **compartilhado**, o seletor de
  período vira um widget próprio usado pelas duas abas, e o cabeçalho/rodapé/
  bloco de identificação do PDF viram peças comuns.
- Descartada: copiar o seletor e o cabeçalho do PDF para a aba de leite —
  duas cópias que divergem com o tempo.

## Regras

- **Valores gravados como texto** — conversão única, testada:
  - `"R$ 15.000,00"` (com espaço comum ou não separável), `"-R$ 1.000,00"`,
    `"R$ 0,25"` → formato brasileiro;
  - `"2.5"`, `"1500.0"` (`double.toString` de preço/L e despesas) → ponto
    decimal;
  - vazio/inválido → não entra na soma nem na média (não vira zero).
- **Somas:** litros (`litrosLeiteMes`), recebido (`totalRecebidoMes`),
  líquido (`faturamentoLiquido`), despesas (`despesasNoMes`, só no PDF).
- **Médias** (simples, entre os relatórios do período que têm o valor): L/dia
  (`litrosLeitePorDia` > 0), preço/L (`precoRecebidoPorLitro`), custo/L
  (`custoLitroLeite`). Sem relatórios → "—".
- Relatório com data inválida: só em "Tudo" (mesma regra das vendas).
- Relatório excluído (`isDeleted`) nunca entra.

## Tela

```
 [Relatório Leite] [Relatório Vendas Animais]
 ┌ 📅 Período            01/01/2026 a 31/12/2026 ┐
 │ (Este mês)(Mês passado)(Este ano)(Tudo)(Personalizar) │
 └──────────────────────────────────────────────┘
 ┌──────────────────────────────────────────────┐
 │ Litros no período │  Recebido   │  Líquido    │  ← FaixaInfoAnimal
 │     6.000 L       │ R$ 15.000,00│ R$ 13.500,00│     (destaque: Líquido)
 │  Média L/dia │ Preço médio/L │ Custo médio/L  │  ← segunda FaixaInfoAnimal
 │    200 L     │   R$ 2,50     │    R$ 0,25     │
 └──────────────────────────────────────────────┘
 [card 17/NOV … como hoje]
 ══ [ + Novo relatório ] [ 📄 Gerar PDF ] ══
```

Vazio do período: "Nenhum relatório neste período" (o vazio geral atual
continua quando não há relatório nenhum).

## Deixado para quem implementa

Nomes, divisão dos arquivos compartilhados, espaçamentos; textos exatos do
vazio; larguras das colunas do PDF em paisagem.
