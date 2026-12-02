import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/app_card.dart';
import '/core/ui/card_animal_lista.dart' show FaixaInfoAnimal, InfoAnimal;
import '/core/ui/flutter_flow_widgets.dart';
import '/core/ui/painel_lista.dart' show LayoutLista;
import '/data/objectbox/entities/index.dart';
import '/data/objectbox/offline_first_sync_service.dart';
import '/data/objectbox/repositories/venda_animal_repository.dart';
import '/domain/financeiro/relatorio_vendas.dart';
import '/domain/financeiro/vendas_por_mes.dart';

/// Aba "Relatório Vendas Animais" do Financeiro: escolhe o período, mostra o
/// resumo (quantidade, total, média) e as vendas no desenho do card de leite,
/// e gera o PDF do que está na tela.
///
/// Lê do ObjectBox (offline-first). Ao abrir, busca no servidor as vendas que
/// outro aparelho registrou — elas não têm escuta em tempo real.
/// Desenho: docs/superpowers/specs/2026-12-01-relatorio-vendas-animais-design.md
class RelatorioVendasAnimaisView extends StatefulWidget {
  const RelatorioVendasAnimaisView({
    super.key,
    required this.propriedadePath,
    this.vendas,
    this.aoAbrir,
    this.hoje,
    this.aoGerarPdf,
  });

  final String propriedadePath;

  /// Injetáveis para teste; o padrão lê o ObjectBox e puxa do servidor.
  final Stream<List<VendaAnimalEntity>>? vendas;
  final VoidCallback? aoAbrir;
  final DateTime Function()? hoje;

  /// Gera o PDF das vendas e do período da tela. Sem ele, não há rodapé.
  final Future<void> Function(List<VendaResumo> vendas, PeriodoVendas periodo)?
      aoGerarPdf;

  @override
  State<RelatorioVendasAnimaisView> createState() =>
      _RelatorioVendasAnimaisViewState();
}

