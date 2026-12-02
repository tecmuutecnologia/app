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
