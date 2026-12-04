import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/features/sincronizacao/presentation/widgets/botao_sincronizar_tudo.dart';

void main() {
  late int chamadas;

  Future<void> pump(WidgetTester tester,
      {bool online = true, Future<void> Function()? sincronizar}) async {
    chamadas = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BotaoSincronizarTudo(
          estaOnline: () => online,
          sincronizar: sincronizar ??
              () async {
                chamadas++;
              },
        ),
      ),
    ));
  }

  testWidgets('confirma e sincroniza', (tester) async {
    await pump(tester);
    expect(find.widgetWithText(OutlinedButton, 'Sincronizar'), findsOneWidget);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.text('Sincronizar tudo de novo?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Sincronizar'));
    await tester.pumpAndSettle();
    expect(chamadas, 1);
    expect(find.text('Dados sincronizados com sucesso.'), findsOneWidget);
  });

  testWidgets('cancelar não sincroniza', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(chamadas, 0);
  });

  testWidgets('sem internet avisa e não sincroniza', (tester) async {
    await pump(tester, online: false);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(chamadas, 0);
    expect(find.textContaining('Sem internet'), findsOneWidget);
  });

  testWidgets('falha avisa o usuário', (tester) async {
    await pump(tester, sincronizar: () async => throw Exception('x'));
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sincronizar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Não foi possível sincronizar'), findsOneWidget);
  });
}
