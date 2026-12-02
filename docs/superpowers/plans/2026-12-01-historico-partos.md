# Histórico de partos — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Seção "Partos" no prontuário das fêmeas, alimentada por uma nova ação "Parto" (daqui para frente) e pelos filhotes antigos (recuperados), com página "Ver mais" e gráfico por ano.

**Architecture:** Regras puras em `lib/domain/animais/historico_partos.dart`; `AcaoEntity` ganha campos do filhote; o lançamento de parto grava a ação via função pura `acaoDeParto`; um serviço lê ações + filhotes do ObjectBox e monta o histórico; widgets de card/resumo/gráfico em `lib/features/prontuario/presentation/widgets/partos/`.

**Tech Stack:** Flutter, ObjectBox (codegen `dart run build_runner build`), fl_chart 1.0.0.

**Spec:** `docs/superpowers/specs/2026-12-01-historico-partos-design.md`

## Global Constraints

- `acao: 'Parto'`; campos novos: `dtParto`, `filhoteUidAnimalOffline`, `filhoteNome`, `filhoteBrinco` (int, 0 = sem), `filhoteSexo` ('Bezerras'/'Bezerros').
- Textos: título da seção `Partos`; resumo `N partos · X bezerras · Y bezerros` (singular quando 1: `1 parto`, `1 bezerra`, `1 bezerro`); `Data do parto`; `Sêmen / Touro`; `Fêmea`/`Macho`; `Filhote não cadastrado`; `recuperado do cadastro do filhote`; vazio `Nenhum parto registrado`.
- Seção só para grupos Vacas, Novilhas, "Novilha", Bezerras.
- Offline-first: tudo do ObjectBox.
- `objectbox.g.dart`/`objectbox-model.json` só mudam pelo build_runner.

## Review Focus

- Mãe com brinco ≤ 0 / -1 ou nome vazio: o casamento do campo `vaca` segue a mesma regra de gravação (só nome / só brinco) → Task 1.
- Filhote da mesma mãe já ligado por ação não aparece duas vezes → Task 1.
- Parto sem filhote cadastrado aparece ("Filhote não cadastrado") e conta só no total → Task 1 e 3.
- Origem lida antes de o parto limpar `nomeTouroUltimaInseminacao` → Task 2.
- Filhote de OUTRA propriedade com mesmo nome de mãe não entra → Task 1.

---

### Task 1: Regras do histórico (domínio puro)

**Files:** Create `lib/domain/animais/historico_partos.dart`; Test `test/domain/animais/historico_partos_test.dart`

**Interfaces — Produces:**
- `enum SexoFilhote { femea, macho }`; `SexoFilhote? sexoDoGrupo(String? grupo)` (Bezerras/Novilhas/Novilha/Vacas → fêmea; Bezerros/Touros → macho).
- `bool mostraPartos(String? grupo)` — Vacas, Novilhas, "Novilha", Bezerras.
- `bool filhoteEhDaMae({required String? vacaDoFilhote, required String nomeMae, required int brincoMae})` — rótulo esperado igual ao da gravação (`"$nome - $brinco"` se ambos; só brinco; só nome), sem diferenciar maiúsculas/espaços nas pontas; brinco ≤ 0 conta como sem brinco.
- `class PartoHistorico { final DateTime? data; final String dtTexto; final String filhoteNome; final int filhoteBrinco; final SexoFilhote? sexo; final String origem; final String? filhoteUidAnimalOffline; final String? filhoteFirestoreId; final bool recuperado; bool get temFilhote; String get titulo; }` — `titulo`: "Nome - Brinco" / nome / "Brinco N" / "Filhote não cadastrado".
- `List<PartoHistorico> montarHistorico({required List<PartoHistorico> registrados, required List<PartoHistorico> recuperados})` — remove recuperado cujo `filhoteUidAnimalOffline` ou `filhoteFirestoreId` já está num registrado; ordena data desc (sem data no fim).
- `class ResumoPartos { final int partos, bezerras, bezerros; String get texto; }` e `ResumoPartos resumirPartos(List<PartoHistorico>)`.
- `Map<int, ({int bezerras, int bezerros})> partosPorAno(List<PartoHistorico>)` — só partos com data e sexo.

- [ ] Step 1: testes — `filhoteEhDaMae('Mimosa - 12', 'Mimosa', 12)` true; `(' mimosa - 12 ', 'Mimosa', 12)` true; `('12', '', 12)` true; `('Mimosa', 'Mimosa', -1)` true; `('Mimosa - 13', 'Mimosa', 12)` false; `(null, 'Mimosa', 12)` false. `sexoDoGrupo('Novilhas')` fêmea, `('Bezerros')` macho, `('Sêmens')` null. `mostraPartos` Vacas/Novilhas/Novilha/Bezerras true, Bezerros false. `montarHistorico` com recuperado de uid já registrado → some; ordem desc; sem data no fim. `resumirPartos` de 2 fêmeas + 1 macho + 1 sem filhote → partos 4, bezerras 2, bezerros 1, texto `4 partos · 2 bezerras · 1 bezerro`; singular `1 parto · 1 bezerra · 0 bezerros`. `partosPorAno` agrupa por ano.
- [ ] Step 2: rodar → FAIL. Step 3: implementar. Step 4: `flutter test test/domain/animais/historico_partos_test.dart` → PASS. Step 5: commit `feat(partos): regras do histórico de partos`.

