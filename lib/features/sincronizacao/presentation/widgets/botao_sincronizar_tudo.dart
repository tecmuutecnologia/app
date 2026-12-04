import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/data/objectbox/offline_first_sync_service.dart';

/// "Sincronizar tudo de novo": baixa todos os dados do servidor sem deslogar.
///
/// Para o aparelho que ficou desatualizado (ex.: voltou da manutenção) — antes
/// a saída era o logout. As pendências locais sobem antes do download.
class BotaoSincronizarTudo extends StatefulWidget {
  const BotaoSincronizarTudo({super.key, this.sincronizar, this.estaOnline});

  /// Injetáveis para teste; o padrão usa o [OfflineFirstSyncService].
  final Future<void> Function()? sincronizar;
  final bool Function()? estaOnline;

  @override
  State<BotaoSincronizarTudo> createState() => _BotaoSincronizarTudoState();
}

class _BotaoSincronizarTudoState extends State<BotaoSincronizarTudo> {
  bool _sincronizando = false;

  bool get _online => (widget.estaOnline ??
      () =>
          !OfflineFirstSyncService.isInitialized ||
          OfflineFirstSyncService.instance.isOnline)();

  Future<void> _sincronizar() => (widget.sincronizar ??
      OfflineFirstSyncService.instance.ressincronizarTudo)();

  void _aviso(String texto) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(texto)));

  Future<void> _aoTocar() async {
    if (_sincronizando) return;
    if (!_online) {
      _aviso('Sem internet. Conecte-se para sincronizar os dados.');
      return;
    }
    final confirmou = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Sincronizar tudo de novo?'),
            content: const Text(
                'O app vai baixar todos os dados do servidor de novo. Os '
                'lançamentos deste aparelho que ainda não subiram são enviados '
                'antes. Pode levar alguns minutos — mantenha o app aberto e '
                'conectado.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancelar')),
              TextButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Sincronizar')),
            ],
          ),
        ) ??
        false;
    if (!confirmou || !mounted) return;

    setState(() => _sincronizando = true);
    try {
      await _sincronizar();
      if (mounted) _aviso('Dados sincronizados com sucesso.');
    } catch (e) {
      debugPrint('Erro ao sincronizar tudo de novo: $e');
      if (mounted) {
        _aviso('Não foi possível sincronizar agora. Verifique a internet e '
            'tente de novo.');
      }
    } finally {
      if (mounted) setState(() => _sincronizando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const laranja = Color(0xFFF75E38);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20.0, 20.0, 20.0, 0.0),
      child: SizedBox(
        width: double.infinity,
        height: 40.0,
        child: OutlinedButton.icon(
          onPressed: _sincronizando ? null : _aoTocar,
          style: OutlinedButton.styleFrom(
            foregroundColor: laranja,
            side: const BorderSide(color: laranja, width: 1.5),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12.0)),
          ),
          icon: _sincronizando
              ? const SizedBox(
                  width: 15.0,
                  height: 15.0,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.0, color: laranja))
              : const Icon(Icons.sync_rounded, size: 17.0),
          label: Text(
            _sincronizando ? 'Sincronizando…' : 'Sincronizar tudo de novo',
            style: GoogleFonts.readexPro(
                fontSize: 14.0, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
