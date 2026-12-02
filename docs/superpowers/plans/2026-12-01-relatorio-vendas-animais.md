# Relatório de Vendas de Animais Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Aba "Relatório Vendas Animais" com período, resumo e cards no visual do card de leite, e "Gerar PDF" com logo e nome do app.

**Architecture:** Regras puras (período, filtro, resumo) em `lib/domain/financeiro/relatorio_vendas.dart`; montagem do PDF em bytes num serviço separado da gravação/abertura; view nova no lugar da `VendasPorMesView`, com injetáveis para teste; a página do Financeiro só renomeia abas, liga o rodapé e busca os dados do cabeçalho no ObjectBox.

**Tech Stack:** Flutter, ObjectBox, `pdf` 3.10 (`package:pdf/widgets.dart`), `open_file`, `path_provider`, `intl` (locale `'pt'`).

**Spec:** `docs/superpowers/specs/2026-12-01-relatorio-vendas-animais-design.md`

## Global Constraints

- Textos das abas, exatos: `Relatório Leite` e `Relatório Vendas Animais`.
- Nome do app no PDF, exato: `Tecmuu`; título: `Relatório de Vendas de Animais`; rodapé: `Gerado pelo Tecmuu em dd/MM/aaaa HH:mm` e `Página X de Y`.
- PDF: A4 retrato; fontes `assets/fonts/Roboto-Regular.ttf` / `Roboto-Bold.ttf`; logo `assets/images/logo-2.png`; laranja `#F75E38`.
- Valores sempre por `formatarReais` (`R$ 1.234,56`); datas `dd/MM/yyyy`; meses por `DateFormat(..., 'pt')`.
- Offline: nada de rede para montar a tela ou o PDF.
- Venda com `isDeleted == true` nunca aparece (tela, resumo, PDF).
- Comentários e textos em pt-BR, no estilo do código vizinho.

## Review Focus

- Venda com data inválida/vazia: some de qualquer período com datas, aparece só em "Tudo" (no grupo "Sem data" da tela e no fim da tabela do PDF, data "—"). → teste na Task 1 e na Task 2.
- Limites do período inclusivos (venda no 1º e no último dia entra; "Mês passado" em janeiro = dezembro do ano anterior). → testes na Task 1.
- Animal sem nome e/ou brinco ≤ 0: título "Animal sem nome" ou o brinco; coluna Brinco "—". → testes nas Tasks 2 e 3.
- Muitas vendas (ex.: 120): PDF pagina, cabeçalho em todas as páginas. → teste na Task 2.
- Período sem vendas: botão "Gerar PDF" desabilitado e vazio "Nenhuma venda neste período". → teste na Task 3.

---

### Task 1: Período, filtro e resumo (domínio puro)

**Files:**
- Modify: `lib/domain/financeiro/vendas_por_mes.dart` (campos novos em `VendaResumo`)
- Create: `lib/domain/financeiro/relatorio_vendas.dart`
- Test: `test/domain/financeiro/relatorio_vendas_test.dart`

**Interfaces:**
- Produces:
  - `VendaResumo` ganha `final String nome; final int brinco; final String categoria;` com defaults `''`, `0`, `''` (construtor continua compatível).
  - `enum AtalhoPeriodo { esteMes, mesPassado, esteAno, tudo, personalizado }`
  - `class PeriodoVendas { final DateTime? inicio; final DateTime? fim; const PeriodoVendas.tudo(); PeriodoVendas(DateTime inicio, DateTime fim); bool get ehTudo; bool contem(DateTime? data); String get descricao; }` — datas normalizadas para o dia; `contem` inclusivo; em "tudo" contém inclusive `null`; com datas, `null` nunca. `descricao`: `'01/01/2026 a 31/12/2026'` ou `'Todas as vendas'`.
  - `PeriodoVendas periodoDoAtalho(AtalhoPeriodo a, DateTime hoje)` (`personalizado` lança `ArgumentError`).
  - `List<VendaResumo> vendasNoPeriodo(List<VendaResumo> vendas, PeriodoVendas p)`
  - `class ResumoVendas { final int quantidade; final double total; final double media; final Map<String, ({int quantidade, double total})> porCategoria; }` e `ResumoVendas resumirVendas(List<VendaResumo> vendas)` — categoria vazia vira `'Sem categoria'`; média 0 sem vendas.

