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

/// Parto registrado pela ação "Parto" (daqui para frente).
PartoHistorico partoDaAcao(AcaoEntity a) {
  final dt = (a.dtParto ?? '').isNotEmpty ? a.dtParto! : (a.dataVisita ?? '');
  return PartoHistorico(
    data: dataDoRelatorio(dt),
    dtTexto: dt,
    filhoteNome: a.filhoteNome ?? '',
    filhoteBrinco: a.filhoteBrinco,
    sexo: sexoDoGrupo(a.filhoteSexo),
    origem: a.touroInseminacao ?? '',
    filhoteUidAnimalOffline: a.filhoteUidAnimalOffline,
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
      List<PartoHistorico>>(acoes, animais, (acoes, animais) {
    final nome = mae.nomeAnimal ?? '';
    return montarHistorico(
      registrados: [for (final a in acoes) partoDaAcao(a)],
      recuperados: [
        for (final f in animais)
          if (!f.isDeleted &&
              f.id != mae.id &&
              filhoteEhDaMae(
                  vacaDoFilhote: f.vaca,
                  nomeMae: nome,
                  brincoMae: mae.brincoAnimal))
            partoDoFilhote(f),
      ],
    );
  });
}
