import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/core/sync/marca_sync.dart';

void main() {
  group('marcaApos', () {
    final atual = DateTime.utc(2026, 11, 20, 10);

    test(
        'avança para o lastModified mais recente que chegou (hora do servidor)',
        () {
      expect(
        marcaApos(atual: atual, lastModifiedRecebidos: [
          DateTime.utc(2026, 11, 25, 8),
          null,
          DateTime.utc(2026, 12, 1, 9, 30),
        ]),
        DateTime.utc(2026, 12, 1, 9, 30),
      );
    });

    test(
        'nada chegou: a marca fica onde estava (não usa o relógio do aparelho)',
        () {
      expect(marcaApos(atual: atual, lastModifiedRecebidos: const []), atual);
      expect(
          marcaApos(atual: atual, lastModifiedRecebidos: const [null]), atual);
    });

    test('nunca recua (documento antigo reenviado pelo cache)', () {
      expect(
        marcaApos(
            atual: atual, lastModifiedRecebidos: [DateTime.utc(2026, 11, 1)]),
        atual,
      );
    });

    test('sem marca anterior', () {
      expect(
          marcaApos(
              atual: null, lastModifiedRecebidos: [DateTime.utc(2026, 11, 1)]),
          DateTime.utc(2026, 11, 1));
      expect(marcaApos(atual: null, lastModifiedRecebidos: const []), isNull);
    });

    test('compara em UTC', () {
      final local = DateTime(2026, 12, 1, 12);
      expect(marcaApos(atual: null, lastModifiedRecebidos: [local])!.isUtc,
          isTrue);
    });
  });

  group('precisaRessincronizar', () {
    final agora = DateTime.utc(2026, 12, 3, 12);

    test('mais de 7 dias sem falar com o servidor', () {
      expect(
          precisaRessincronizar(
              ultimoPullServidor: agora.subtract(const Duration(days: 8)),
              agora: agora),
          isTrue);
    });

    test('dentro de 7 dias não precisa', () {
      expect(
          precisaRessincronizar(
              ultimoPullServidor: agora.subtract(const Duration(days: 6)),
              agora: agora),
          isFalse);
    });

    test('sem registro (instalação que já existia): não força o download', () {
      expect(precisaRessincronizar(ultimoPullServidor: null, agora: agora),
          isFalse);
    });

    test('registro "no futuro" (relógio errado) não força', () {
      expect(
          precisaRessincronizar(
              ultimoPullServidor: agora.add(const Duration(days: 30)),
              agora: agora),
          isFalse);
    });
  });
}