- [ ] **Step 1: Testes que falham** em `relatorio_vendas_test.dart`:
  - `periodoDoAtalho(esteMes, DateTime(2026,12,1,21))` → 01/12/2026 a 31/12/2026.
  - `mesPassado` com hoje 15/01/2026 → 01/12/2025 a 31/12/2025.
  - `esteAno` com hoje 01/12/2026 → 01/01/2026 a 31/12/2026; `tudo` → `ehTudo`, `descricao == 'Todas as vendas'`.
  - `contem`: 01/12 e 31/12 (às 23:59) dentro; 30/11 e 01/01/2027 fora; `null` fora com datas, dentro em tudo.
  - `vendasNoPeriodo` com uma venda `data: null` → fora em "este mês", presente em "tudo".
  - `resumirVendas` de 3500 (Novilhas) + 3500 (Vacas) + 1000 (Vacas) → quantidade 3, total 8000, média ≈ 2666.67, `porCategoria['Vacas'] == (quantidade: 2, total: 4500.0)`; lista vazia → 0/0/0 e mapa vazio; categoria `''` → chave `'Sem categoria'`.
  - `PeriodoVendas(DateTime(2026,1,1), DateTime(2026,12,31)).descricao == '01/01/2026 a 31/12/2026'`.

- [ ] **Step 2:** `flutter test test/domain/financeiro/relatorio_vendas_test.dart` → FAIL (arquivo não existe).
- [ ] **Step 3:** Implementar os campos em `VendaResumo` e o arquivo `relatorio_vendas.dart` com as interfaces acima.
- [ ] **Step 4:** `flutter test test/domain/financeiro/` → PASS (inclui `vendas_por_mes_test.dart` intacto).
- [ ] **Step 5: Commit** `feat(vendas): período, filtro e resumo do relatório de vendas`

### Task 2: PDF do relatório

**Files:**
- Create: `lib/core/services/pdf_vendas_animais.dart`
- Test: `test/core/services/pdf_vendas_animais_test.dart`

**Interfaces:**
- Consumes: `VendaResumo`, `PeriodoVendas`, `ResumoVendas`, `resumirVendas` (Task 1); `formatarReais`.
- Produces:
  - `class CabecalhoRelatorio { final String propriedade, enderecoPropriedade, tecnico, empresaTecnico, telefoneTecnico, emailTecnico; }` (todos `String`, default `''`).
  - `class RecursosPdf { final Uint8List logo; final pw.Font regular, negrito; }` e `Future<RecursosPdf> carregarRecursosPdf()` (via `rootBundle`).
  - `Future<Uint8List> montarPdfVendasAnimais({required List<VendaResumo> vendas, required PeriodoVendas periodo, required CabecalhoRelatorio cabecalho, required RecursosPdf recursos, required DateTime geradoEm})`
  - `String nomeArquivoVendas(String propriedade, PeriodoVendas p)` → `vendas-animais_<propriedade-sanitizada>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf` (em tudo: `..._todas.pdf`); sanitizar = minúsculas, sem acento, não-alfanumérico → `-`.
  - `Future<void> abrirPdfVendasAnimais(Uint8List bytes, String nomeArquivo)` — grava em `getTemporaryDirectory()` e `OpenFile.open`.

Conteúdo (do spec): `pw.MultiPage` A4 com `header` (logo 40pt + "Tecmuu" bold + "Gestão de rebanho leiteiro"; à direita título e `periodo.descricao`; filete laranja) em todas as páginas; 1ª página: bloco Propriedade | Técnico (omite campos vazios), três cartões (Vendidos, Total em laranja, Média por animal); `pw.TableHelper`/`pw.Table` Data | Animal | Brinco | Categoria | Valor, cabeçalho laranja com texto branco, zebrado `#F7F7F7`, ordem cronológica crescente com sem-data no fim (data "—"), brinco ≤ 0 → "—"; linha `TOTAL (N animais)`; "Por categoria" só com 2+ categorias; `footer` com o texto de geração e `Página X de Y`.

