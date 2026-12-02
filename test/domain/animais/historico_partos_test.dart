import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/domain/animais/historico_partos.dart';

PartoHistorico parto({
  DateTime? data,
  SexoFilhote? sexo,
  String nome = '',
  int brinco = 0,
  String? uid,
  bool recuperado = false,
}) =>
    PartoHistorico(
      data: data,
      dtTexto: '',
      filhoteNome: nome,
      filhoteBrinco: brinco,
      sexo: sexo,
      origem: '',
      filhoteUidAnimalOffline: uid,
      recuperado: recuperado,
    );

void main() {
  group('filhoteEhDaMae', () {
    test('mesma regra de gravação do campo "vaca"', () {
      expect(
          filhoteEhDaMae(
              vacaDoFilhote: 'Mimosa - 12', nomeMae: 'Mimosa', brincoMae: 12),
          isTrue);
      expect(
          filhoteEhDaMae(
              vacaDoFilhote: ' mimosa - 12 ', nomeMae: 'Mimosa', brincoMae: 12),
          isTrue);
      expect(filhoteEhDaMae(vacaDoFilhote: '12', nomeMae: '', brincoMae: 12),
          isTrue);
      expect(
          filhoteEhDaMae(
              vacaDoFilhote: 'Mimosa', nomeMae: 'Mimosa', brincoMae: -1),
          isTrue);
    });

    test('mãe sem brinco gravada como "Nome - -1" (formato do lançamento)',
        () {
      expect(
          filhoteEhDaMae(
              vacaDoFilhote: 'Star - -1', nomeMae: 'Star', brincoMae: -1),
          isTrue);
      expect(
          filhoteEhDaMae(
              vacaDoFilhote: 'Star - 0', nomeMae: 'Star', brincoMae: 0),
          isTrue);
    });

    test('outra vaca ou vazio não casa', () {
      expect(
          filhoteEhDaMae(
              vacaDoFilhote: 'Mimosa - 13', nomeMae: 'Mimosa', brincoMae: 12),
          isFalse);
      expect(
          filhoteEhDaMae(vacaDoFilhote: null, nomeMae: 'Mimosa', brincoMae: 12),
          isFalse);
      expect(filhoteEhDaMae(vacaDoFilhote: '', nomeMae: '', brincoMae: 0),
          isFalse);
    });
  });

  test('sexoDoGrupo', () {
    expect(sexoDoGrupo('Bezerras'), SexoFilhote.femea);
    expect(sexoDoGrupo('Novilhas'), SexoFilhote.femea);
    expect(sexoDoGrupo('Vacas'), SexoFilhote.femea);
    expect(sexoDoGrupo('Bezerros'), SexoFilhote.macho);
    expect(sexoDoGrupo('Touros'), SexoFilhote.macho);
    expect(sexoDoGrupo('Sêmens'), isNull);
  });

  test('mostraPartos só para fêmeas', () {
    for (final g in ['Vacas', 'Novilhas', 'Novilha', 'Bezerras']) {
      expect(mostraPartos(g), isTrue, reason: g);
    }
    expect(mostraPartos('Bezerros'), isFalse);
    expect(mostraPartos('Touros'), isFalse);
  });

  group('PartoHistorico.titulo', () {
    test('nome e brinco', () {
      expect(parto(nome: 'Mimosa', brinco: 2310).titulo, 'Mimosa - 2310');
      expect(parto(nome: 'Mimosa').titulo, 'Mimosa');
      expect(parto(brinco: 1990).titulo, 'Brinco 1990');
      expect(parto().titulo, 'Filhote não cadastrado');
    });
  });

  group('montarHistorico', () {
    test('recuperado já ligado por ação não aparece em dobro', () {
      final h = montarHistorico(
        registrados: [parto(data: DateTime(2026, 12, 1), uid: 'a')],
        recuperados: [
          parto(data: DateTime(2026, 12, 1), uid: 'a', recuperado: true),
          parto(data: DateTime(2024, 10, 20), uid: 'b', recuperado: true),
        ],
      );
      expect(h.length, 2);
      expect(h.where((p) => p.recuperado).single.filhoteUidAnimalOffline, 'b');
    });

    test('mais recente primeiro, sem data no fim', () {
      final h = montarHistorico(registrados: [
        parto(data: DateTime(2024, 1, 1)),
        parto(),
        parto(data: DateTime(2026, 1, 1)),
      ], recuperados: const []);
      expect(h.map((p) => p.data?.year), [2026, 2024, null]);
    });
  });

  group('resumirPartos', () {
    test('conta partos, bezerras e bezerros', () {
      final r = resumirPartos([
        parto(sexo: SexoFilhote.femea),
        parto(sexo: SexoFilhote.femea),
        parto(sexo: SexoFilhote.macho),
        parto(),
      ]);
      expect(r.partos, 4);
      expect(r.bezerras, 2);
      expect(r.bezerros, 1);
      expect(r.texto, '4 partos · 2 bezerras · 1 bezerro');
    });

    test('singular', () {
      expect(resumirPartos([parto(sexo: SexoFilhote.femea)]).texto,
          '1 parto · 1 bezerra · 0 bezerros');
    });
  });

  test('partosPorAno: só com data e sexo', () {
    final m = partosPorAno([
      parto(data: DateTime(2025, 3, 1), sexo: SexoFilhote.femea),
      parto(data: DateTime(2025, 9, 1), sexo: SexoFilhote.macho),
      parto(data: DateTime(2026, 1, 1), sexo: SexoFilhote.femea),
      parto(data: DateTime(2026, 2, 1)),
      parto(sexo: SexoFilhote.femea),
    ]);
    expect(m.keys.toList()..sort(), [2025, 2026]);
    expect(m[2025], (bezerras: 1, bezerros: 1));
    expect(m[2026], (bezerras: 1, bezerros: 0));
  });
}
