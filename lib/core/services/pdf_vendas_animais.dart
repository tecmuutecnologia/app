/// PDF do "Relatório de Vendas de Animais".
///
/// A montagem (`montarPdfVendasAnimais`) devolve só os bytes, sem tocar em
/// arquivo nem plataforma — assim dá para testar. Gravar e abrir fica em
/// `abrirPdfVendasAnimais`, no mesmo caminho dos outros PDFs do app.
/// Desenho: docs/superpowers/specs/2026-12-01-relatorio-vendas-animais-design.md
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '/domain/financeiro/relatorio_vendas.dart';
import '/domain/financeiro/vendas_por_mes.dart';

/// Quem é a propriedade e quem é o técnico (campo vazio não aparece).
class CabecalhoRelatorio {
  const CabecalhoRelatorio({
    this.propriedade = '',
    this.enderecoPropriedade = '',
    this.tecnico = '',
    this.empresaTecnico = '',
    this.telefoneTecnico = '',
    this.emailTecnico = '',
  });

  final String propriedade;
  final String enderecoPropriedade;
  final String tecnico;
  final String empresaTecnico;
  final String telefoneTecnico;
  final String emailTecnico;
}

/// Logo e fontes, dos assets (funciona offline). Roboto em vez da Helvetica
/// padrão do pacote para os acentos, "·" e "–" saírem certos.
class RecursosPdf {
  const RecursosPdf(
      {required this.logo, required this.regular, required this.negrito});

  final Uint8List logo;
  final pw.Font regular;
  final pw.Font negrito;
}

Future<RecursosPdf> carregarRecursosPdf() async {
  Future<ByteData> asset(String p) => rootBundle.load(p);
  return RecursosPdf(
    logo: (await asset('assets/images/logo-2.png')).buffer.asUint8List(),
    regular: pw.Font.ttf(await asset('assets/fonts/Roboto-Regular.ttf')),
    negrito: pw.Font.ttf(await asset('assets/fonts/Roboto-Bold.ttf')),
  );
}

const _laranja = PdfColor.fromInt(0xFFF75E38);
const _laranjaClaro = PdfColor.fromInt(0xFFFEEFEA);
const _cinzaTexto = PdfColor.fromInt(0xFF6B7280);
const _cinzaLinha = PdfColor.fromInt(0xFFE5E7EB);
const _zebra = PdfColor.fromInt(0xFFF7F7F7);
const _escuro = PdfColor.fromInt(0xFF1F2937);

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

  final doc = pw.Document(
    title: 'Relatório de Vendas de Animais',
    author: 'Tecmuu',
    theme:
        pw.ThemeData.withFont(base: recursos.regular, bold: recursos.negrito),
  );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
    maxPages: 200,
    header: (ctx) => _cabecalhoPagina(logo, periodo),
    footer: (ctx) => _rodape(ctx, geradoEm),
    build: (ctx) => [
      _blocoIdentificacao(cabecalho),
      pw.SizedBox(height: 14),
      _cartoes(resumo),
      pw.SizedBox(height: 16),
      if (ordenadas.isEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 24),
          child: pw.Center(
            child: pw.Text('Nenhuma venda neste período.',
                style: const pw.TextStyle(color: _cinzaTexto, fontSize: 11)),
          ),
        )
      else ...[
        _tabela(ordenadas),
        _linhaTotal(resumo),
        if (resumo.porCategoria.length >= 2) ...[
          pw.SizedBox(height: 14),
          _porCategoria(resumo),
        ],
      ],
    ],
  ));

  return doc.save();
}

pw.Widget _cabecalhoPagina(pw.ImageProvider logo, PeriodoVendas periodo) =>
    pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _laranja, width: 2)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Image(logo, width: 40, height: 40),
          pw.SizedBox(width: 10),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Tecmuu',
                  style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                      color: _laranja)),
              pw.Text('Gestão de rebanho leiteiro',
                  style: const pw.TextStyle(fontSize: 9, color: _cinzaTexto)),
            ],
          ),
          pw.Spacer(),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('Relatório de Vendas de Animais',
                  style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      color: _escuro)),
              pw.SizedBox(height: 2),
              pw.Text('Período: ${periodo.descricao}',
                  style: const pw.TextStyle(fontSize: 9, color: _cinzaTexto)),
            ],
          ),
        ],
      ),
    );

pw.Widget _rodape(pw.Context ctx, DateTime geradoEm) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _cinzaLinha)),
      ),
      child: pw.Row(
        children: [
          pw.Text(
              'Gerado pelo Tecmuu em '
              '${DateFormat('dd/MM/yyyy HH:mm').format(geradoEm)}',
              style: const pw.TextStyle(fontSize: 8, color: _cinzaTexto)),
          pw.Spacer(),
          pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: _cinzaTexto)),
        ],
      ),
    );

