import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/data/objectbox/entities/acao_entity.dart';
import 'package:tecmuu/data/objectbox/entities/animal_entity.dart';
import 'package:tecmuu/domain/animais/historico_partos.dart';
import 'package:tecmuu/features/prontuario/application/historico_partos_service.dart';
import 'package:tecmuu/features/prontuario/presentation/widgets/partos/card_parto.dart';
import 'package:tecmuu/features/prontuario/presentation/widgets/partos/grafico_partos.dart';
import 'package:tecmuu/features/prontuario/presentation/widgets/partos/resumo_partos_card.dart';

PartoHistorico parto({
  String nome = 'Mimosa',
  int brinco = 2310,
  SexoFilhote? sexo = SexoFilhote.femea,
  String origem = 'Holstein X',
  String? uid = 'uid-1',
  bool recuperado = false,
}) =>
    PartoHistorico(
      data: DateTime(2026, 12, 1),
      dtTexto: '01/12/2026',
      filhoteNome: nome,
      filhoteBrinco: brinco,
      sexo: sexo,
      origem: origem,
      filhoteUidAnimalOffline: uid,
      recuperado: recuperado,
    );

Future<void> pump(WidgetTester tester, Widget w) => tester.pumpWidget(
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));

void main() {
  group('CardParto', () {
    testWidgets('título grande, selo, data e origem', (tester) async {
      await pump(tester, CardParto(parto: parto()));
      expect(find.text('Mimosa - 2310'), findsOneWidget);
      expect(find.text('Fêmea'), findsOneWidget);
      expect(find.text('Data do parto'), findsOneWidget);
      expect(find.text('01/12/2026'), findsOneWidget);
      expect(find.text('Sêmen / Touro'), findsOneWidget);
      expect(find.text('Holstein X'), findsOneWidget);
      expect(find.text('recuperado do cadastro do filhote'), findsNothing);
    });

    testWidgets('macho e recuperado', (tester) async {
      await pump(tester,
          CardParto(parto: parto(sexo: SexoFilhote.macho, recuperado: true)));
      expect(find.text('Macho'), findsOneWidget);
      expect(find.text('recuperado do cadastro do filhote'), findsOneWidget);
    });

    testWidgets('sem filhote: título próprio, sem selo e sem toque',
        (tester) async {
      var tocou = false;
      await pump(
          tester,
          CardParto(
            parto: parto(nome: '', brinco: 0, sexo: null, uid: null),
            aoAbrirFilhote: () => tocou = true,
          ));
      expect(find.text('Filhote não cadastrado'), findsOneWidget);
      expect(find.text('Fêmea'), findsNothing);
      await tester.tap(find.text('Filhote não cadastrado'));
      expect(tocou, isFalse);
    });

    testWidgets('com filhote: toque abre o filhote', (tester) async {
      var tocou = false;
      await pump(tester,
          CardParto(parto: parto(), aoAbrirFilhote: () => tocou = true));
      await tester.tap(find.text('Mimosa - 2310'));
      expect(tocou, isTrue);
    });

    testWidgets('origem vazia mostra "—"', (tester) async {
      await pump(tester, CardParto(parto: parto(origem: '')));
      expect(find.text('—'), findsOneWidget);
    });
  });

  testWidgets('ResumoPartosCard mostra o texto do resumo', (tester) async {
    await pump(
        tester,
        const ResumoPartosCard(
            resumo: ResumoPartos(partos: 4, bezerras: 3, bezerros: 1)));
    expect(find.text('4 partos · 3 bezerras · 1 bezerro'), findsOneWidget);
  });

  testWidgets('GraficoPartos desenha barras; vazio não desenha',
      (tester) async {
    await pump(
        tester,
        const GraficoPartos(porAno: {
          2025: (bezerras: 1, bezerros: 2),
          2026: (bezerras: 2, bezerros: 0),
        }));
    expect(find.byType(BarChart), findsOneWidget);

    await pump(tester, const GraficoPartos(porAno: {}));
    expect(find.byType(BarChart), findsNothing);
  });

  group('conversões', () {
    test('partoDaAcao', () {
      final p = partoDaAcao(AcaoEntity(
        acao: 'Parto',
        dtParto: '01/12/2026',
        touroInseminacao: 'Holstein X',
        filhoteUidAnimalOffline: 'uid-b',
        filhoteNome: 'Estrela',
        filhoteBrinco: 7,
        filhoteSexo: 'Bezerros',
      ));
      expect(p.data, DateTime(2026, 12, 1));
      expect(p.titulo, 'Estrela - 7');
      expect(p.sexo, SexoFilhote.macho);
      expect(p.origem, 'Holstein X');
      expect(p.recuperado, isFalse);
    });

    test('partoDoFilhote', () {
      final p = partoDoFilhote(AnimalEntity(
        nomeAnimal: 'Estrela',
        brincoAnimal: 1755,
        grupoAnimal: 'Novilhas',
        dtNascimento: '20/10/2024',
        touro: 'Faísca',
        uidAnimalOffline: 'uid-e',
      ));
      expect(p.sexo, SexoFilhote.femea);
      expect(p.origem, 'Faísca');
      expect(p.data, DateTime(2024, 10, 20));
      expect(p.recuperado, isTrue);
      expect(p.filhoteUidAnimalOffline, 'uid-e');
    });
  });

  group('historicoDe (outro aparelho: filhote sem uidAnimalOffline)', () {
    final mae = AnimalEntity(
        nomeAnimal: 'Star',
        brincoAnimal: -1,
        grupoAnimal: 'Vacas',
        uidTecnicoPropriedadePath: 'tecnico/t/propriedades/p');
    final acao = AcaoEntity(
      acao: 'Parto',
      dtParto: '01/12/2026',
      touroInseminacao: 'Captain',
      filhoteUidAnimalOffline: 'uid-so-no-aparelho-1',
      filhoteNome: 'Estrelinha',
      filhoteBrinco: 2310,
      filhoteSexo: 'Bezerras',
    );
    // Baixado do Firestore: sem uidAnimalOffline, com firestoreId.
    final filhoteBaixado = AnimalEntity(
      firestoreId: 'F1',
      nomeAnimal: 'Estrelinha',
      brincoAnimal: 2310,
      grupoAnimal: 'Bezerras',
      dtNascimento: '01/12/2026',
      vaca: 'Star - -1',
      touro: 'Captain',
      uidTecnicoPropriedadePath: 'tecnico/t/propriedades/p',
    );

    test('não aparece em dobro e a ação ganha o firestoreId do filhote', () {
      final h = historicoDe(mae: mae, acoes: [acao], animais: [filhoteBaixado]);
      expect(h.length, 1);
      expect(h.single.recuperado, isFalse);
      expect(h.single.filhoteFirestoreId, 'F1');
    });

    test('filhote de outra data não é confundido', () {
      final outro = AnimalEntity(
        firestoreId: 'F2',
        nomeAnimal: 'Estrelinha',
        brincoAnimal: 2310,
        grupoAnimal: 'Bezerras',
        dtNascimento: '01/12/2025',
        vaca: 'Star - -1',
        uidTecnicoPropriedadePath: 'tecnico/t/propriedades/p',
      );
      final h = historicoDe(mae: mae, acoes: [acao], animais: [outro]);
      expect(h.length, 2);
      expect(h.where((p) => p.recuperado).single.filhoteFirestoreId, 'F2');
    });
  });
}
