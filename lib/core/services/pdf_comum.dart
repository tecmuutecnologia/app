/// Peças comuns dos PDFs de relatório do Financeiro (vendas de animais e
/// produção leiteira): cabeçalho com logo + "Tecmuu" em todas as páginas,
/// rodapé com data de geração e paginação, bloco propriedade/técnico,
/// cartões de resumo, nome do arquivo e abertura no visualizador.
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

const kPdfLaranja = PdfColor.fromInt(0xFFF75E38);
const kPdfLaranjaClaro = PdfColor.fromInt(0xFFFEEFEA);
const kPdfCinzaTexto = PdfColor.fromInt(0xFF6B7280);
const kPdfCinzaLinha = PdfColor.fromInt(0xFFE5E7EB);
const kPdfZebra = PdfColor.fromInt(0xFFF7F7F7);
const kPdfEscuro = PdfColor.fromInt(0xFF1F2937);

/// Documento com as fontes do app.
pw.Document documentoPdf(String titulo, RecursosPdf recursos) => pw.Document(
      title: titulo,
      author: 'Tecmuu',
      theme:
          pw.ThemeData.withFont(base: recursos.regular, bold: recursos.negrito),
    );

pw.Widget cabecalhoPaginaPdf(
        pw.ImageProvider logo, String titulo, PeriodoVendas periodo,
        {String tudo = 'Todas as vendas'}) =>
    pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: kPdfLaranja, width: 2)),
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
                      color: kPdfLaranja)),
              pw.Text('Gestão de rebanho leiteiro',
                  style:
                      const pw.TextStyle(fontSize: 9, color: kPdfCinzaTexto)),
            ],
          ),
          pw.Spacer(),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(titulo,
                  style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      color: kPdfEscuro)),
              pw.SizedBox(height: 2),
              pw.Text('Período: ${descricaoPeriodo(periodo, tudo: tudo)}',
                  style:
                      const pw.TextStyle(fontSize: 9, color: kPdfCinzaTexto)),
            ],
          ),
        ],
      ),
    );

pw.Widget rodapePdf(pw.Context ctx, DateTime geradoEm) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: kPdfCinzaLinha)),
      ),
      child: pw.Row(
        children: [
          pw.Text(
              'Gerado pelo Tecmuu em '
              '${DateFormat('dd/MM/yyyy HH:mm').format(geradoEm)}',
              style: const pw.TextStyle(fontSize: 8, color: kPdfCinzaTexto)),
          pw.Spacer(),
          pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: kPdfCinzaTexto)),
        ],
      ),
    );

pw.Widget identificacaoPdf(CabecalhoRelatorio c) {
  pw.Widget coluna(String titulo, List<String> linhas) => pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(titulo,
                style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: kPdfLaranja,
                    letterSpacing: 0.8)),
            pw.SizedBox(height: 3),
            for (final (i, l)
                in linhas.where((l) => l.trim().isNotEmpty).indexed)
              pw.Text(l,
                  style: pw.TextStyle(
                      fontSize: i == 0 ? 11 : 9,
                      fontWeight: i == 0 ? pw.FontWeight.bold : null,
                      color: i == 0 ? kPdfEscuro : kPdfCinzaTexto)),
          ],
        ),
      );
  final contato = [c.telefoneTecnico, c.emailTecnico]
      .where((s) => s.trim().isNotEmpty)
      .join(' · ');
  return pw.Container(
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: kPdfCinzaLinha),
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

/// Cartões de resumo, 3 por linha. Destaque = fundo e valor laranja.
pw.Widget cartoesPdf(List<(String, String, bool)> itens) {
  pw.Widget cartao((String, String, bool) item) {
    final (rotulo, valor, destaque) = item;
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: pw.BoxDecoration(
          color: destaque ? kPdfLaranjaClaro : kPdfZebra,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(rotulo,
                style: const pw.TextStyle(fontSize: 8, color: kPdfCinzaTexto)),
            pw.SizedBox(height: 3),
            pw.Text(valor,
                style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                    color: destaque ? kPdfLaranja : kPdfEscuro)),
          ],
        ),
      ),
    );
  }

  return pw.Column(children: [
    for (var i = 0; i < itens.length; i += 3) ...[
      if (i > 0) pw.SizedBox(height: 8),
      pw.Row(children: [
        for (var j = i; j < i + 3 && j < itens.length; j++) ...[
          if (j > i) pw.SizedBox(width: 8),
          cartao(itens[j]),
        ],
      ]),
    ],
  ]);
}

/// Linha "TOTAL (...) valor" sob a tabela.
pw.Widget linhaTotalPdf(String rotulo, String valor) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: kPdfLaranja, width: 1.5)),
      ),
      child: pw.Row(children: [
        pw.Spacer(),
        pw.Text(rotulo,
            style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: kPdfEscuro)),
        pw.SizedBox(width: 16),
        pw.Text(valor,
            style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: kPdfLaranja)),
      ]),
    );

pw.Widget semDadosPdf(String texto) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 24),
      child: pw.Center(
        child: pw.Text(texto,
            style: const pw.TextStyle(color: kPdfCinzaTexto, fontSize: 11)),
      ),
    );

/// `<prefixo>_<propriedade>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf` (ou `_todas`).
String nomeArquivoPdf(
    String prefixo, String propriedade, PeriodoVendas periodo) {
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
  return '${prefixo}_${s}_$intervalo.pdf';
}

/// Grava no diretório temporário e abre no visualizador do aparelho (de onde
/// o usuário compartilha), como os outros PDFs do app.
Future<void> abrirPdf(Uint8List bytes, String nomeArquivo) async {
  final dir = await getTemporaryDirectory();
  final arquivo = File('${dir.path}/$nomeArquivo');
  await arquivo.writeAsBytes(bytes, flush: true);
  await OpenFile.open(arquivo.path);
}