class _RelatorioVendasAnimaisViewState
    extends State<RelatorioVendasAnimaisView> {
  late final Stream<List<VendaAnimalEntity>> _vendas = widget.vendas ??
      VendaAnimalRepository().watchByParentPath(widget.propriedadePath);

  DateTime get _hoje => (widget.hoje ?? DateTime.now)();

  AtalhoPeriodo _atalho = AtalhoPeriodo.esteAno;
  late PeriodoVendas _periodo = periodoDoAtalho(_atalho, _hoje);

  static const _rotulos = {
    AtalhoPeriodo.esteMes: 'Este mês',
    AtalhoPeriodo.mesPassado: 'Mês passado',
    AtalhoPeriodo.esteAno: 'Este ano',
    AtalhoPeriodo.tudo: 'Tudo',
    AtalhoPeriodo.personalizado: 'Personalizar',
  };

  static const _meses = [
    'JAN', 'FEV', 'MAR', 'ABR', 'MAI', 'JUN', //
    'JUL', 'AGO', 'SET', 'OUT', 'NOV', 'DEZ',
  ];

  @override
  void initState() {
    super.initState();
    final aoAbrir = widget.aoAbrir;
    if (aoAbrir != null) {
      aoAbrir();
    } else {
      unawaited(
          OfflineFirstSyncService.instance.puxarVendas(widget.propriedadePath));
    }
  }

  static VendaResumo _resumo(VendaAnimalEntity v) {
    final nome = (v.nomeAnimal ?? '').trim();
    return VendaResumo(
      id: v.firestoreId ?? '${v.id}',
      titulo: nome.isNotEmpty
          ? nome
          : v.brincoAnimal > 0
              ? 'Brinco ${v.brincoAnimal}'
              : 'Animal sem nome',
      data: parseDataBr(v.dtVenda),
      dtTexto: v.dtVenda ?? '',
      valor: v.valorVenda,
      nome: nome,
      brinco: v.brincoAnimal,
      categoria: (v.grupoAnimal ?? '').trim(),
    );
  }

  Future<void> _escolher(AtalhoPeriodo atalho) async {
    if (atalho != AtalhoPeriodo.personalizado) {
      setState(() {
        _atalho = atalho;
        _periodo = periodoDoAtalho(atalho, _hoje);
      });
      return;
    }
    final hoje = _hoje;
    final faixa = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(hoje.year + 1, 12, 31),
      initialDateRange: _periodo.ehTudo
          ? null
          : DateTimeRange(start: _periodo.inicio!, end: _periodo.fim!),
      helpText: 'Período das vendas',
      saveText: 'Aplicar',
    );
    if (faixa == null || !mounted) return;
    setState(() {
      _atalho = AtalhoPeriodo.personalizado;
      _periodo = PeriodoVendas(faixa.start, faixa.end);
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<VendaAnimalEntity>>(
      stream: _vendas,
      builder: (context, snapshot) {
        final todas = [
          for (final v in snapshot.data ?? const <VendaAnimalEntity>[])
            if (!v.isDeleted) _resumo(v),
        ];
        final doPeriodo = vendasNoPeriodo(todas, _periodo);
        final resumo = resumirVendas(doPeriodo);
        final grupos = agruparVendasPorMes(doPeriodo);

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                children: [
                  _seletorPeriodo(context),
                  if (todas.isEmpty)
                    _vazio(
                      context,
                      'Nenhuma venda registrada',
                      'Venda um animal pela lista de animais para ver a '
                          'receita aqui.',
                    )
                  else if (doPeriodo.isEmpty)
                    _vazio(
                      context,
                      'Nenhuma venda neste período',
                      'Escolha outro período acima para ver as vendas.',
                    )
                  else ...[
                    _faixaResumo(resumo),
                    for (final g in grupos) ...[
                      _rotuloMes(context, g),
                      for (final v in g.vendas) _cardVenda(context, v),
                    ],
                  ],
                ],
              ),
            ),
            if (widget.aoGerarPdf != null) _rodapePdf(context, doPeriodo),
          ],
        );
      },
    );
  }

  Widget _seletorPeriodo(BuildContext context) {
    final tema = FlutterFlowTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12.0, 12.0, 12.0, 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.date_range_rounded,
                    size: 18.0, color: AppTokens.brand),
                const SizedBox(width: 6.0),
                Text('Período',
                    style: GoogleFonts.readexPro(
                        fontSize: 14.0,
                        fontWeight: FontWeight.w600,
                        color: tema.primaryText)),
                const Spacer(),
                const SizedBox(width: 8.0),
                // Uma linha só: encolhe em vez de quebrar a data.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      _periodo.descricao,
                      maxLines: 1,
                      style: GoogleFonts.readexPro(
                          fontSize: 12.0, color: tema.secondaryText),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10.0),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final a in AtalhoPeriodo.values) ...[
                    if (a != AtalhoPeriodo.values.first)
                      const SizedBox(width: 6.0),
                    _pilula(context, a),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pilula(BuildContext context, AtalhoPeriodo a) {
    final marcado = a == _atalho;
    return Material(
      color: marcado ? AppTokens.brand : AppTokens.brandTint,
      borderRadius: BorderRadius.circular(LayoutLista.raio),
      child: InkWell(
        borderRadius: BorderRadius.circular(LayoutLista.raio),
        onTap: () => _escolher(a),
        child: Container(
          height: LayoutLista.alturaChip,
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (a == AtalhoPeriodo.personalizado) ...[
                Icon(Icons.edit_calendar_rounded,
                    size: 15.0,
                    color: marcado ? Colors.white : AppTokens.brand),
                const SizedBox(width: 4.0),
              ],
              Text(
                _rotulos[a]!,
                style: GoogleFonts.readexPro(
                    fontSize: 13.0,
                    fontWeight: FontWeight.w600,
                    color: marcado ? Colors.white : AppTokens.brand),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _faixaResumo(ResumoVendas r) => Padding(
        padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
        child: AppCard(
          padding: const EdgeInsets.all(12.0),
          child: FaixaInfoAnimal(tiles: [
            InfoAnimal('Vendidos', '${r.quantidade}'),
            InfoAnimal('Total', formatarReais(r.total), destaque: true),
            InfoAnimal('Média', formatarReais(r.media)),
          ]),
        ),
      );

  Widget _rotuloMes(BuildContext context, GrupoVendasMes g) {
    final tema = FlutterFlowTheme.of(context);
    final estilo = GoogleFonts.readexPro(
        fontSize: 12.0,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: tema.secondaryText);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20.0, 14.0, 20.0, 2.0),
      child: Row(
        children: [
          Expanded(child: Text(g.rotulo, style: estilo)),
          Text(formatarReais(g.total), style: estilo),
        ],
      ),
    );
  }

  /// Card no desenho do card de leite: bloco de data à esquerda, animal e
  /// categoria no meio, valor à direita.
  Widget _cardVenda(BuildContext context, VendaResumo v) {
    final tema = FlutterFlowTheme.of(context);
    final data = v.data;
    // O brinco já é o título (animal sem nome, ou nome igual ao brinco):
    // não se repete no subtítulo.
    final brincoNoTitulo =
        v.titulo == '${v.brinco}' || v.titulo == 'Brinco ${v.brinco}';
    final subtitulo = [
      if (v.categoria.isNotEmpty) v.categoria,
      if (v.brinco > 0 && !brincoNoTitulo) 'Brinco ${v.brinco}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.all(12.0),
        child: Row(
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
                    data == null ? '' : _meses[data.month - 1],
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
                    v.titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.readexPro(
                        fontSize: 16.0,
                        fontWeight: FontWeight.w600,
                        color: tema.primaryText),
                  ),
                  if (subtitulo.isNotEmpty)
                    Text(
                      subtitulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.readexPro(
                          fontSize: 12.0, color: tema.secondaryText),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8.0),
            Text(
              formatarReais(v.valor),
              style: GoogleFonts.readexPro(
                  fontSize: 15.0,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.positivo),
            ),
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
          const MenuIconTile(icon: Icons.sell_outlined, size: 64.0),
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

  /// Rodapé fixo no estilo do "Novo relatório" da aba de leite.
  Widget _rodapePdf(BuildContext context, List<VendaResumo> doPeriodo) {
    final gerar = widget.aoGerarPdf!;
    return Container(
      decoration: BoxDecoration(
        color: FlutterFlowTheme.of(context).secondaryBackground,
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
        child: FFButtonWidget(
          onPressed:
              doPeriodo.isEmpty ? null : () => gerar(doPeriodo, _periodo),
          text: 'Gerar PDF',
          icon: const Icon(Icons.picture_as_pdf_rounded, size: 20.0),
          options: FFButtonOptions(
            width: double.infinity,
            height: 48.0,
            padding: EdgeInsets.zero,
            iconPadding: EdgeInsets.zero,
            color: AppTokens.brand,
            disabledColor: FlutterFlowTheme.of(context).alternate,
            textStyle: GoogleFonts.readexPro(
                color: Colors.white,
                fontSize: 15.0,
                fontWeight: FontWeight.w600),
            elevation: 0.0,
            borderSide: const BorderSide(color: Colors.transparent),
            borderRadius: BorderRadius.circular(LayoutLista.raio),
          ),
        ),
      ),
    );
  }
}
