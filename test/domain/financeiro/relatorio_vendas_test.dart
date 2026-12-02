import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/domain/financeiro/relatorio_vendas.dart';
import 'package:tecmuu/domain/financeiro/vendas_por_mes.dart';

VendaResumo venda(DateTime? data, double valor, {String categoria = ''}) =>
    VendaResumo(
      id: '$data$valor$categoria',
      titulo: 'x',
      data: data,
      dtTexto: '',
      valor: valor,
      categoria: categoria,
    );

void main() {
  group('periodoDoAtalho', () {
    test('este mês: do dia 1 ao último dia do mês', () {
      final p =
          periodoDoAtalho(AtalhoPeriodo.esteMes, DateTime(2026, 12, 1, 21));
      expect(p.inicio, DateTime(2026, 12, 1));
      expect(p.fim, DateTime(2026, 12, 31));
    });

    test('mês passado em janeiro é dezembro do ano anterior', () {
      final p =
          periodoDoAtalho(AtalhoPeriodo.mesPassado, DateTime(2026, 1, 15));
      expect(p.inicio, DateTime(2025, 12, 1));
      expect(p.fim, DateTime(2025, 12, 31));
    });

    test('este ano: 01/01 a 31/12', () {
      final p = periodoDoAtalho(AtalhoPeriodo.esteAno, DateTime(2026, 12, 1));
      expect(p.inicio, DateTime(2026, 1, 1));
      expect(p.fim, DateTime(2026, 12, 31));
    });

    test('tudo', () {
      final p = periodoDoAtalho(AtalhoPeriodo.tudo, DateTime(2026, 12, 1));
      expect(p.ehTudo, isTrue);
      expect(p.descricao, 'Todas as vendas');
    });

    test('personalizado não tem atalho', () {
      expect(() => periodoDoAtalho(AtalhoPeriodo.personalizado, DateTime(2026)),
          throwsArgumentError);
    });
  });

  group('PeriodoVendas.contem', () {
    final dez = PeriodoVendas(DateTime(2026, 12, 1), DateTime(2026, 12, 31));

    test('limites inclusivos, mesmo com hora', () {
      expect(dez.contem(DateTime(2026, 12, 1)), isTrue);
      expect(dez.contem(DateTime(2026, 12, 31, 23, 59)), isTrue);
      expect(dez.contem(DateTime(2026, 11, 30)), isFalse);
      expect(dez.contem(DateTime(2027, 1, 1)), isFalse);
    });

    test('sem data: fora de período com datas, dentro de "tudo"', () {
      expect(dez.contem(null), isFalse);
      expect(const PeriodoVendas.tudo().contem(null), isTrue);
    });

    test('descrição do intervalo', () {
      expect(
          PeriodoVendas(DateTime(2026, 1, 1), DateTime(2026, 12, 31)).descricao,
          '01/01/2026 a 31/12/2026');
    });
  });

  test('vendasNoPeriodo: venda sem data só entra em "tudo"', () {
    final vendas = [venda(DateTime(2026, 12, 5), 10), venda(null, 20)];
    final mes = periodoDoAtalho(AtalhoPeriodo.esteMes, DateTime(2026, 12, 1));
    expect(vendasNoPeriodo(vendas, mes).map((v) => v.valor), [10]);
    expect(vendasNoPeriodo(vendas, const PeriodoVendas.tudo()).length, 2);
  });

  group('resumirVendas', () {
    test('quantidade, total, média e por categoria', () {
      final r = resumirVendas([
        venda(DateTime(2026, 12, 1), 3500, categoria: 'Novilhas'),
        venda(DateTime(2026, 11, 23), 3500, categoria: 'Vacas'),
        venda(DateTime(2026, 11, 2), 1000, categoria: 'Vacas'),
      ]);
      expect(r.quantidade, 3);
      expect(r.total, 8000);
      expect(r.media, closeTo(2666.67, 0.01));
      expect(r.porCategoria['Vacas'], (quantidade: 2, total: 4500.0));
      expect(r.porCategoria['Novilhas'], (quantidade: 1, total: 3500.0));
    });

    test('sem vendas: tudo zero', () {
      final r = resumirVendas(const []);
      expect(r.quantidade, 0);
      expect(r.total, 0);
      expect(r.media, 0);
      expect(r.porCategoria, isEmpty);
    });

    test('categoria vazia vira "Sem categoria"', () {
      final r = resumirVendas([venda(DateTime(2026, 1, 1), 5)]);
      expect(r.porCategoria.keys, ['Sem categoria']);
    });
  });

  test('descricaoPeriodo: texto próprio para "tudo"', () {
    expect(
        descricaoPeriodo(const PeriodoVendas.tudo(),
            tudo: 'Todos os relatórios'),
        'Todos os relatórios');
    expect(
        descricaoPeriodo(
            PeriodoVendas(DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
            tudo: 'x'),
        '01/01/2026 a 31/12/2026');
  });
}
