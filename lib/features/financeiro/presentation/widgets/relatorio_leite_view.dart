import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/app_card.dart';
import '/core/ui/card_animal_lista.dart' show FaixaInfoAnimal, InfoAnimal;
import '/core/ui/flutter_flow_util.dart';
import '/core/ui/flutter_flow_widgets.dart';
import '/core/ui/painel_lista.dart' show LayoutLista;
import '/data/objectbox/index.dart';
import '/domain/financeiro/data_relatorio.dart';
import '/domain/financeiro/relatorio_leite.dart';
import '/domain/financeiro/relatorio_vendas.dart';
import '/domain/financeiro/vendas_por_mes.dart' show formatarReais;
import 'seletor_periodo.dart';

/// Aba "Relatório Leite" do Financeiro: período, resumo da produção (litros,
/// recebido, líquido; médias de L/dia, preço e custo por litro), os
/// relatórios mensais do período e o rodapé com "Novo relatório" e
/// "Gerar PDF". Lê do ObjectBox (offline-first).
/// Desenho: docs/superpowers/specs/2026-12-01-relatorio-leite-periodo-pdf-design.md
class RelatorioLeiteView extends StatefulWidget {
  const RelatorioLeiteView({
    super.key,
    required this.propriedadePath,
    required this.aoAbrir,
    required this.aoNovo,
    this.relatorios,
    this.hoje,
    this.aoGerarPdf,
  });

  final String propriedadePath;
  final void Function(FinanceiroEntity relatorio) aoAbrir;
  final VoidCallback aoNovo;

  /// Injetáveis para teste; o padrão lê o ObjectBox.
  final Stream<List<FinanceiroEntity>>? relatorios;
  final DateTime Function()? hoje;

  /// Gera o PDF dos relatórios e do período da tela.
  final Future<void> Function(List<LinhaLeite> linhas, PeriodoVendas periodo)?
      aoGerarPdf;

  @override
  State<RelatorioLeiteView> createState() => _RelatorioLeiteViewState();
}

/// Converte o relatório gravado (valores em texto) para a linha das regras.
LinhaLeite linhaDoRelatorio(FinanceiroEntity r) => LinhaLeite(
      id: r.firestoreId ?? '${r.id}',
      data: dataDoRelatorio(r.dtRelatorio),
      dtTexto: r.dtRelatorio ?? '',
      vacasLactacao: r.vacasLactacao,
      litrosMes: r.litrosLeiteMes,
      litrosDia: r.litrosLeitePorDia,
      precoLitro: valorDeTexto(r.precoRecebidoPorLitro),
      recebido: valorDeTexto(r.totalRecebidoMes),
      despesas: valorDeTexto(r.despesasNoMes),
      liquido: valorDeTexto(r.faturamentoLiquido),
      custoLitro: valorDeTexto(r.custoLitroLeite),
    );

class _RelatorioLeiteViewState extends State<RelatorioLeiteView> {
  late final Stream<List<FinanceiroEntity>> _relatorios = widget.relatorios ??
      FinanceiroRepository().watchByParentPath(widget.propriedadePath);

  DateTime get _hoje => (widget.hoje ?? DateTime.now)();

  AtalhoPeriodo _atalho = AtalhoPeriodo.esteAno;
  late PeriodoVendas _periodo = periodoDoAtalho(_atalho, _hoje);

