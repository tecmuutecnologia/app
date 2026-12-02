/// Regras puras do histórico de partos do prontuário.
///
/// Fontes: a ação "Parto" (gravada a cada parto lançado) e, para os partos
/// antigos, os filhotes cujo campo "mãe" (`vaca`, texto) bate com a vaca.
/// Desenho: docs/superpowers/specs/2026-12-01-historico-partos-design.md
library;

enum SexoFilhote { femea, macho }

/// Sexo pelo grupo do filhote (o grupo muda com a idade, o sexo não).
SexoFilhote? sexoDoGrupo(String? grupo) => switch (grupo) {
      'Bezerras' || 'Novilhas' || 'Novilha' || 'Vacas' => SexoFilhote.femea,
      'Bezerros' || 'Touros' => SexoFilhote.macho,
      _ => null,
    };

/// A seção "Partos" só existe para fêmeas.
bool mostraPartos(String? grupo) =>
    const {'Vacas', 'Novilhas', 'Novilha', 'Bezerras'}.contains(grupo);

String _norm(String s) => s.trim().toLowerCase();

/// O filhote guarda a mãe como texto, montado no lançamento do parto:
/// "Nome - Brinco" com os dois, senão só o brinco ou só o nome.
bool filhoteEhDaMae({
  required String? vacaDoFilhote,
  required String nomeMae,
  required int brincoMae,
}) {
  final vaca = _norm(vacaDoFilhote ?? '');
  if (vaca.isEmpty) return false;
  final nome = nomeMae.trim();
  final brinco = brincoMae > 0 ? '$brincoMae' : '';
  final esperado = nome.isNotEmpty && brinco.isNotEmpty
      ? '$nome - $brinco'
      : (brinco.isNotEmpty ? brinco : nome);
  if (esperado.isNotEmpty && vaca == _norm(esperado)) return true;
  // Vaca sem brinco: o lançamento grava o brinco "-1" (ou "0") mesmo assim,
  // ficando "Nome - -1" no filhote.
  return nome.isNotEmpty &&
      brinco.isEmpty &&
      (vaca == _norm('$nome - $brincoMae') ||
          vaca == _norm('$nome - -1') ||
          vaca == _norm('$nome - 0'));
}

class PartoHistorico {
  const PartoHistorico({
    required this.data,
    required this.dtTexto,
    required this.filhoteNome,
    required this.filhoteBrinco,
    required this.sexo,
    required this.origem,
    this.filhoteUidAnimalOffline,
    this.filhoteFirestoreId,
    this.recuperado = false,
  });

  final DateTime? data;
  final String dtTexto;
  final String filhoteNome;

  /// 0 (ou negativo) = sem brinco.
  final int filhoteBrinco;
  final SexoFilhote? sexo;

  /// Touro ou sêmen da inseminação que gerou o parto.
  final String origem;
  final String? filhoteUidAnimalOffline;
  final String? filhoteFirestoreId;

  /// Veio do cadastro do filhote (parto anterior à ação "Parto").
  final bool recuperado;

  bool get temFilhote =>
      filhoteNome.trim().isNotEmpty ||
      filhoteBrinco > 0 ||
      (filhoteUidAnimalOffline ?? '').isNotEmpty ||
      (filhoteFirestoreId ?? '').isNotEmpty;

  String get titulo {
    final nome = filhoteNome.trim();
    if (nome.isNotEmpty && filhoteBrinco > 0) return '$nome - $filhoteBrinco';
    if (nome.isNotEmpty) return nome;
    if (filhoteBrinco > 0) return 'Brinco $filhoteBrinco';
    return 'Filhote não cadastrado';
  }
}

/// Junta registrados e recuperados (sem repetir filhote já ligado por ação),
/// mais recente primeiro; sem data no fim.
List<PartoHistorico> montarHistorico({
  required List<PartoHistorico> registrados,
  required List<PartoHistorico> recuperados,
}) {
  final ligados = {
    for (final p in registrados) ...[
      if ((p.filhoteUidAnimalOffline ?? '').isNotEmpty)
        p.filhoteUidAnimalOffline!,
      if ((p.filhoteFirestoreId ?? '').isNotEmpty) p.filhoteFirestoreId!,
    ],
  };
  final todos = [
    ...registrados,
    for (final p in recuperados)
      if (!ligados.contains(p.filhoteUidAnimalOffline) &&
          !ligados.contains(p.filhoteFirestoreId))
        p,
  ];
  todos.sort((a, b) {
    if (a.data == null) return b.data == null ? 0 : 1;
    if (b.data == null) return -1;
    return b.data!.compareTo(a.data!);
  });
  return todos;
}

class ResumoPartos {
  const ResumoPartos(
      {required this.partos, required this.bezerras, required this.bezerros});

  final int partos;
  final int bezerras;
  final int bezerros;

  String get texto => '${_n(partos, 'parto', 'partos')} · '
      '${_n(bezerras, 'bezerra', 'bezerras')} · '
      '${_n(bezerros, 'bezerro', 'bezerros')}';

  static String _n(int n, String um, String varios) =>
      '$n ${n == 1 ? um : varios}';
}

ResumoPartos resumirPartos(List<PartoHistorico> partos) => ResumoPartos(
      partos: partos.length,
      bezerras: partos.where((p) => p.sexo == SexoFilhote.femea).length,
      bezerros: partos.where((p) => p.sexo == SexoFilhote.macho).length,
    );

/// Bezerras e bezerros por ano (para o gráfico); só partos com data e sexo.
Map<int, ({int bezerras, int bezerros})> partosPorAno(
    List<PartoHistorico> partos) {
  final m = <int, ({int bezerras, int bezerros})>{};
  for (final p in partos) {
    if (p.data == null || p.sexo == null) continue;
    final atual = m[p.data!.year] ?? (bezerras: 0, bezerros: 0);
    m[p.data!.year] = p.sexo == SexoFilhote.femea
        ? (bezerras: atual.bezerras + 1, bezerros: atual.bezerros)
        : (bezerras: atual.bezerras, bezerros: atual.bezerros + 1);
  }
  return m;
}