pw.Widget _blocoIdentificacao(CabecalhoRelatorio c) {
  pw.Widget coluna(String titulo, List<String> linhas) => pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(titulo,
                style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: _laranja,
                    letterSpacing: 0.8)),
            pw.SizedBox(height: 3),
            for (final (i, l)
                in linhas.where((l) => l.trim().isNotEmpty).indexed)
              pw.Text(l,
                  style: pw.TextStyle(
                      fontSize: i == 0 ? 11 : 9,
                      fontWeight: i == 0 ? pw.FontWeight.bold : null,
                      color: i == 0 ? _escuro : _cinzaTexto)),
          ],
        ),
      );
  final contato = [c.telefoneTecnico, c.emailTecnico]
      .where((s) => s.trim().isNotEmpty)
      .join(' · ');
  return pw.Container(
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _cinzaLinha),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        coluna('PROPRIEDADE', [c.propriedade, c.enderecoPropriedade]),
        pw.SizedBox(width: 12),
        coluna('TÉCNICO', [c.tecnico, c.empresaTecnico, contato]),
      ],
    ),
  );
}

pw.Widget _cartoes(ResumoVendas r) {
  pw.Widget cartao(String rotulo, String valor, {bool destaque = false}) =>
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: pw.BoxDecoration(
            color: destaque ? _laranjaClaro : _zebra,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(rotulo,
                  style: const pw.TextStyle(fontSize: 8, color: _cinzaTexto)),
              pw.SizedBox(height: 3),
              pw.Text(valor,
                  style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                      color: destaque ? _laranja : _escuro)),
            ],
          ),
        ),
      );
  return pw.Row(children: [
    cartao('Animais vendidos', '${r.quantidade}'),
    pw.SizedBox(width: 8),
    cartao('Total', formatarReais(r.total), destaque: true),
    pw.SizedBox(width: 8),
    cartao('Média por animal', formatarReais(r.media)),
  ]);
}

pw.Widget _tabela(List<VendaResumo> vendas) => pw.TableHelper.fromTextArray(
      headers: ['Data', 'Animal', 'Brinco', 'Categoria', 'Valor'],
      data: [
        for (final v in vendas)
          [
            v.data == null ? '—' : _data.format(v.data!),
            (v.nome.trim().isEmpty ? v.titulo : v.nome).trim().isEmpty
                ? 'Animal sem nome'
                : (v.nome.trim().isEmpty ? v.titulo : v.nome),
            v.brinco > 0 ? '${v.brinco}' : '—',
            v.categoria.trim().isEmpty ? kSemCategoria : v.categoria,
            formatarReais(v.valor),
          ],
      ],
      border: null,
      headerDecoration: const pw.BoxDecoration(color: _laranja),
      headerStyle: pw.TextStyle(
          fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
      cellStyle: const pw.TextStyle(fontSize: 9, color: _escuro),
      oddRowDecoration: const pw.BoxDecoration(color: _zebra),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      columnWidths: {
        0: const pw.FixedColumnWidth(62),
        1: const pw.FlexColumnWidth(3),
        2: const pw.FixedColumnWidth(54),
        3: const pw.FlexColumnWidth(2),
        4: const pw.FixedColumnWidth(80),
      },
      cellAlignments: {
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.center,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerRight,
      },
      headerAlignments: {
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.center,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerRight,
      },
    );

pw.Widget _linhaTotal(ResumoVendas r) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _laranja, width: 1.5)),
      ),
      child: pw.Row(children: [
        pw.Spacer(),
        pw.Text(
            'TOTAL (${r.quantidade} ${r.quantidade == 1 ? 'animal' : 'animais'})',
            style: pw.TextStyle(
                fontSize: 10, fontWeight: pw.FontWeight.bold, color: _escuro)),
        pw.SizedBox(width: 16),
        pw.Text(formatarReais(r.total),
            style: pw.TextStyle(
                fontSize: 11, fontWeight: pw.FontWeight.bold, color: _laranja)),
      ]),
    );

pw.Widget _porCategoria(ResumoVendas r) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text('POR CATEGORIA',
            style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: _laranja,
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
                  color: _zebra,
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Text(
                    '${e.key}: ${e.value.quantidade} · '
                    '${formatarReais(e.value.total)}',
                    style: const pw.TextStyle(fontSize: 9, color: _escuro)),
              ),
          ],
        ),
      ],
    );

/// `vendas-animais_<propriedade>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf`.
String nomeArquivoVendas(String propriedade, PeriodoVendas periodo) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  var s = propriedade.toLowerCase();
  for (var i = 0; i < de.length; i++) {
    s = s.replaceAll(de[i], para[i]);
  }
  s = s.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
  if (s.isEmpty) s = 'propriedade';
  final f = DateFormat('yyyy-MM-dd');
  final intervalo = periodo.ehTudo
      ? 'todas'
      : '${f.format(periodo.inicio!)}_a_${f.format(periodo.fim!)}';
  return 'vendas-animais_${s}_$intervalo.pdf';
}

/// Grava no diretório temporário e abre no visualizador do aparelho (de onde
/// o usuário compartilha), como os outros PDFs do app.
Future<void> abrirPdfVendasAnimais(Uint8List bytes, String nomeArquivo) async {
  final dir = await getTemporaryDirectory();
  final arquivo = File('${dir.path}/$nomeArquivo');
  await arquivo.writeAsBytes(bytes, flush: true);
  await OpenFile.open(arquivo.path);
}
