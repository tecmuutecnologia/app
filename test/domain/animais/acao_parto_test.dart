import 'package:flutter_test/flutter_test.dart';
import 'package:tecmuu/data/objectbox/entities/acao_entity.dart';
import 'package:tecmuu/domain/animais/acao_parto.dart';

void main() {
  final agora = DateTime(2026, 12, 1, 21, 30);

  test('com filhote: grava data, origem e os dados do filhote', () {
    final a = acaoDeParto(
      tecnicoPath: 'tecnico/t',
      animalPath: 'tecnico/t/animaisProdutores/vaca1',
      propriedadePath: 'tecnico/t/propriedades/p',
      nomeMae: 'Mimosa',
      dtParto: '01/12/2026',
      origem: 'Holstein X',
      agora: agora,
      filhoteUid: 'uid-bezerra',
      filhoteNome: 'Estrela',
      filhoteBrinco: 2310,
      filhoteSexo: 'Bezerras',
    );
    expect(a.acao, 'Parto');
    expect(a.parentPath, 'tecnico/t');
    expect(
        a.uidAnimalAnimaisProdutoresPath, 'tecnico/t/animaisProdutores/vaca1');
    expect(a.uidAnimalOffline, isNull);
    expect(a.uidPropriedadePath, 'tecnico/t/propriedades/p');
    expect(a.dataVisita, '01/12/2026');
    expect(a.dataDaAcao, agora);
    expect(a.dtParto, '01/12/2026');
    expect(a.touroInseminacao, 'Holstein X');
    expect(a.filhoteUidAnimalOffline, 'uid-bezerra');
    expect(a.filhoteNome, 'Estrela');
    expect(a.filhoteBrinco, 2310);
    expect(a.filhoteSexo, 'Bezerras');
  });

  test('sem filhote e mãe ainda offline', () {
    final a = acaoDeParto(
      tecnicoPath: 'tecnico/t',
      animalUidOffline: 'uid-vaca',
      nomeMae: 'Mimosa',
      dtParto: '01/12/2026',
      origem: '',
      agora: agora,
    );
    expect(a.uidAnimalAnimaisProdutoresPath, isNull);
    expect(a.uidAnimalOffline, 'uid-vaca');
    expect(a.filhoteUidAnimalOffline, isNull);
    expect(a.filhoteBrinco, 0);
  });

  test('campos novos vão e voltam do Firestore', () {
    final a = acaoDeParto(
      tecnicoPath: 'tecnico/t',
      animalPath: 'tecnico/t/animaisProdutores/vaca1',
      nomeMae: 'Mimosa',
      dtParto: '01/12/2026',
      origem: 'Faísca',
      agora: agora,
      filhoteUid: 'uid-b',
      filhoteNome: 'Estrela',
      filhoteBrinco: 7,
      filhoteSexo: 'Bezerros',
    );
    // dataDaAcao vai como Timestamp no Firestore; fora do escopo aqui.
    final mapa = a.toFirestore()..remove('dataDaAcao');
    expect(mapa['dtParto'], '01/12/2026');
    expect(mapa['filhoteUidAnimalOffline'], 'uid-b');
    expect(mapa['filhoteNome'], 'Estrela');
    expect(mapa['filhoteBrinco'], 7);
    expect(mapa['filhoteSexo'], 'Bezerros');

    final volta = AcaoEntity.fromFirestore(
        {...mapa, 'acao': 'Parto'}, 'doc1', 'tecnico/t');
    expect(volta.dtParto, '01/12/2026');
    expect(volta.filhoteUidAnimalOffline, 'uid-b');
    expect(volta.filhoteNome, 'Estrela');
    expect(volta.filhoteBrinco, 7);
    expect(volta.filhoteSexo, 'Bezerros');
  });
}
