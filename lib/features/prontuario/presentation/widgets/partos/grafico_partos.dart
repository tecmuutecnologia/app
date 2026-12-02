import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/app_card.dart';
import 'card_parto.dart' show kCorFemea, kCorMacho;

/// Partos por ano: bezerras (rosa) e bezerros (azul) empilhados.
class GraficoPartos extends StatelessWidget {
  const GraficoPartos({super.key, required this.porAno});

  final Map<int, ({int bezerras, int bezerros})> porAno;

  @override
  Widget build(BuildContext context) {
    if (porAno.isEmpty) return const SizedBox.shrink();
    final tema = FlutterFlowTheme.of(context);
    final anos = porAno.keys.toList()..sort();
    final maximo = porAno.values
        .map((v) => v.bezerras + v.bezerros)
        .fold<int>(0, (m, v) => v > m ? v : m);
    final estiloEixo =
        GoogleFonts.readexPro(fontSize: 11.0, color: tema.secondaryText);

    Widget legenda(Color cor, String texto) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10.0,
              height: 10.0,
              decoration: BoxDecoration(
                  color: cor, borderRadius: BorderRadius.circular(3.0)),
            ),
            const SizedBox(width: 6.0),
            Text(texto, style: estiloEixo),
          ],
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12.0, 14.0, 16.0, 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Partos por ano',
                style: GoogleFonts.readexPro(
                    fontSize: 15.0,
                    fontWeight: FontWeight.w600,
                    color: tema.primaryText)),
            const SizedBox(height: 6.0),
            Row(children: [
              legenda(kCorFemea, 'Bezerras'),
              const SizedBox(width: 16.0),
              legenda(kCorMacho, 'Bezerros'),
            ]),
            const SizedBox(height: 14.0),
            SizedBox(
              height: 180.0,
              child: BarChart(
                BarChartData(
                  maxY: (maximo + 1).toDouble(),
                  alignment: BarChartAlignment.spaceAround,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: 1,
                    getDrawingHorizontalLine: (_) =>
                        FlLine(color: tema.alternate, strokeWidth: 1),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: 1,
                        reservedSize: 24,
                        getTitlesWidget: (v, meta) => v % 1 == 0
                            ? Text('${v.toInt()}', style: estiloEixo)
                            : const SizedBox.shrink(),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        getTitlesWidget: (v, meta) =>
                            Text('${v.toInt()}', style: estiloEixo),
                      ),
                    ),
                  ),
                  barGroups: [
                    for (final ano in anos)
                      BarChartGroupData(x: ano, barRods: [
                        BarChartRodData(
                          toY: (porAno[ano]!.bezerras + porAno[ano]!.bezerros)
                              .toDouble(),
                          width: 22.0,
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6.0)),
                          rodStackItems: [
                            BarChartRodStackItem(
                                0, porAno[ano]!.bezerras.toDouble(), kCorFemea),
                            BarChartRodStackItem(
                                porAno[ano]!.bezerras.toDouble(),
                                (porAno[ano]!.bezerras + porAno[ano]!.bezerros)
                                    .toDouble(),
                                kCorMacho),
                          ],
                        ),
                      ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
