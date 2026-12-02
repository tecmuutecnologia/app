/// Regras puras do "Relatório Vendas Animais": período, filtro e resumo.
/// A tela e o PDF usam as mesmas funções, então sempre batem.
library;

import 'package:intl/intl.dart';

import 'vendas_por_mes.dart';

enum AtalhoPeriodo { esteMes, mesPassado, esteAno, tudo, personalizado }

DateTime _dia(DateTime d) => DateTime(d.year, d.month, d.day);

/// Intervalo de datas, inclusivo nas duas pontas. Sem datas = "tudo".
class PeriodoVendas {
  const PeriodoVendas.tudo()
      : inicio = null,
        fim = null;

  PeriodoVendas(DateTime inicio, DateTime fim)
      : inicio = _dia(inicio),
        fim = _dia(fim);

  final DateTime? inicio;
  final DateTime? fim;

  bool get ehTudo => inicio == null;

  /// Venda sem data válida só entra em "tudo".
  bool contem(DateTime? data) {
    if (ehTudo) return true;
    if (data == null) return false;
    final d = _dia(data);
    return !d.isBefore(inicio!) && !d.isAfter(fim!);
  }

  String get descricao {
    if (ehTudo) return 'Todas as vendas';
    final f = DateFormat('dd/MM/yyyy');
    return '${f.format(inicio!)} a ${f.format(fim!)}';
  }
}

/// Descrição do período com um texto próprio para "tudo" (o relatório de
/// leite não fala em "vendas").
String descricaoPeriodo(PeriodoVendas p, {required String tudo}) =>
    p.ehTudo ? tudo : p.descricao;

/// Período de cada atalho a partir de [hoje]. `personalizado` não tem
/// atalho: vem do seletor de datas.
PeriodoVendas periodoDoAtalho(AtalhoPeriodo atalho, DateTime hoje) =>
    switch (atalho) {
      // Dia 0 do mês seguinte = último dia do mês.
      AtalhoPeriodo.esteMes => PeriodoVendas(DateTime(hoje.year, hoje.month),
          DateTime(hoje.year, hoje.month + 1, 0)),
      AtalhoPeriodo.mesPassado => PeriodoVendas(
          DateTime(hoje.year, hoje.month - 1),
          DateTime(hoje.year, hoje.month, 0)),
      AtalhoPeriodo.esteAno =>
        PeriodoVendas(DateTime(hoje.year), DateTime(hoje.year, 12, 31)),
      AtalhoPeriodo.tudo => const PeriodoVendas.tudo(),
      AtalhoPeriodo.personalizado =>
        throw ArgumentError('Período personalizado vem do seletor de datas.'),
    };

List<VendaResumo> vendasNoPeriodo(
        List<VendaResumo> vendas, PeriodoVendas periodo) =>
    [
      for (final v in vendas)
        if (periodo.contem(v.data)) v
    ];

const String kSemCategoria = 'Sem categoria';

class ResumoVendas {
  const ResumoVendas({
    required this.quantidade,
    required this.total,
    required this.media,
    required this.porCategoria,
  });

  final int quantidade;
  final double total;
  final double media;
  final Map<String, ({int quantidade, double total})> porCategoria;
}

ResumoVendas resumirVendas(List<VendaResumo> vendas) {
  final porCategoria = <String, ({int quantidade, double total})>{};
  var total = 0.0;
  for (final v in vendas) {
    total += v.valor;
    final cat = v.categoria.trim().isEmpty ? kSemCategoria : v.categoria;
    final atual = porCategoria[cat] ?? (quantidade: 0, total: 0.0);
    porCategoria[cat] =
        (quantidade: atual.quantidade + 1, total: atual.total + v.valor);
  }
  return ResumoVendas(
    quantidade: vendas.length,
    total: total,
    media: vendas.isEmpty ? 0 : total / vendas.length,
    porCategoria: porCategoria,
  );
}
