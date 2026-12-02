/// Monta o histórico de partos de uma vaca a partir do ObjectBox: as ações
/// "Parto" dela e os filhotes antigos cujo campo "mãe" bate com ela.
/// Desenho: docs/superpowers/specs/2026-12-01-historico-partos-design.md
library;

import 'package:rxdart/rxdart.dart';

import '/data/objectbox/entities/acao_entity.dart';
import '/data/objectbox/entities/animal_entity.dart';
import '/data/objectbox/repositories/acao_repository.dart';
import '/data/objectbox/repositories/animal_repository.dart';
import '/domain/animais/historico_partos.dart';
import '/domain/financeiro/data_relatorio.dart' show dataDoRelatorio;

/// Parto registrado pela ação "Parto" (daqui para frente). [filhote] é o
/// animal localizado por `filhoteDaAcao` — dá o firestoreId, que existe em
/// qualquer aparelho (o `uidAnimalOffline` só no que cadastrou o filhote).
PartoHistorico partoDaAcao(AcaoEntity a, {AnimalEntity? filhote}) {
  final dt = (a.dtParto ?? '').isNotEmpty ? a.dtParto! : (a.dataVisita ?? '');
  return PartoHistorico(
    data: dataDoRelatorio(dt),
    dtTexto: dt,
    filhoteNome: a.filhoteNome ?? '',
    filhoteBrinco: a.filhoteBrinco,
    sexo: sexoDoGrupo(a.filhoteSexo),
    origem: a.touroInseminacao ?? '',
    filhoteUidAnimalOffline: a.filhoteUidAnimalOffline,
    filhoteFirestoreId: filhote?.firestoreId,
  );
}

String _n(String? s) => (s ?? '').trim().toLowerCase();

/// O filhote da ação entre os animais da propriedade: pelo uid local (mesmo
/// aparelho) ou por nome + brinco + nascimento = data do parto (o lançamento
/// grava `dtNascimento` igual à data do parto) — outro aparelho, produtor ou
/// depois de um novo download, onde o uid local não existe.
AnimalEntity? filhoteDaAcao(AcaoEntity a, List<AnimalEntity> animais) {
  final uid = a.filhoteUidAnimalOffline ?? '';
  if (uid.isNotEmpty) {
    for (final f in animais) {
      if (f.uidAnimalOffline == uid) return f;
    }
  }
  final nome = _n(a.filhoteNome);
  final dt = (a.dtParto ?? '').trim();
  if ((nome.isEmpty && a.filhoteBrinco <= 0) || dt.isEmpty) return null;
  for (final f in animais) {
    if (_n(f.nomeAnimal) == nome &&
        (a.filhoteBrinco <= 0 || f.brincoAnimal == a.filhoteBrinco) &&
        (f.dtNascimento ?? '').trim() == dt) {
      return f;
    }
  }
  return null;
}

/// Histórico da [mae] a partir das ações "Parto" dela e dos animais da
/// propriedade (puro: o stream abaixo só alimenta esta função).
List<PartoHistorico> historicoDe({
  required AnimalEntity mae,
  required List<AcaoEntity> acoes,
  required List<AnimalEntity> animais,
}) {
  final vivos = [
    for (final f in animais)
      // A própria mãe não é filhote (id 0 = ainda não gravado no banco).
      if (!f.isDeleted && !identical(f, mae) && (mae.id == 0 || f.id != mae.id))
        f
  ];
  return montarHistorico(
    registrados: [
      for (final a in acoes) partoDaAcao(a, filhote: filhoteDaAcao(a, vivos)),
    ],
    recuperados: [
      for (final f in vivos)
        if (filhoteEhDaMae(
            vacaDoFilhote: f.vaca,
            nomeMae: mae.nomeAnimal ?? '',
            brincoMae: mae.brincoAnimal))
          partoDoFilhote(f),
    ],
  );
}

/// Parto antigo, recuperado do cadastro do filhote.
PartoHistorico partoDoFilhote(AnimalEntity f) => PartoHistorico(
      data: dataDoRelatorio(f.dtNascimento),
      dtTexto: f.dtNascimento ?? '',
      filhoteNome: f.nomeAnimal ?? '',
      filhoteBrinco: f.brincoAnimal,
      sexo: sexoDoGrupo(f.grupoAnimal),
      origem: f.touro ?? '',
      filhoteUidAnimalOffline: f.uidAnimalOffline,
      filhoteFirestoreId: f.firestoreId,
      recuperado: true,
    );

/// Histórico ao vivo: muda quando entra uma ação "Parto" ou um animal da
/// propriedade é criado/alterado.
/// [maePath] é o caminho da vaca no Firestore, o mesmo que as ações guardam
/// (o prontuário já o tem); sem ele, só os partos recuperados aparecem.
Stream<List<PartoHistorico>> watchHistoricoPartos(AnimalEntity mae,
    {required String? maePath}) {
  final propriedade = mae.uidTecnicoPropriedadePath;

  final acoes = maePath == null
      ? Stream.value(const <AcaoEntity>[])
      : AcaoRepository()
          .watchByAnimalComTipos(maePath, incluir: const {'Parto'});
  final animais = propriedade == null
      ? Stream.value(const <AnimalEntity>[])
      : AnimalRepository().watchAnimaisByPropriedade(propriedade);

  return Rx.combineLatest2<List<AcaoEntity>, List<AnimalEntity>,
          List<PartoHistorico>>(
      acoes,
      animais,
      (acoes, animais) =>
          historicoDe(mae: mae, acoes: acoes, animais: animais));
}
