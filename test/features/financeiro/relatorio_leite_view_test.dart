import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tecmuu/data/objectbox/entities/index.dart';
import 'package:tecmuu/domain/financeiro/relatorio_leite.dart';
import 'package:tecmuu/domain/financeiro/relatorio_vendas.dart';
import 'package:tecmuu/domain/financeiro/vendas_por_mes.dart';
import 'package:tecmuu/features/financeiro/presentation/widgets/relatorio_leite_view.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt'));

  List<LinhaLeite>? geradas;
  PeriodoVendas? periodoGerado;
  FinanceiroEntity? aberto;
  var novos = 0;

  FinanceiroEntity relatorio(String dt,
          {int litros = 6000,
          int porDia = 200,
          String? preco = '2.5',
          String? recebido = 'R\$ 15.000,00',
          String? liquido = 'R\$ 13.500,00',
          String? custo = 'R\$ 0,25',
          bool excluido = false}) =>
      FinanceiroEntity(
        firestoreId: dt,
        dtRelatorio: dt,
        vacasLactacao: 30,
        litrosLeiteMes: litros,
        litrosLeitePorDia: porDia,
        precoRecebidoPorLitro: preco,
        despesasNoMes: '1500.0',
        totalRecebidoMes: recebido,
        faturamentoLiquido: liquido,
        custoLitroLeite: custo,
        isDeleted: excluido,
      );

  Future<void> pump(WidgetTester tester, List<FinanceiroEntity> lista) async {
    geradas = null;
    periodoGerado = null;
    aberto = null;
    novos = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RelatorioLeiteView(
          propriedadePath: 'tecnico/t/propriedades/p',
          relatorios: Stream.value(lista),
          hoje: () => DateTime(2026, 12, 1),
          aoAbrir: (r) => aberto = r,
          aoNovo: () => novos++,
          aoGerarPdf: (l, p) async {
            geradas = l;
            periodoGerado = p;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final base = [relatorio('17/11/2026'), relatorio('10/10/2025')];

  testWidgets('abre em "Este ano" com o resumo da produção', (tester) async {
    await pump(tester, base);

    expect(find.text('01/01/2026 a 31/12/2026'), findsOneWidget);
    expect(find.text('17/11/2026'), findsOneWidget);
    expect(find.text('10/10/2025'), findsNothing);
    expect(find.text('Litros no período'), findsOneWidget);
    expect(find.text('6.000 L'), findsOneWidget);
    expect(find.text('Média L/dia'), findsOneWidget);
    expect(find.text('200 L'), findsOneWidget);
    expect(find.text('Preço médio/L'), findsOneWidget);
    expect(find.text(formatarReais(2.5)), findsOneWidget);
    expect(find.text('Custo médio/L'), findsOneWidget);
  });

  testWidgets('"Tudo" mostra os dois relatórios', (tester) async {
    await pump(tester, base);
    await tester.tap(find.text('Tudo'));
    await tester.pumpAndSettle();
    expect(find.text('Todas as vendas'), findsNothing);
    expect(find.text('12.000 L'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('10/10/2025'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('10/10/2025'), findsOneWidget);
  });

  testWidgets('relatório excluído não entra', (tester) async {
    await pump(tester, [
      relatorio('17/11/2026'),
      relatorio('17/10/2026', litros: 999, excluido: true),
    ]);
    expect(find.text('6.000 L'), findsOneWidget);
    expect(find.text('17/10/2026'), findsNothing);
  });

  testWidgets('período sem relatórios: vazio do período e PDF desabilitado',
      (tester) async {
    await pump(tester, [relatorio('10/10/2025')]);
    expect(find.text('Nenhum relatório neste período'), findsOneWidget);
    await tester.tap(find.text('Gerar PDF'));
    await tester.pumpAndSettle();
    expect(geradas, isNull);
  });

  testWidgets('"Gerar PDF" leva as linhas e o período da tela',
      (tester) async {
    await pump(tester, base);
    await tester.tap(find.text('Gerar PDF'));
    await tester.pumpAndSettle();
    expect(geradas!.length, 1);
    expect(geradas!.first.recebido, 15000);
    expect(periodoGerado!.descricao, '01/01/2026 a 31/12/2026');
  });

  testWidgets('"Novo relatório" e toque no card', (tester) async {
    await pump(tester, base);
    await tester.tap(find.text('Novo relatório'));
    await tester.tap(find.text('17/11/2026'));
    await tester.pumpAndSettle();
    expect(novos, 1);
    expect(aberto?.dtRelatorio, '17/11/2026');
  });

  testWidgets('médias sem valor mostram "—"', (tester) async {
    await pump(tester, [relatorio('17/11/2026', preco: '', custo: null)]);
    // Preço médio/L e Custo médio/L no resumo + Custo/L do próprio card.
    expect(find.text('—'), findsNWidgets(3));
  });
}
