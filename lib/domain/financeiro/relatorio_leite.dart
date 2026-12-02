/// Regras puras do "Relatório Leite": conversão dos valores gravados como
/// texto, filtro por período e o resumo da produção. Tela e PDF usam as
/// mesmas funções.
/// Desenho: docs/superpowers/specs/2026-12-01-relatorio-leite-periodo-pdf-design.md
library;

import 'package:intl/intl.dart';

import 'relatorio_vendas.dart';

final _milhar = NumberFormat.decimalPattern('pt_BR');

/// Litros no padrão brasileiro: `6.000 L`.
String formatarLitros(num litros) => '${_milhar.format(litros)} L';

/// Valor gravado como texto no relatório de leite.
///
/// Os campos de dinheiro vêm formatados (`R$ 15.000,00`, às vezes com espaço
/// não separável, e o líquido pode ser `-R$ 1.000,00`); preço/L e despesas
/// vêm de `double.toString` (`2.5`). Com `R$` ou vírgula é formato
/// brasileiro; senão, ponto decimal. Vazio ou inválido é `null` — nunca zero,
/// para não puxar somas e médias para baixo.
double? valorDeTexto(String? texto) {
  var t = (texto ?? '').replaceAll(RegExp(r'\s'), '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  final negativo = t.contains('-');
  final brasileiro = t.contains('R\$') || t.contains(',');
  t = t.replaceAll('R\$', '').replaceAll('-', '');
  if (brasileiro) t = t.replaceAll('.', '').replaceAll(',', '.');
  final v = double.tryParse(t);
  // "NaN"/infinito: custo/L gravado com litros zerados — não é um valor.
  if (v == null || !v.isFinite) return null;
  return negativo ? -v : v;
}

/// Um relatório mensal já convertido (valores-texto viram número ou null).
class LinhaLeite {
  const LinhaLeite({
    required this.id,
    required this.data,
    required this.dtTexto,
    required this.vacasLactacao,
    required this.litrosMes,
    required this.litrosDia,
    this.precoLitro,
    this.recebido,
    this.despesas,
    this.liquido,
    this.custoLitro,
  });

  final String id;
  final DateTime? data;
  final String dtTexto;
  final int vacasLactacao;
  final int litrosMes;
  final int litrosDia;
  final double? precoLitro;
  final double? recebido;
  final double? despesas;
  final double? liquido;
  final double? custoLitro;
}

List<LinhaLeite> leiteNoPeriodo(List<LinhaLeite> linhas, PeriodoVendas p) => [
      for (final l in linhas)
        if (p.contem(l.data)) l
    ];

class ResumoLeite {
  const ResumoLeite({
    required this.relatorios,
    required this.litros,
    required this.recebido,
    required this.liquido,
    required this.despesas,
    required this.mediaLitrosDia,
    required this.precoMedio,
    required this.custoMedio,
  });

  final int relatorios;
  final int litros;
  final double recebido;
  final double liquido;
  final double despesas;

  /// Médias simples entre os relatórios que têm o valor; `null` sem nenhum.
  final double? mediaLitrosDia;
  final double? precoMedio;
  final double? custoMedio;
}

double? _media(Iterable<double> valores) {
  final l = valores.toList();
  return l.isEmpty ? null : l.reduce((a, b) => a + b) / l.length;
}

double _soma(Iterable<double?> valores) =>
    valores.whereType<double>().fold(0.0, (s, v) => s + v);

ResumoLeite resumirLeite(List<LinhaLeite> linhas) => ResumoLeite(
      relatorios: linhas.length,
      litros: linhas.fold(0, (s, l) => s + l.litrosMes),
      recebido: _soma(linhas.map((l) => l.recebido)),
      liquido: _soma(linhas.map((l) => l.liquido)),
      despesas: _soma(linhas.map((l) => l.despesas)),
      mediaLitrosDia: _media(
          linhas.where((l) => l.litrosDia > 0).map((l) => l.litrosDia * 1.0)),
      // Preço 0 = campo não preenchido no formulário: não puxa a média.
      precoMedio: _media(linhas
          .map((l) => l.precoLitro)
          .whereType<double>()
          .where((p) => p > 0)),
      custoMedio: _media(linhas.map((l) => l.custoLitro).whereType<double>()),
    );
