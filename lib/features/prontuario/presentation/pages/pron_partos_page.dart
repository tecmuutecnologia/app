import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/cabecalho_tela.dart';
import '/data/objectbox/entities/animal_entity.dart';
import '/domain/animais/historico_partos.dart';
import '/features/prontuario/application/historico_partos_service.dart';
import '/features/prontuario/presentation/widgets/partos/card_parto.dart';
import '/features/prontuario/presentation/widgets/partos/grafico_partos.dart';
import '/features/prontuario/presentation/widgets/partos/resumo_partos_card.dart';

/// Histórico completo de partos de uma fêmea: resumo, todos os partos (mais
/// recente primeiro) e o gráfico por ano.
class PronPartosPage extends StatelessWidget {
  const PronPartosPage({
    super.key,
    required this.mae,
    required this.maePath,
    required this.aoAbrirFilhote,
    this.historico,
  });

  final AnimalEntity mae;
  final String? maePath;
  final void Function(PartoHistorico parto) aoAbrirFilhote;

  /// Injetável para teste; o padrão observa o ObjectBox.
  final Stream<List<PartoHistorico>>? historico;

  @override
  Widget build(BuildContext context) {
    final tema = FlutterFlowTheme.of(context);
    final nome = (mae.nomeAnimal ?? '').trim();
    final titulo = nome.isNotEmpty
        ? 'Partos de $nome'
        : (mae.brincoAnimal > 0
            ? 'Partos do brinco ${mae.brincoAnimal}'
            : 'Partos');
    return Scaffold(
      backgroundColor: tema.primaryBackground,
      appBar: CabecalhoTela(titulo: titulo),
      body: StreamBuilder<List<PartoHistorico>>(
        stream: historico ?? watchHistoricoPartos(mae, maePath: maePath),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final partos = snapshot.data!;
          if (partos.isEmpty) {
            return Center(
              child: Text('Nenhum parto registrado',
                  style: GoogleFonts.readexPro(
                      fontSize: 14.0, color: tema.secondaryText)),
            );
          }
          return ListView(
            padding: const EdgeInsets.only(top: 8.0, bottom: 24.0),
            children: [
              ResumoPartosCard(resumo: resumirPartos(partos)),
              for (final p in partos)
                CardParto(parto: p, aoAbrirFilhote: () => aoAbrirFilhote(p)),
              GraficoPartos(porAno: partosPorAno(partos)),
            ],
          );
        },
      ),
    );
  }
}
