import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tecmuu/data/objectbox/entities/index.dart';
import 'package:tecmuu/domain/financeiro/relatorio_vendas.dart';
import 'package:tecmuu/domain/financeiro/vendas_por_mes.dart';
import 'package:tecmuu/features/financeiro/presentation/widgets/relatorio_vendas_animais_view.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt'));

  List<VendaResumo>? geradas;
  PeriodoVendas? periodoGerado;

  Future<void> pump(WidgetTester tester, List<VendaAnimalEntity> vendas) async {
    geradas = null;
    periodoGerado = null;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RelatorioVendasAnimaisView(
          propriedadePath: 'tecnico/t/propriedades/p',
          vendas: Stream.value(vendas),
          aoAbrir: () {},
          hoje: () => DateTime(2026, 12, 1),
          aoGerarPdf: (v, p) async {
            geradas = v;
            periodoGerado = p;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  VendaAnimalEntity venda(String nome, String dt, double valor,
          {int brinco = 0, String grupo = 'Vacas', bool excluida = false}) =>
      VendaAnimalEntity(
          firestoreId: '$nome$dt',
          nomeAnimal: nome,
          brincoAnimal: brinco,
          grupoAnimal: grupo,
          dtVenda: dt,
          valorVenda: valor,
          isDeleted: excluida);

  final base = [
    venda('1854', '01/12/2026', 3500, brinco: 1854, grupo: 'Novilhas'),
    venda('Darth', '23/11/2026', 3500),
    venda('Antiga', '10/10/2025', 999),
  ];

  testWidgets('abre em "Este ano" com resumo do período', (tester) async {
    await pump(tester, base);

    expect(find.text('01/01/2026 a 31/12/2026'), findsOneWidget);
    expect(find.text('1854'), findsOneWidget);
    expect(find.text('Darth'), findsOneWidget);
    expect(find.text('Antiga'), findsNothing);
    expect(find.text('2'), findsOneWidget);
    expect(find.text(formatarReais(7000)), findsOneWidget);
    // O brinco já é o título: não se repete no subtítulo.
    expect(find.text('Novilhas'), findsOneWidget);
    expect(find.text('Novilhas · Brinco 1854'), findsNothing);
  });

  testWidgets('"Este mês" mostra só dezembro', (tester) async {
    await pump(tester, base);
    await tester.tap(find.text('Este mês'));
    await tester.pumpAndSettle();

    expect(find.text('Darth'), findsNothing);
    expect(find.text('1854'), findsOneWidget);
    expect(find.text('01/12/2026 a 31/12/2026'), findsOneWidget);
  });

  testWidgets('"Tudo" inclui venda antiga e sem data', (tester) async {
    await pump(tester, [...base, venda('Sumida', '', 10)]);
    await tester.tap(find.text('Tudo'));
    await tester.pumpAndSettle();

    expect(find.text('Todas as vendas'), findsOneWidget);
    expect(find.text('Antiga'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Sumida'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Sem data'), findsOneWidget);
  });

  testWidgets('venda desfeita não aparece', (tester) async {
    await pump(tester, [
      ...base,
      venda('Fantasma', '05/11/2026', 99, excluida: true),
    ]);
    expect(find.text('Fantasma'), findsNothing);
  });

  testWidgets('sem vendas: vazio geral', (tester) async {
    await pump(tester, []);
    expect(find.text('Nenhuma venda registrada'), findsOneWidget);
  });

  testWidgets('sem vendas no período: vazio do período e PDF desabilitado',
      (tester) async {
    await pump(tester, [venda('Antiga', '10/10/2025', 999)]);
    expect(find.text('Nenhuma venda neste período'), findsOneWidget);

    await tester.tap(find.text('Gerar PDF'));
    await tester.pumpAndSettle();
    expect(geradas, isNull);
  });

  testWidgets('"Gerar PDF" leva as vendas e o período da tela', (tester) async {
    await pump(tester, base);
    await tester.tap(find.text('Gerar PDF'));
    await tester.pumpAndSettle();

    expect(geradas!.map((v) => v.nome), unorderedEquals(['1854', 'Darth']));
    expect(geradas!.first.categoria, isNotEmpty);
    expect(periodoGerado!.descricao, '01/01/2026 a 31/12/2026');
  });

  testWidgets('sem nome: título "Brinco N" sem repetir no subtítulo',
      (tester) async {
    await pump(tester,
        [venda('', '05/11/2026', 50, brinco: 1854, grupo: 'Novilhas')]);
    expect(find.text('Brinco 1854'), findsOneWidget);
    expect(find.text('Novilhas'), findsOneWidget);
  });

  testWidgets('com nome: brinco vai no subtítulo', (tester) async {
    await pump(tester, [venda('Mimosa', '05/11/2026', 50, brinco: 212)]);
    expect(find.text('Vacas · Brinco 212'), findsOneWidget);
  });

  testWidgets('sem nome e sem brinco vira "Animal sem nome"', (tester) async {
    await pump(tester, [venda('', '05/11/2026', 50)]);
    expect(find.text('Animal sem nome'), findsOneWidget);
  });
}
