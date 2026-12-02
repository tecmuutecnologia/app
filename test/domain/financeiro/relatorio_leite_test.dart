import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/domain/financeiro/relatorio_leite.dart';
import 'package:tecmuu/domain/financeiro/relatorio_vendas.dart';

LinhaLeite linha({
  DateTime? data,
  int litrosMes = 0,
  int litrosDia = 0,
  double? preco,
  double? recebido,
  double? despesas,
  double? liquido,
  double? custo,
}) =>
    LinhaLeite(
      id: '$data$litrosMes',
      data: data,
      dtTexto: '',
      vacasLactacao: 10,
      litrosMes: litrosMes,
      litrosDia: litrosDia,
      precoLitro: preco,
      recebido: recebido,
      despesas: despesas,
      liquido: liquido,
      custoLitro: custo,
    );

void main() {
  group('valorDeTexto', () {
    test('moeda brasileira, com espaço comum ou não separável', () {
      expect(valorDeTexto('R\$ 15.000,00'), 15000);
      expect(valorDeTexto('R\$ 15.000,00'), 15000);
      expect(valorDeTexto('R\$ 0,25'), 0.25);
    });

    test('negativo antes ou depois do R\$', () {
      expect(valorDeTexto('-R\$ 1.000,00'), -1000);
      expect(valorDeTexto('R\$ -1.000,00'), -1000);
    });

    test('número com ponto decimal (double.toString)', () {
      expect(valorDeTexto('2.5'), 2.5);
      expect(valorDeTexto('1500.0'), 1500);
    });

    test('NaN e infinito (custo/L com litros zerados) são null', () {
      expect(valorDeTexto('NaN'), isNull);
      expect(valorDeTexto('R\$ ∞'), isNull);
      expect(valorDeTexto('Infinity'), isNull);
    });

    test('vazio ou inválido é null', () {
      expect(valorDeTexto(''), isNull);
      expect(valorDeTexto(null), isNull);
      expect(valorDeTexto('abc'), isNull);
    });
  });

  group('resumirLeite', () {
    test('somas e médias só com valores presentes', () {
      final r = resumirLeite([
        linha(
            data: DateTime(2026, 11, 17),
            litrosMes: 6000,
            litrosDia: 200,
            preco: 2.5,
            recebido: 15000,
            despesas: 1500,
            liquido: 13500,
            custo: 0.25),
        linha(
            data: DateTime(2026, 10, 17),
            litrosMes: 3000,
            litrosDia: 100,
            preco: 3.0,
            recebido: 9000,
            liquido: -500),
      ]);
      expect(r.relatorios, 2);
      expect(r.litros, 9000);
      expect(r.recebido, 24000);
      expect(r.liquido, 13000);
      expect(r.despesas, 1500);
      expect(r.mediaLitrosDia, 150);
      expect(r.precoMedio, 2.75);
      expect(r.custoMedio, 0.25);
    });

    test('sem relatórios: zeros e médias nulas', () {
      final r = resumirLeite(const []);
      expect(r.relatorios, 0);
      expect(r.litros, 0);
      expect(r.recebido, 0);
      expect(r.mediaLitrosDia, isNull);
      expect(r.precoMedio, isNull);
      expect(r.custoMedio, isNull);
    });

    test('preço zero (campo não preenchido) não entra na média', () {
      final r = resumirLeite([
        linha(data: DateTime(2026, 1, 1), preco: 0),
        linha(data: DateTime(2026, 2, 1), preco: 2.4),
      ]);
      expect(r.precoMedio, 2.4);
    });

    test('L/dia zero não entra na média', () {
      final r = resumirLeite([
        linha(data: DateTime(2026, 1, 1), litrosDia: 0),
        linha(data: DateTime(2026, 2, 1), litrosDia: 120),
      ]);
      expect(r.mediaLitrosDia, 120);
    });
  });

  test('leiteNoPeriodo: sem data só em "tudo"', () {
    final linhas = [linha(data: DateTime(2026, 11, 17)), linha()];
    final ano = PeriodoVendas(DateTime(2026), DateTime(2026, 12, 31));
    expect(leiteNoPeriodo(linhas, ano).length, 1);
    expect(leiteNoPeriodo(linhas, const PeriodoVendas.tudo()).length, 2);
  });
}