### Task 2: Ação "Parto" gravada no lançamento

**Files:** Modify `lib/data/objectbox/entities/acao_entity.dart` (+5 campos, from/toFirestore); regenerar ObjectBox; Create `lib/domain/animais/acao_parto.dart` (função pura); Modify `lib/features/secas/presentation/widgets/registrar_parto_widget.dart`; Test `test/domain/animais/acao_parto_test.dart`, + round-trip em teste existente da AcaoEntity se houver (senão no mesmo arquivo).

**Interfaces — Produces:**
- `AcaoEntity acaoDeParto({required String tecnicoPath, String? animalPath, String? animalUidOffline, String? propriedadePath, required String nomeMae, required String dtParto, required String origem, required DateTime agora, String? filhoteUid, String filhoteNome = '', int filhoteBrinco = 0, String? filhoteSexo})` — `acao: 'Parto'`, `dataVisita` = `dd/MM/yyyy` de `agora`, `dataDaAcao: agora`, `touroInseminacao: origem`, `uidAnimalOffline` só quando `animalPath == null` (mesma regra do aborto).
- `PartoHistorico partoDaAcao(AcaoEntity a)` (em `historico_partos.dart` não — aqui, para não acoplar domínio a entity: fica em `lib/features/prontuario/application/historico_partos_service.dart`, Task 3).

- [ ] Step 1: testes — `acaoDeParto` com filhote preenche os 5 campos + `touroInseminacao`; sem filhote deixa `filhoteUidAnimalOffline` null e brinco 0; `toFirestore` contém `dtParto`, `filhoteNome`, `filhoteBrinco`, `filhoteSexo`, `filhoteUidAnimalOffline`; `fromFirestore` lê de volta.
- [ ] Step 2: FAIL. Step 3: campos na entity + `dart run build_runner build --delete-conflicting-outputs`; função; no widget, guardar a origem (`widget.nomeTourtoUltimaInseminacao`) e o uid devolvido por `criarAnimalOffline`, e gravar a ação (via `AcaoRepository().add`) nos dois caminhos (com e sem filhote).
- [ ] Step 4: `flutter test test/domain/animais/ test/entities/` → PASS; `dart analyze` do widget sem issues novas. Step 5: commit `feat(partos): lançamento de parto grava a ação Parto com o filhote`.

### Task 3: Serviço + widgets da seção Partos

**Files:** Create `lib/features/prontuario/application/historico_partos_service.dart`, `lib/features/prontuario/presentation/widgets/partos/card_parto.dart`, `.../partos/resumo_partos_card.dart`, `.../partos/grafico_partos.dart`; Test `test/features/prontuario/partos_widgets_test.dart`, `test/features/prontuario/historico_partos_service_test.dart` (funções puras de conversão).

**Interfaces — Produces:**
- `PartoHistorico partoDaAcao(AcaoEntity a)` e `PartoHistorico partoDoFilhote(AnimalEntity f)` (recuperado: true; data `dtNascimento`, origem `touro`).
- `Stream<List<PartoHistorico>> watchHistoricoPartos({required AnimalEntity mae})` — combina `AcaoRepository` (acao 'Parto' do animal) + filhotes da mesma propriedade (`uidTecnicoPropriedadePath` igual, não excluídos) filtrados por `filhoteEhDaMae`; `montarHistorico`.
- `CardParto(parto, {VoidCallback? aoAbrirFilhote})`, `ResumoPartosCard(resumo)`, `GraficoPartos(porAno)` (fl_chart `BarChart` empilhado).

- [ ] Step 1: testes — `CardParto` mostra título grande, selo `Fêmea`, `Data do parto` + data, `Sêmen / Touro` + origem; recuperado mostra a linha; sem filhote mostra `Filhote não cadastrado` e sem selo; toque chama callback só se temFilhote. `ResumoPartosCard` mostra o texto. `GraficoPartos` com dados renderiza `BarChart`; vazio não renderiza. `partoDoFilhote` de bezerra com `touro: 'Faísca'` → fêmea, origem Faísca, recuperado.
- [ ] Step 2: FAIL. Step 3: implementar. Step 4: `flutter test test/features/prontuario/` → PASS. Step 5: commit `feat(partos): cards, resumo e gráfico do histórico de partos`.

### Task 4: Prontuário + página "Ver mais" + simulador

**Files:** Modify `lib/features/prontuario/presentation/pages/prontuario_animal_page.dart` (seção "Partos" só se `mostraPartos`); Create `lib/features/prontuario/presentation/pages/pron_partos_page.dart` (rota no padrão das outras `pron_*`); Modify `lib/app/router/nav.dart`; doc curta `docs/historico-partos.md`.

- [ ] Step 1: ligar seção (resumo + 3 cards + vazio) e página (resumo + todos + gráfico); toque no filhote abre o prontuário dele (mesma navegação usada pelas listas de animais).
- [ ] Step 2: `flutter test` inteiro → PASS; `dart analyze` dos arquivos tocados sem issues novas.
- [ ] Step 3: iPhone 17 Pro, teste100: lançar parto numa vaca com bezerra cadastrada; prontuário da vaca mostra o card; uma vaca com filhotes antigos mostra recuperados; "Ver mais" com gráfico; bezerro (macho) não tem a seção.
- [ ] Step 4: commit `feat(partos): seção Partos no prontuário com histórico e gráfico`.
