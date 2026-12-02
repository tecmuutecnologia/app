import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/app_card.dart';
import '/core/ui/painel_lista.dart' show LayoutLista;
import '/domain/financeiro/relatorio_vendas.dart';

/// Card "Período" das abas de relatório do Financeiro: pílulas de atalho
/// (Este mês · Mês passado · Este ano · Tudo · Personalizar) e o intervalo
/// por extenso. "Personalizar" abre o seletor de datas.
class SeletorPeriodo extends StatelessWidget {
  const SeletorPeriodo({
    super.key,
    required this.atalho,
    required this.periodo,
    required this.aoMudar,
    required this.hoje,
    this.textoTudo = 'Todas as vendas',
    this.tituloSeletorDatas = 'Período',
  });

  final AtalhoPeriodo atalho;
  final PeriodoVendas periodo;
  final void Function(AtalhoPeriodo atalho, PeriodoVendas periodo) aoMudar;
  final DateTime Function() hoje;

  /// O que mostrar quando o período é "Tudo".
  final String textoTudo;
  final String tituloSeletorDatas;

  static const _rotulos = {
    AtalhoPeriodo.esteMes: 'Este mês',
    AtalhoPeriodo.mesPassado: 'Mês passado',
    AtalhoPeriodo.esteAno: 'Este ano',
    AtalhoPeriodo.tudo: 'Tudo',
    AtalhoPeriodo.personalizado: 'Personalizar',
  };

  Future<void> _escolher(BuildContext context, AtalhoPeriodo a) async {
    if (a != AtalhoPeriodo.personalizado) {
      aoMudar(a, periodoDoAtalho(a, hoje()));
      return;
    }
    final faixa = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(hoje().year + 1, 12, 31),
      initialDateRange: periodo.ehTudo
          ? null
          : DateTimeRange(start: periodo.inicio!, end: periodo.fim!),
      helpText: tituloSeletorDatas,
      saveText: 'Aplicar',
    );
    if (faixa == null) return;
    aoMudar(AtalhoPeriodo.personalizado, PeriodoVendas(faixa.start, faixa.end));
  }

  @override
  Widget build(BuildContext context) {
    final tema = FlutterFlowTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.all(12.0),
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
                      periodo.ehTudo ? textoTudo : periodo.descricao,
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
    final marcado = a == atalho;
    final cor = marcado ? Colors.white : AppTokens.brand;
    return Material(
      color: marcado ? AppTokens.brand : AppTokens.brandTint,
      borderRadius: BorderRadius.circular(LayoutLista.raio),
      child: InkWell(
        borderRadius: BorderRadius.circular(LayoutLista.raio),
        onTap: () => _escolher(context, a),
        child: Container(
          height: LayoutLista.alturaChip,
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (a == AtalhoPeriodo.personalizado) ...[
                Icon(Icons.edit_calendar_rounded, size: 15.0, color: cor),
                const SizedBox(width: 4.0),
              ],
              Text(
                _rotulos[a]!,
                style: GoogleFonts.readexPro(
                    fontSize: 13.0, fontWeight: FontWeight.w600, color: cor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