- [ ] **Step 1: Testes que falham** (com `TestWidgetsFlutterBinding.ensureInitialized()` e `carregarRecursosPdf()` real dos assets):
  - 2 vendas → bytes não vazios e `String.fromCharCodes(bytes.take(4)) == '%PDF'`.
  - 0 vendas → também gera `%PDF` (não lança).
  - 120 vendas → gera sem lançar e o PDF tem mais de uma página (contar `'/Type /Page'` sem `s` no texto dos bytes ≥ 2).
  - venda com `data: null`, `nome: ''`, `brinco: 0` → não lança.
  - `nomeArquivoVendas('Fazenda São João', PeriodoVendas(DateTime(2026,1,1), DateTime(2026,12,31))) == 'vendas-animais_fazenda-sao-joao_2026-01-01_a_2026-12-31.pdf'`; com `PeriodoVendas.tudo()` termina em `_todas.pdf`.
- [ ] **Step 2:** `flutter test test/core/services/pdf_vendas_animais_test.dart` → FAIL.
- [ ] **Step 3:** Implementar o arquivo conforme as interfaces e o conteúdo acima (`pw.ThemeData.withFont(base: regular, bold: negrito)`).
- [ ] **Step 4:** Mesmo comando → PASS.
- [ ] **Step 5: Commit** `feat(vendas): PDF do relatório de vendas de animais`

### Task 3: View "Relatório Vendas Animais"

**Files:**
- Create: `lib/features/financeiro/presentation/widgets/relatorio_vendas_animais_view.dart`
- Delete: `lib/features/financeiro/presentation/widgets/vendas_por_mes_view.dart` e `test/features/financeiro/vendas_por_mes_view_test.dart` (casos migram para o teste novo); ajustar `widgets/index.dart` se exportar a antiga.
- Test: `test/features/financeiro/relatorio_vendas_animais_view_test.dart`

**Interfaces:**
- Consumes: Task 1 inteira; `AppCard`, `FaixaInfoAnimal`/`InfoAnimal` (`core/ui/card_animal_lista.dart`), `tituloNomeBrinco`, `MenuIconTile`, `AbaPilula`/pílulas do `PainelLista` se servirem ao seletor, `AppTokens`.
- Produces: `class RelatorioVendasAnimaisView extends StatefulWidget { const RelatorioVendasAnimaisView({super.key, required String propriedadePath, Stream<List<VendaAnimalEntity>>? vendas, VoidCallback? aoAbrir, DateTime Function()? hoje, Future<void> Function(List<VendaResumo> vendas, PeriodoVendas periodo)? aoGerarPdf}); }` — `aoGerarPdf == null` esconde o rodapé (a página sempre passa).

Comportamento (do spec): pílulas Este mês · Mês passado · Este ano · Tudo · Personalizar (padrão Este ano; Personalizar abre `showDateRangePicker` e passa a mostrar o intervalo escolhido); texto `periodo.descricao`; `FaixaInfoAnimal` Vendidos · Total (destaque) · Média; rótulo de mês leve com o total do mês (via `agruparVendasPorMes` sobre as filtradas); card da venda no desenho do `_cardRelatorio` de leite (bloco de data dia/mês, título `tituloNomeBrinco` ou "Animal sem nome", subtítulo "Categoria · Brinco N" sem a parte do brinco quando ≤ 0 ou igual ao título, valor w700 `AppTokens.positivo`); vazios "Nenhuma venda registrada" (sem vendas) e "Nenhuma venda neste período"; rodapé fixo `Gerar PDF` (estilo do "Novo relatório"), desabilitado sem vendas no período, com carregando durante o `await`.

