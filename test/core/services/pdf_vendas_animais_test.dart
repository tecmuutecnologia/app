import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tecmuu/core/services/pdf_vendas_animais.dart';
import 'package:tecmuu/domain/financeiro/relatorio_vendas.dart';
import 'package:tecmuu/domain/financeiro/vendas_por_mes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecursosPdf recursos;

  setUpAll(() async {
    await initializeDateFormatting('pt');
    recursos = await carregarRecursosPdf();
  });

  VendaResumo venda(int i, {DateTime? data, String? nome, int? brinco}) =>
      VendaResumo(
        id: '$i',
        titulo: nome ?? 'Animal $i',
        data: data ?? DateTime(2026, 1 + i % 12, 1 + i % 28),
        dtTexto: '',
        valor: 1000.0 + i,
        nome: nome ?? 'Animal $i',
        brinco: brinco ?? i,
        categoria: i.isEven ? 'Vacas' : 'Novilhas',
      );

  final ano = PeriodoVendas(DateTime(2026, 1, 1), DateTime(2026, 12, 31));
  const cabecalho = CabecalhoRelatorio(
    propriedade: 'teste100',
    enderecoPropriedade: 'Rua A - Frederico Westphalen',
    tecnico: 'Lucas',
    telefoneTecnico: '55 99999-0000',
  );

  Future<List<int>> gerar(List<VendaResumo> vendas) => montarPdfVendasAnimais(
        vendas: vendas,
        periodo: ano,
        cabecalho: cabecalho,
        recursos: recursos,
        geradoEm: DateTime(2026, 12, 1, 21, 40),
      );

  int paginas(List<int> bytes) =>
      RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;

  test('gera um PDF com duas vendas', () async {
    final bytes = await gerar([venda(1), venda(2)]);
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('sem vendas também gera', () async {
    final bytes = await gerar(const []);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('120 vendas paginam', () async {
    final bytes = await gerar([for (var i = 0; i < 120; i++) venda(i)]);
    expect(paginas(bytes), greaterThanOrEqualTo(2));
  });

  test('venda sem data, sem nome e sem brinco não derruba', () async {
    const v =
        VendaResumo(id: 'x', titulo: '', data: null, dtTexto: '', valor: 10);
    final bytes = await gerar([v, venda(1)]);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('nome do arquivo', () {
    expect(nomeArquivoVendas('Fazenda São João', ano),
        'vendas-animais_fazenda-sao-joao_2026-01-01_a_2026-12-31.pdf');
    expect(nomeArquivoVendas('teste100', const PeriodoVendas.tudo()),
        endsWith('_todas.pdf'));
  });
}
