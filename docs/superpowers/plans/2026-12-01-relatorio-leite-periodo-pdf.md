# Relatório Leite — período, resumo e PDF — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Aba "Relatório Leite" com seletor de período, card de resumo da produção (6 números) e "Gerar PDF" (A4 paisagem).

**Architecture:** Regras puras em `lib/domain/financeiro/relatorio_leite.dart` (conversão dos valores-texto, filtro, resumo); peças de PDF comuns extraídas de `pdf_vendas_animais.dart` para `pdf_comum.dart`; seletor de período extraído da aba de vendas para widget próprio; a aba de leite sai da página para `RelatorioLeiteView` (testável), e a página só liga navegação e PDF.

**Tech Stack:** Flutter, ObjectBox, `pdf` 3.11.3, `intl` (`'pt'`).

**Spec:** `docs/superpowers/specs/2026-12-01-relatorio-leite-periodo-pdf-design.md`

## Global Constraints

- Rótulos exatos do resumo: `Litros no período`, `Recebido`, `Líquido` (destaque), `Média L/dia`, `Preço médio/L`, `Custo médio/L`.
- PDF: título `Relatório de Produção Leiteira`, A4 **paisagem**, cabeçalho/rodapé idênticos ao de vendas (logo, `Tecmuu`, período, `Gerado pelo Tecmuu em …`, `Página X de Y`).
- Colunas do PDF, nesta ordem: `Data`, `Vacas em lactação`, `Litros no mês`, `L/dia`, `Preço/L`, `Recebido`, `Despesas`, `Líquido`, `Custo/L`.
- Valor-texto vazio/inválido não entra em soma nem média; média sem valores → `—`.
- Relatório `isDeleted` nunca entra; data inválida só em "Tudo".
- Período padrão: Este ano. Reusar `PeriodoVendas`/`AtalhoPeriodo`/`periodoDoAtalho` sem renomear.

## Review Focus

- `"-R$ 1.000,00"` (líquido negativo) soma negativo, não positivo → teste na Task 1.
- `"R$ 15.000,00"` (espaço não separável) e `"R$ 15.000,00"` dão 15000 → Task 1.
- `"2.5"` (preço/L gravado como `double.toString`) = 2.5, não 25 → Task 1.
- Período só com relatórios sem preço/custo: médias "—", sem dividir por zero → Task 1 e Task 3.
- Aba de vendas continua idêntica após a extração do seletor/PDF comum → suítes das Tasks 2 e 3 incluem os testes antigos.

---

### Task 1: Regras do relatório de leite (domínio puro)

**Files:** Create `lib/domain/financeiro/relatorio_leite.dart`; Test `test/domain/financeiro/relatorio_leite_test.dart`

**Interfaces — Produces:**
- `double? valorDeTexto(String? texto)` — com `R$` ou `,` → formato BR (remove `.` de milhar, `,`→`.`); senão `double.tryParse`; aceita `-` antes ou depois do `R$`; espaços comuns/NBSP ignorados; vazio/inválido → `null`.
- `class LinhaLeite { final String id; final DateTime? data; final String dtTexto; final int vacasLactacao, litrosMes, litrosDia; final double? precoLitro, recebido, despesas, liquido, custoLitro; }`
- `List<LinhaLeite> leiteNoPeriodo(List<LinhaLeite> linhas, PeriodoVendas p)` — usa `p.contem(data)`.
- `class ResumoLeite { final int relatorios; final int litros; final double recebido, liquido, despesas; final double? mediaLitrosDia, precoMedio, custoMedio; }` e `ResumoLeite resumirLeite(List<LinhaLeite> linhas)` — somas ignoram `null`; médias simples só entre valores presentes (L/dia só > 0); sem valores → `null`.

- [ ] Step 1: testes — `valorDeTexto`: `'R$ 15.000,00'`→15000; `'R\$ 15.000,00'`→15000; `'-R$ 1.000,00'`→-1000; `'R$ -1.000,00'`→-1000; `'R$ 0,25'`→0.25; `'2.5'`→2.5; `'1500.0'`→1500; `''`/`null`/`'abc'`→null. `resumirLeite` de 2 linhas (6000 L, 200 L/dia, preço 2.5, recebido 15000, despesas 1500, líquido 13500, custo 0.25) + (3000 L, 100 L/dia, preço 3.0, recebido 9000, despesas null, líquido -500, custo null) → litros 9000, recebido 24000, líquido 13000, despesas 1500, média L/dia 150, preço médio 2.75, custo médio 0.25; lista vazia → zeros e médias null; `leiteNoPeriodo` com data null só em `PeriodoVendas.tudo()`.
- [ ] Step 2: `flutter test test/domain/financeiro/relatorio_leite_test.dart` → FAIL.
- [ ] Step 3: implementar.
- [ ] Step 4: `flutter test test/domain/financeiro/` → PASS.
- [ ] Step 5: commit `feat(leite): regras de período e resumo do relatório de leite`

### Task 2: PDF comum + PDF do leite

**Files:** Create `lib/core/services/pdf_comum.dart`, `lib/core/services/pdf_leite.dart`; Modify `lib/core/services/pdf_vendas_animais.dart` (passa a usar o comum; API pública inalterada — `CabecalhoRelatorio`, `RecursosPdf`, `carregarRecursosPdf` re-exportados de lá); Test `test/core/services/pdf_leite_test.dart` (+ `pdf_vendas_animais_test.dart` intacto).