- [ ] **Step 1: Testes que falham** (com `hoje: () => DateTime(2026, 12, 1)`, `initializeDateFormatting('pt')`):
  - abre em "Este ano": vendas de 01/12/2026 (3500, Novilhas, brinco 1854, nome '1854') e 23/11/2026 (3500, Vacas, 'Darth') aparecem; uma de 10/10/2025 não; faixa mostra `2` e `R$ 7.000,00`.
  - tocar "Este mês" → só a de dezembro; `R$ 3.500,00` como total.
  - tocar "Tudo" → as três, mais uma com `dtVenda: ''` sob "Sem data".
  - venda `isDeleted` nunca aparece.
  - sem vendas → "Nenhuma venda registrada"; com vendas fora do período → "Nenhuma venda neste período" e botão "Gerar PDF" desabilitado.
  - tocar "Gerar PDF" chama `aoGerarPdf` com as 2 vendas do período e `periodo.descricao == '01/01/2026 a 31/12/2026'`.
  - venda sem nome e brinco 0 → "Animal sem nome".
- [ ] **Step 2:** `flutter test test/features/financeiro/relatorio_vendas_animais_view_test.dart` → FAIL.
- [ ] **Step 3:** Implementar a view (converter `VendaAnimalEntity` → `VendaResumo` preenchendo `nome`, `brinco`, `categoria = grupoAnimal`); `aoAbrir` padrão = `OfflineFirstSyncService.instance.puxarVendas(propriedadePath)` como hoje.
- [ ] **Step 4:** `flutter test test/features/financeiro/` → PASS; `dart analyze lib/features/financeiro lib/domain/financeiro lib/core/services/pdf_vendas_animais.dart` → sem issues.
- [ ] **Step 5: Commit** `feat(vendas): aba Relatório Vendas Animais com período e resumo`

### Task 4: Ligar na página do Financeiro, doc e validação no simulador

**Files:**
- Modify: `lib/features/financeiro/presentation/pages/relatorio_financeiro_page.dart` (abas ~linha 309, `TabBarView`, comentário do `_abas`)
- Modify: `docs/` — acrescentar a seção do relatório onde a venda está documentada (spec `2026-11-18-venda-animais-design.md` não muda; criar `docs/relatorio-vendas-animais.md` curto: o que é, regras do período, arquivos).

**Interfaces:**
- Consumes: `RelatorioVendasAnimaisView` (Task 3); `CabecalhoRelatorio`, `carregarRecursosPdf`, `montarPdfVendasAnimais`, `nomeArquivoVendas`, `abrirPdfVendasAnimais` (Task 2); `PropriedadeRepository`, `TecnicoRepository`, `PersonRepository` como em `resumo_rebanho_page.dart:490-500` (propriedade: `displayName`, `'${endereco} - ${cidade}'`; técnico: `displayName`, `empresa`, `phoneNumber`, `email`).

- [ ] **Step 1:** Abas `AbaPilula('Relatório Leite')`, `AbaPilula('Relatório Vendas Animais')`; segunda aba = `RelatorioVendasAnimaisView(propriedadePath: ..., aoGerarPdf: _gerarPdfVendas)`; `_gerarPdfVendas` monta o cabeçalho do ObjectBox, gera e abre; erro → `SnackBar` "Não foi possível gerar o PDF.".
- [ ] **Step 2:** `flutter test` (suíte inteira) → All tests passed; `dart analyze lib` sem issues novas.
- [ ] **Step 3:** Hot reload no iPhone 17 Pro (`0813025E-…`, FIFO `scratchpad/fifo_tec`), teste100 › Financeiro: conferir nomes das abas (rolam se não couberem), período padrão "Este ano" com a venda 1854 e a Darth, total R$ 7.000,00, "Gerar PDF" abre o visualizador com logo + "Tecmuu" no cabeçalho; prints em scratchpad.
- [ ] **Step 4: Commit** `feat(vendas): relatório de vendas na aba do Financeiro` (+ doc).
