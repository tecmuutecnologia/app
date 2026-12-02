# Relatório de Vendas de Animais

Aba **"Relatório Vendas Animais"** do Financeiro (a outra aba passou a se
chamar **"Relatório Leite"**). Para produtor e técnico; funciona offline.

- **Período:** Este mês · Mês passado · Este ano (padrão) · Tudo ·
  Personalizar. Limites inclusivos. Venda sem data válida só aparece em
  "Tudo" (grupo "Sem data"). Venda desfeita (`isDeleted`) nunca aparece.
- **Resumo:** Vendidos · Total · Média por animal.
- **Cards:** no desenho do card de leite; título = nome do animal (sem nome:
  "Brinco N"; sem nada: "Animal sem nome"); subtítulo = categoria e, se não
  for o título, o brinco.
- **Gerar PDF:** gera exatamente as vendas e o período da tela. A4, cabeçalho
  com logo + "Tecmuu" em todas as páginas, propriedade e técnico (do
  ObjectBox), cartões de resumo, tabela cronológica com TOTAL, totais por
  categoria (2+ categorias) e "Gerado pelo Tecmuu em … / Página X de Y".
  Abre no visualizador do aparelho, de onde se compartilha.

Arquivos: regras em `lib/domain/financeiro/relatorio_vendas.dart`; PDF em
`lib/core/services/pdf_vendas_animais.dart`; aba em
`lib/features/financeiro/presentation/widgets/relatorio_vendas_animais_view.dart`.
Desenho: `docs/superpowers/specs/2026-12-01-relatorio-vendas-animais-design.md`.

## Relatório Leite (mesma tela)

A aba **"Relatório Leite"** usa o mesmo seletor de período (padrão Este ano;
em "Tudo" mostra "Todos os relatórios"), filtrando pela data do relatório.

- **Resumo da produção:** Litros no período · Recebido · **Líquido** (somas)
  e Média L/dia · Preço médio/L · Custo médio/L (médias simples entre os
  relatórios que têm o valor; sem valor → "—").
- Os valores gravados como texto ("R$ 15.000,00", "-R$ 1.000,00", "2.5")
  são lidos por `valorDeTexto`; vazio/inválido não entra em soma nem média.
- Rodapé com **Novo relatório** e **Gerar PDF** lado a lado.
- **PDF "Relatório de Produção Leiteira"**, A4 paisagem: mesmo cabeçalho/rodapé
  do de vendas, 6 cartões, tabela Data · Vacas em lactação · Litros no mês ·
  L/dia · Preço/L · Recebido · Despesas · Líquido · Custo/L e linha TOTAL.
  Um ano (12 meses + TOTAL) cabe numa página.

Arquivos: `lib/domain/financeiro/relatorio_leite.dart`,
`lib/core/services/pdf_leite.dart`, peças comuns em
`lib/core/services/pdf_comum.dart`, aba em
`lib/features/financeiro/presentation/widgets/relatorio_leite_view.dart`,
seletor em `.../widgets/seletor_periodo.dart`.
Desenho: `docs/superpowers/specs/2026-12-01-relatorio-leite-periodo-pdf-design.md`.