**Interfaces — Produces:**
- `pdf_comum.dart`: `CabecalhoRelatorio`, `RecursosPdf`, `carregarRecursosPdf()` (movidos); `pw.Widget cabecalhoPaginaPdf(pw.ImageProvider logo, String titulo, PeriodoVendas p)`; `pw.Widget rodapePdf(pw.Context ctx, DateTime geradoEm)`; `pw.Widget identificacaoPdf(CabecalhoRelatorio c)`; `pw.Widget cartoesPdf(List<(String rotulo, String valor, bool destaque)> itens)`; `String slugArquivo(String texto)`; cores `kPdfLaranja`, etc.
- `pdf_leite.dart`: `Future<Uint8List> montarPdfLeite({required List<LinhaLeite> linhas, required PeriodoVendas periodo, required CabecalhoRelatorio cabecalho, required RecursosPdf recursos, required DateTime geradoEm})`; `String nomeArquivoLeite(String propriedade, PeriodoVendas p)` → `producao-leite_<slug>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf` / `_todas.pdf`. Reusa `abrirPdfVendasAnimais` renomeado para `abrirPdf` em `pdf_comum.dart` (vendas passa a chamar `abrirPdf`).
- Cartões: 6 (duas linhas de 3). Tabela: colunas da Global Constraints; números com `formatarReais`/milhar pt; `null` → `—`; linha TOTAL.

- [ ] Step 1: testes de `pdf_leite` — 2 linhas gera `%PDF`; 0 linhas gera; 60 linhas → ≥ 2 páginas; linha com tudo `null` não lança; `nomeArquivoLeite('Fazenda São João', ano)` = `'producao-leite_fazenda-sao-joao_2026-01-01_a_2026-12-31.pdf'`; página em paisagem: `PdfPageFormat.a4.landscape` (conferir `/MediaBox [0 0 841.89` no texto dos bytes).
- [ ] Step 2: rodar → FAIL.
- [ ] Step 3: extrair o comum, implementar o leite.
- [ ] Step 4: `flutter test test/core/services/` → PASS (vendas incluído); gerar amostra em scratchpad e conferir a imagem.
- [ ] Step 5: commit `feat(leite): PDF do relatório de produção leiteira`

### Task 3: Seletor de período compartilhado + `RelatorioLeiteView`

**Files:** Create `lib/features/financeiro/presentation/widgets/seletor_periodo.dart`, `.../widgets/relatorio_leite_view.dart`; Modify `.../widgets/relatorio_vendas_animais_view.dart` (usa o seletor); Test `test/features/financeiro/relatorio_leite_view_test.dart` (+ vendas intacto).

**Interfaces — Produces:**
- `class SeletorPeriodo extends StatelessWidget { const SeletorPeriodo({required AtalhoPeriodo atalho, required PeriodoVendas periodo, required ValueChanged<(AtalhoPeriodo, PeriodoVendas)> aoMudar, required DateTime Function() hoje}); }` — mesmo visual de hoje; o `showDateRangePicker` mora nele.
- `class RelatorioLeiteView extends StatefulWidget { const RelatorioLeiteView({required String propriedadePath, Stream<List<FinanceiroEntity>>? relatorios, DateTime Function()? hoje, required void Function(FinanceiroEntity) aoAbrir, required VoidCallback aoNovo, Future<void> Function(List<LinhaLeite>, PeriodoVendas)? aoGerarPdf}); }` — seletor, card de resumo (duas `FaixaInfoAnimal`, rótulos da Global Constraints; litros como `6.000 L`), cards mensais (o `_cardRelatorio` sai da página para cá, sem mudança visual), vazio geral atual + "Nenhum relatório neste período", rodapé com `Novo relatório` e `Gerar PDF` lado a lado (PDF desabilitado sem linhas). Padrão do stream = `FinanceiroRepository().watchByParentPath`.

- [ ] Step 1: testes (hoje 01/12/2026) — "Este ano" com relatórios 17/11/2026 e 10/10/2025: só o de 2026; resumo mostra `6.000 L` e `Líquido`; "Tudo" mostra os dois; período sem relatórios → "Nenhum relatório neste período" e PDF não chama; "Gerar PDF" recebe as linhas e `descricao == '01/01/2026 a 31/12/2026'`; tocar "Novo relatório" chama `aoNovo`; tocar no card chama `aoAbrir`; médias sem valor mostram `—`.
- [ ] Step 2: rodar → FAIL.
- [ ] Step 3: implementar; vendas passa a usar `SeletorPeriodo`.
- [ ] Step 4: `flutter test test/features/financeiro/` → PASS.
- [ ] Step 5: commit `feat(leite): período e resumo na aba Relatório Leite`

### Task 4: Ligar na página, doc e simulador

**Files:** Modify `lib/features/financeiro/presentation/pages/relatorio_financeiro_page.dart` (primeira aba = `RelatorioLeiteView`; remove `_listaRelatorios`/`_cardRelatorio`/`_vazio`/`_rodapeNovo` que migraram; `bottomNavigationBar` sai; `_gerarPdfLeite` igual ao de vendas, reaproveitando a montagem do `CabecalhoRelatorio` num método comum); Modify `docs/relatorio-vendas-animais.md` → acrescentar seção do leite.

- [ ] Step 1: ligar; `flutter test` inteiro → PASS; `dart analyze lib/features/financeiro lib/core/services lib/domain/financeiro` sem issues novas.
- [ ] Step 2: hot reload no iPhone 17 Pro, teste100 › Financeiro › Relatório Leite: resumo com o relatório de 17/11 (6.000 L, R$ 15.000,00, R$ 13.500,00, custo R$ 0,25), "Gerar PDF" abre paisagem com logo; vendas continua igual.
- [ ] Step 3: commit `feat(leite): relatório de leite com período e PDF na tela do Financeiro`
