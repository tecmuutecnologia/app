/// PDF do "Relatório de Vendas de Animais".
///
/// A montagem (`montarPdfVendasAnimais`) devolve só os bytes, sem tocar em
/// arquivo nem plataforma — assim dá para testar. Cabeçalho, rodapé,
/// identificação, cartões e a abertura do arquivo vêm de `pdf_comum.dart`.
/// Desenho: docs/superpowers/specs/2026-12-01-relatorio-vendas-animais-design.md
library;

import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '/domain/financeiro/relatorio_vendas.dart';
import '/domain/financeiro/vendas_por_mes.dart';
import 'pdf_comum.dart';

export 'pdf_comum.dart'
    show CabecalhoRelatorio, RecursosPdf, carregarRecursosPdf;

final _data = DateFormat('dd/MM/yyyy');

Future<Uint8List> montarPdfVendasAnimais({
  required List<VendaResumo> vendas,
  required PeriodoVendas periodo,
  required CabecalhoRelatorio cabecalho,
  required RecursosPdf recursos,
  required DateTime geradoEm,
}) async {
  // Extrato: cronológico crescente; sem data no fim.
  final ordenadas = [...vendas]..sort((a, b) {
      if (a.data == null) return b.data == null ? 0 : 1;
      if (b.data == null) return -1;
      return a.data!.compareTo(b.data!);
    });
  final resumo = resumirVendas(ordenadas);
  final logo = pw.MemoryImage(recursos.logo);
  const titulo = 'Relatório de Vendas de Animais';

  final doc = documentoPdf(titulo, recursos);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
    maxPages: 200,
    header: (ctx) => cabecalhoPaginaPdf(logo, titulo, periodo),
    footer: (ctx) => rodapePdf(ctx, geradoEm),
    build: (ctx) => [
      identificacaoPdf(cabecalho),
      pw.SizedBox(height: 14),
      cartoesPdf([
        ('Animais vendidos', '${resumo.quantidade}', false),
        ('Total', formatarReais(resumo.total), true),
        ('Média por animal', formatarReais(resumo.media), false),
      ]),
      pw.SizedBox(height: 16),
      if (ordenadas.isEmpty)
        semDadosPdf('Nenhuma venda neste período.')
      else ...[
        _tabela(ordenadas),
        linhaTotalPdf(
            'TOTAL (${resumo.quantidade} '
            '${resumo.quantidade == 1 ? 'animal' : 'animais'})',
            formatarReais(resumo.total)),
        if (resumo.porCategoria.length >= 2) ...[
          pw.SizedBox(height: 14),
          _porCategoria(resumo),
        ],
      ],
    ],
  ));

  return doc.save();
}

pw.Widget _tabela(List<VendaResumo> vendas) {
  String animal(VendaResumo v) {
    final nome = v.nome.trim().isEmpty ? v.titulo : v.nome;
    return nome.trim().isEmpty ? 'Animal sem nome' : nome;
  }

  const alinhamentos = {
    0: pw.Alignment.centerLeft,
    1: pw.Alignment.centerLeft,
    2: pw.Alignment.center,
    3: pw.Alignment.centerLeft,
    4: pw.Alignment.centerRight,
  };
  return pw.TableHelper.fromTextArray(
    headers: ['Data', 'Animal', 'Brinco', 'Categoria', 'Valor'],
    data: [
      for (final v in vendas)
        [
          v.data == null ? '—' : _data.format(v.data!),
          animal(v),
          v.brinco > 0 ? '${v.brinco}' : '—',
          v.categoria.trim().isEmpty ? kSemCategoria : v.categoria,
          formatarReais(v.valor),
        ],
    ],
    border: null,
    headerDecoration: const pw.BoxDecoration(color: kPdfLaranja),
    headerStyle: pw.TextStyle(
        fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
    cellStyle: const pw.TextStyle(fontSize: 9, color: kPdfEscuro),
    oddRowDecoration: const pw.BoxDecoration(color: kPdfZebra),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    columnWidths: {
      0: const pw.FixedColumnWidth(62),
      1: const pw.FlexColumnWidth(3),
      2: const pw.FixedColumnWidth(54),
      3: const pw.FlexColumnWidth(2),
      4: const pw.FixedColumnWidth(80),
    },
    cellAlignments: alinhamentos,
    headerAlignments: alinhamentos,
  );
}

pw.Widget _porCategoria(ResumoVendas r) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text('POR CATEGORIA',
            style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: kPdfLaranja,
                letterSpacing: 0.8)),
        pw.SizedBox(height: 4),
        pw.Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final e in r.porCategoria.entries)
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: const pw.BoxDecoration(
                  color: kPdfZebra,
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Text(
                    '${e.key}: ${e.value.quantidade} · '
                    '${formatarReais(e.value.total)}',
                    style: const pw.TextStyle(fontSize: 9, color: kPdfEscuro)),
              ),
          ],
        ),
      ],
    );

/// `vendas-animais_<propriedade>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf`.
String nomeArquivoVendas(String propriedade, PeriodoVendas periodo) =>
    nomeArquivoPdf('vendas-animais', propriedade, periodo);

/// Mantido para a página do Financeiro; o trabalho é de `abrirPdf`.
Future<void> abrirPdfVendasAnimais(Uint8List bytes, String nomeArquivo) =>
    abrirPdf(bytes, nomeArquivo);
