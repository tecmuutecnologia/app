import 'package:flutter/material.dart';

import '/data/objectbox/entities/animal_entity.dart';
import '/domain/animais/historico_partos.dart';
import '/features/prontuario/application/historico_partos_service.dart';
import '/features/prontuario/presentation/widgets/ficha_clinica.dart';
import 'card_parto.dart';
import 'resumo_partos_card.dart';

/// Seção "Partos" do prontuário (só fêmeas): resumo e os 3 partos mais
/// recentes; "Ver mais" abre o histórico completo com o gráfico.
class SecaoPartos extends StatefulWidget {
  const SecaoPartos({
    super.key,
    required this.mae,
    required this.maePath,
    required this.aoAbrirFilhote,
    required this.aoVerMais,
    this.historico,
  });

  final AnimalEntity mae;
  final String? maePath;
  final void Function(PartoHistorico parto) aoAbrirFilhote;
  final VoidCallback aoVerMais;

  /// Injetável para teste; o padrão observa o ObjectBox.
  final Stream<List<PartoHistorico>>? historico;

  @override
  State<SecaoPartos> createState() => _SecaoPartosState();
}

class _SecaoPartosState extends State<SecaoPartos> {
  // Um stream só por seção: o prontuário redesenha muito, e um stream novo a
  // cada build faria o StreamBuilder voltar a "esperando" (pisca).
  late final Stream<List<PartoHistorico>> _historico = widget.historico ??
      watchHistoricoPartos(widget.mae, maePath: widget.maePath);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TituloSecao(
          titulo: 'Partos',
          identidade: IdentidadeSecao.partos,
          onVerMais: widget.aoVerMais,
        ),
        StreamBuilder<List<PartoHistorico>>(
          stream: _historico,
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            final partos = snapshot.data!;
            if (partos.isEmpty) {
              return const SecaoVazia(texto: 'Nenhum parto registrado');
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ResumoPartosCard(resumo: resumirPartos(partos)),
                for (final p in partos.take(3))
                  CardParto(
                      parto: p, aoAbrirFilhote: () => widget.aoAbrirFilhote(p)),
              ],
            );
          },
        ),
      ],
    );
  }
}