  static const _meses = [
    'jan', 'fev', 'mar', 'abr', 'mai', 'jun', //
    'jul', 'ago', 'set', 'out', 'nov', 'dez',
  ];

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FinanceiroEntity>>(
      stream: _relatorios,
      builder: (context, snapshot) {
        final todos = (snapshot.data ?? const <FinanceiroEntity>[])
            .where((e) => !e.isDeleted)
            .toList();
        final doPeriodo = todos
            .where((r) => _periodo.contem(dataDoRelatorio(r.dtRelatorio)))
            .toList()
          // Mais recente primeiro, pela data de verdade.
          ..sort((a, b) => (dataDoRelatorio(b.dtRelatorio) ?? DateTime(0))
              .compareTo(dataDoRelatorio(a.dtRelatorio) ?? DateTime(0)));
        final linhas = [for (final r in doPeriodo) linhaDoRelatorio(r)];
        final resumo = resumirLeite(linhas);

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                children: [
                  SeletorPeriodo(
                    atalho: _atalho,
                    periodo: _periodo,
                    hoje: () => _hoje,
                    textoTudo: 'Todos os relatórios',
                    tituloSeletorDatas: 'Período dos relatórios',
                    aoMudar: (a, p) => setState(() {
                      _atalho = a;
                      _periodo = p;
                    }),
                  ),
                  if (todos.isEmpty)
                    _vazio(
                      context,
                      'Nenhum relatório ainda',
                      'Toque em "Novo relatório" para registrar a produção e '
                          'os custos do mês.',
                    )
                  else if (doPeriodo.isEmpty)
                    _vazio(
                      context,
                      'Nenhum relatório neste período',
                      'Escolha outro período acima para ver os relatórios.',
                    )
                  else ...[
                    _resumo(resumo),
                    for (final r in doPeriodo) _cardRelatorio(context, r),
                  ],
                ],
              ),
            ),
            _rodape(context, linhas),
          ],
        );
      },
    );
  }

  Widget _resumo(ResumoLeite r) {
    String reais(double? v) => v == null ? '' : formatarReais(v);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          children: [
            FaixaInfoAnimal(tiles: [
              InfoAnimal('Litros no período', formatarLitros(r.litros)),
              InfoAnimal('Recebido', formatarReais(r.recebido)),
              InfoAnimal('Líquido', formatarReais(r.liquido), destaque: true),
            ]),
            const SizedBox(height: 8.0),
            FaixaInfoAnimal(tiles: [
              InfoAnimal(
                  'Média L/dia',
                  r.mediaLitrosDia == null
                      ? ''
                      : formatarLitros(r.mediaLitrosDia!.round())),
              InfoAnimal('Preço médio/L', reais(r.precoMedio)),
              InfoAnimal('Custo médio/L', reais(r.custoMedio)),
            ]),
          ],
        ),
      ),
    );
  }

  /// Card no desenho dos Receituários: bloco de data à esquerda e, ao lado,
  /// o resumo do mês (recebido, líquido e custo por litro).
  Widget _cardRelatorio(BuildContext context, FinanceiroEntity relatorio) {
    final tema = FlutterFlowTheme.of(context);
    final data = dataDoRelatorio(relatorio.dtRelatorio);
    final litros = relatorio.litrosLeiteMes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.all(12.0),
        onTap: () => widget.aoAbrir(relatorio),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 56.0,
                  height: 60.0,
                  decoration: BoxDecoration(
                    color: AppTokens.brandTint,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSmall),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        data == null ? '--' : '${data.day}'.padLeft(2, '0'),
                        style: GoogleFonts.readexPro(
                            fontSize: 22.0,
                            fontWeight: FontWeight.w700,
                            color: AppTokens.brand,
                            height: 1.0),
                      ),
                      const SizedBox(height: 2.0),
                      Text(
                        data == null
                            ? ''
                            : _meses[data.month - 1].toUpperCase(),
                        style: GoogleFonts.readexPro(
                            fontSize: 11.0,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                            color: AppTokens.brand),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14.0),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        relatorio.dtRelatorio ?? '',
                        style: GoogleFonts.readexPro(
                            fontSize: 16.0,
                            fontWeight: FontWeight.w600,
                            color: tema.primaryText),
                      ),
                      Text(
                        litros > 0
                            ? '${formatNumber(litros, formatType: FormatType.decimal, decimalType: DecimalType.commaDecimal)} L de leite no mês'
                            : 'Produção não informada',
                        style: GoogleFonts.readexPro(
                            fontSize: 12.0, color: tema.secondaryText),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: tema.secondaryText),
              ],
            ),
            const SizedBox(height: 12.0),
            FaixaInfoAnimal(tiles: [
              InfoAnimal('Recebido', relatorio.totalRecebidoMes ?? ''),
              InfoAnimal('Líquido', relatorio.faturamentoLiquido ?? '',
                  destaque: true),
              InfoAnimal('Custo/L', relatorio.custoLitroLeite ?? ''),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _vazio(BuildContext context, String titulo, String texto) {
    final tema = FlutterFlowTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32.0, 40.0, 32.0, 32.0),
      child: Column(
        children: [
          const MenuIconTile(icon: Icons.attach_money_rounded, size: 64.0),
          const SizedBox(height: 16.0),
          Text(titulo,
              textAlign: TextAlign.center,
              style: GoogleFonts.readexPro(
                  fontSize: 15.0,
                  fontWeight: FontWeight.w600,
                  color: tema.primaryText)),
          const SizedBox(height: 4.0),
          Text(texto,
              textAlign: TextAlign.center,
              style: GoogleFonts.readexPro(
                  fontSize: 13.0, color: tema.secondaryText)),
        ],
      ),
    );
  }

  /// Rodapé fixo: "Novo relatório" e "Gerar PDF" lado a lado.
  Widget _rodape(BuildContext context, List<LinhaLeite> linhas) {
    final tema = FlutterFlowTheme.of(context);
    final gerar = widget.aoGerarPdf;
    FFButtonOptions estilo(Color cor, Color texto) => FFButtonOptions(
          height: 48.0,
          padding: EdgeInsets.zero,
          iconPadding: EdgeInsets.zero,
          color: cor,
          disabledColor: tema.alternate,
          textStyle: GoogleFonts.readexPro(
              color: texto, fontSize: 15.0, fontWeight: FontWeight.w600),
          elevation: 0.0,
          borderSide: const BorderSide(color: Colors.transparent),
          borderRadius: BorderRadius.circular(LayoutLista.raio),
        );
    return Container(
      decoration: BoxDecoration(
        color: tema.secondaryBackground,
        boxShadow: const [
          BoxShadow(
              color: Color(0x14000000),
              blurRadius: 16.0,
              offset: Offset(0, -4)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(12.0, 10.0, 12.0, 10.0),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: FFButtonWidget(
                onPressed: widget.aoNovo,
                text: 'Novo relatório',
                icon: const Icon(Icons.add_rounded, size: 20.0),
                options: estilo(AppTokens.brand, Colors.white),
              ),
            ),
            if (gerar != null) ...[
              const SizedBox(width: 8.0),
              Expanded(
                child: FFButtonWidget(
                  onPressed:
                      linhas.isEmpty ? null : () => gerar(linhas, _periodo),
                  text: 'Gerar PDF',
                  icon: const Icon(Icons.picture_as_pdf_rounded,
                      size: 20.0, color: AppTokens.brand),
                  options: estilo(AppTokens.brandTint, AppTokens.brand),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
