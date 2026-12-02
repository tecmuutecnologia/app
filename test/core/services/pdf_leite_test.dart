import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tecmuu/core/services/pdf_comum.dart';
import 'package:tecmuu/core/services/pdf_leite.dart';
import 'package:tecmuu/domain/financeiro/relatorio_leite.dart';
import 'package:tecmuu/domain/financeiro/relatorio_vendas.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecursosPdf recursos;

  setUpAll(() async {
    await initializeDateFormatting('pt');
    recursos = await carregarRecursosPdf();
  });

  LinhaLeite linha(int i) => LinhaLeite(
        id: '$i',
        data: DateTime(2020 + i ~/ 12, 1 + i % 12, 17),
        dtTexto: '',
        vacasLactacao: 30,
        litrosMes: 6000,
        litrosDia: 200,
        precoLitro: 2.5,
        recebido: 15000,
        despesas: 1500,
        liquido: 13500,
        custoLitro: 0.25,
      );

  final ano = PeriodoVendas(DateTime(2026, 1, 1), DateTime(2026, 12, 31));

  Future<List<int>> gerar(List<LinhaLeite> linhas) => montarPdfLeite(
        linhas: linhas,
        periodo: ano,
        cabecalho: const CabecalhoRelatorio(propriedade: 'teste100'),
        recursos: recursos,
        geradoEm: DateTime(2026, 12, 1, 22),
      );

  String texto(List<int> b) => latin1.decode(b);

  test('gera um PDF com dois relatórios, em paisagem', () async {
    final b = await gerar([linha(1), linha(2)]);
    expect(String.fromCharCodes(b.take(4)), '%PDF');
    expect(texto(b), contains('MediaBox[0 0 841.88'));
  });

  test('sem relatórios também gera', () async {
    final b = await gerar(const []);
    expect(String.fromCharCodes(b.take(4)), '%PDF');
  });

  test('60 relatórios paginam', () async {
    final b = await gerar([for (var i = 0; i < 60; i++) linha(i)]);
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(texto(b)).length,
        greaterThanOrEqualTo(2));
  });

  test('relatório sem valores não derruba', () async {
    const vazio = LinhaLeite(
        id: 'x',
        data: null,
        dtTexto: '',
        vacasLactacao: 0,
        litrosMes: 0,
        litrosDia: 0);
    final b = await gerar([vazio, linha(1)]);
    expect(String.fromCharCodes(b.take(4)), '%PDF');
  });

  test('nome do arquivo', () {
    expect(nomeArquivoLeite('Fazenda São João', ano),
        'producao-leite_fazenda-sao-joao_2026-01-01_a_2026-12-31.pdf');
    expect(nomeArquivoLeite('teste100', const PeriodoVendas.tudo()),
        endsWith('_todas.pdf'));
  });
}
