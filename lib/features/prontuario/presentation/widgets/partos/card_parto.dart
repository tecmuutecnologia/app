import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/app_card.dart';
import '/core/ui/card_animal_lista.dart' show FaixaInfoAnimal, InfoAnimal;
import '/domain/animais/historico_partos.dart';

/// Rosa e azul da Roda da Reprodução (bezerra / bezerro).
const Color kCorFemea = Color(0xFFE4589A);
const Color kCorMacho = Color(0xFF2F7FD8);

/// Um parto no histórico: filhote em destaque (nome e brinco grandes, selo do
/// sexo) e, embaixo, a data do parto e o sêmen/touro.
class CardParto extends StatelessWidget {
  const CardParto({super.key, required this.parto, this.aoAbrirFilhote});

  final PartoHistorico parto;

  /// Abre o prontuário do filhote (só quando ele está cadastrado).
  final VoidCallback? aoAbrirFilhote;

  @override
  Widget build(BuildContext context) {
    final tema = FlutterFlowTheme.of(context);
    final cor = switch (parto.sexo) {
      SexoFilhote.femea => kCorFemea,
      SexoFilhote.macho => kCorMacho,
      null => AppTokens.brand,
    };
    final podeAbrir = parto.temFilhote && aoAbrirFilhote != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.all(12.0),
        onTap: podeAbrir ? aoAbrirFilhote : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44.0,
                  height: 44.0,
                  decoration: BoxDecoration(
                    color: cor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    parto.temFilhote
                        ? Icons.pets_rounded
                        : Icons.help_outline_rounded,
                    color: cor,
                    size: 22.0,
                  ),
                ),
                const SizedBox(width: 12.0),
                Expanded(
                  child: Text(
                    parto.titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.readexPro(
                      fontSize: 18.0,
                      fontWeight: FontWeight.w700,
                      color: parto.temFilhote
                          ? tema.primaryText
                          : tema.secondaryText,
                    ),
                  ),
                ),
                if (parto.sexo != null) ...[
                  const SizedBox(width: 8.0),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10.0, vertical: 4.0),
                    decoration: BoxDecoration(
                      color: cor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20.0),
                    ),
                    child: Text(
                      parto.sexo == SexoFilhote.femea ? 'Fêmea' : 'Macho',
                      style: GoogleFonts.readexPro(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w600,
                          color: cor),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12.0),
            FaixaInfoAnimal(tiles: [
              InfoAnimal('Data do parto', parto.dtTexto),
              InfoAnimal('Sêmen / Touro', parto.origem, ehData: false),
            ]),
            if (parto.recuperado) ...[
              const SizedBox(height: 6.0),
              Text(
                'recuperado do cadastro do filhote',
                style: GoogleFonts.readexPro(
                    fontSize: 11.0,
                    fontStyle: FontStyle.italic,
                    color: tema.secondaryText),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
