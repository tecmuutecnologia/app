import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/app_card.dart';
import '/domain/animais/historico_partos.dart';

/// "N partos · X bezerras · Y bezerros" no topo da seção Partos.
class ResumoPartosCard extends StatelessWidget {
  const ResumoPartosCard({super.key, required this.resumo});

  final ResumoPartos resumo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 6.0, 12.0, 6.0),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
        child: Row(
          children: [
            const Icon(Icons.child_friendly_rounded,
                color: AppTokens.brand, size: 20.0),
            const SizedBox(width: 10.0),
            Expanded(
              child: Text(
                resumo.texto,
                style: GoogleFonts.readexPro(
                    fontSize: 14.0,
                    fontWeight: FontWeight.w600,
                    color: FlutterFlowTheme.of(context).primaryText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
