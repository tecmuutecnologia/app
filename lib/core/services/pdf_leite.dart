/// PDF do "Relatório de Produção Leiteira" — A4 paisagem (nove colunas).
/// Mesmo cabeçalho/rodapé do PDF de vendas (`pdf_comum.dart`).
/// Desenho: docs/superpowers/specs/2026-12-01-relatorio-leite-periodo-pdf-design.md
library;

import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '/domain/financeiro/relatorio_leite.dart';
import '/domain/financeiro/relatorio_vendas.dart';
import '/domain/financeiro/vendas_por_mes.dart' show formatarReais;
import 'pdf_comum.dart';

final _data = DateFormat('dd/MM/yyyy');
final _milhar = NumberFormat.decimalPattern('pt_BR');

String litrosTexto(num litros) => '${_milhar.format(litros)} L';

/// Valor em reais ou "—" quando o relatório não tem o dado.
String reaisOuTraco(double? v) => v == null ? '—' : formatarReais(v);

Future<Uint8List> montarPdfLeite({
  required List<LinhaLeite> linhas,
  required PeriodoVendas periodo,
  required CabecalhoRelatorio cabecalho,
  required RecursosPdf recursos,
  required DateTime geradoEm,
}) async {
  final ordenadas = [...linhas]..sort((a, b) {
      if (a.data == null) return b.data == null ? 0 : 1;
      if (b.data == null) return -1;
      return a.data!.compareTo(b.data!);
    });
  final r = resumirLeite(ordenadas);
  final logo = pw.MemoryImage(recursos.logo);
  const titulo = 'Relatório de Produção Leiteira';

  final doc = documentoPdf(titulo, recursos);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.fromLTRB(32, 24, 32, 24),
    maxPages: 200,
    header: (ctx) => cabecalhoPaginaPdf(logo, titulo, periodo),
    footer: (ctx) => rodapePdf(ctx, geradoEm),
    build: (ctx) => [
      identificacaoPdf(cabecalho),
      pw.SizedBox(height: 10),
      cartoesPdf([
        ('Litros no período', litrosTexto(r.litros), false),
        ('Recebido', formatarReais(r.recebido), false),
        ('Líquido', formatarReais(r.liquido), true),
        (
          'Média L/dia',
          r.mediaLitrosDia == null
              ? '—'
              : litrosTexto(r.mediaLitrosDia!.round()),
          false
        ),
        ('Preço médio/L', reaisOuTraco(r.precoMedio), false),
        ('Custo médio/L', reaisOuTraco(r.custoMedio), false),
      ]),
      pw.SizedBox(height: 10),
      if (ordenadas.isEmpty)
        semDadosPdf('Nenhum relatório neste período.')
      else ...[
        _tabela(ordenadas, r),
      ],
    ],
  ));
  return doc.save();
}

pw.Widget _tabela(List<LinhaLeite> linhas, ResumoLeite r) {
  const alinhamentos = {
    0: pw.Alignment.centerLeft,
    1: pw.Alignment.center,
    2: pw.Alignment.centerRight,
    3: pw.Alignment.centerRight,
    4: pw.Alignment.centerRight,
    5: pw.Alignment.centerRight,
    6: pw.Alignment.centerRight,
    7: pw.Alignment.centerRight,
    8: pw.Alignment.centerRight,
  };
  final negrito = pw.TextStyle(
      fontSize: 9, fontWeight: pw.FontWeight.bold, color: kPdfEscuro);
  return pw.TableHelper.fromTextArray(
    headers: const [
      'Data',
      'Vacas em lactação',
      'Litros no mês',
      'L/dia',
      'Preço/L',
      'Recebido',
      'Despesas',
      'Líquido',
      'Custo/L',
    ],
    data: [
      for (final l in linhas)
        [
          l.data == null ? '—' : _data.format(l.data!),
          l.vacasLactacao > 0 ? '${l.vacasLactacao}' : '—',
          l.litrosMes > 0 ? litrosTexto(l.litrosMes) : '—',
          l.litrosDia > 0 ? litrosTexto(l.litrosDia) : '—',
          reaisOuTraco(l.precoLitro),
          reaisOuTraco(l.recebido),
          reaisOuTraco(l.despesas),
          reaisOuTraco(l.liquido),
          reaisOuTraco(l.custoLitro),
        ],
      // Linha de TOTAL: somas; "—" nas colunas de média.
      [
        'TOTAL',
        '${linhas.length} ${linhas.length == 1 ? 'mês' : 'meses'}',
        litrosTexto(r.litros),
        '—',
        '—',
        formatarReais(r.recebido),
        formatarReais(r.despesas),
        formatarReais(r.liquido),
        '—',
      ],
    ],
    border: null,
    headerDecoration: const pw.BoxDecoration(color: kPdfLaranja),
    headerStyle: pw.TextStyle(
        fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
    cellStyle: const pw.TextStyle(fontSize: 9, color: kPdfEscuro),
    oddRowDecoration: const pw.BoxDecoration(color: kPdfZebra),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
    cellAlignments: alinhamentos,
    headerAlignments: alinhamentos,
    columnWidths: {
      0: const pw.FixedColumnWidth(64),
      1: const pw.FixedColumnWidth(62),
    },
    // rowNum conta o cabeçalho: a linha de TOTAL é a última (linhas + 1).
    cellDecoration: (coluna, valor, linha) => linha == linhas.length + 1
        ? const pw.BoxDecoration(
            color: kPdfLaranjaClaro,
            border:
                pw.Border(top: pw.BorderSide(color: kPdfLaranja, width: 1.5)))
        : const pw.BoxDecoration(),
    textStyleBuilder: (coluna, valor, linha) =>
        linha == linhas.length + 1 ? negrito : null,
  );
}

/// `producao-leite_<propriedade>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf`.
String nomeArquivoLeite(String propriedade, PeriodoVendas periodo) =>
    nomeArquivoPdf('producao-leite', propriedade, periodo);
