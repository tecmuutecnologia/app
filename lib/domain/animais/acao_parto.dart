/// A ação "Parto" gravada a cada parto lançado — base do histórico de partos
/// do prontuário. Função pura para testar sem banco nem tela.
/// Desenho: docs/superpowers/specs/2026-12-01-historico-partos-design.md
library;

import 'package:intl/intl.dart';

import '/data/objectbox/entities/acao_entity.dart';

/// Mesma forma das outras ações do animal (ex.: aborto): `uidAnimalOffline`
/// só quando a vaca ainda não tem caminho no Firestore. [origem] é o touro ou
/// sêmen da última inseminação, lido ANTES de o parto apagá-lo da vaca.
AcaoEntity acaoDeParto({
  required String tecnicoPath,
  String? animalPath,
  String? animalUidOffline,
  String? propriedadePath,
  required String nomeMae,
  required String dtParto,
  required String origem,
  required DateTime agora,
  String? filhoteUid,
  String filhoteNome = '',
  int filhoteBrinco = 0,
  String? filhoteSexo,
}) =>
    AcaoEntity(
      parentPath: tecnicoPath,
      uidAnimalAnimaisProdutoresPath: animalPath,
      uidAnimalOffline: animalPath == null ? animalUidOffline : null,
      uidPropriedadePath: propriedadePath,
      nomeAnimal: nomeMae,
      acao: 'Parto',
      dataVisita: DateFormat('dd/MM/yyyy').format(agora),
      dataDaAcao: agora,
      touroInseminacao: origem,
      dtParto: dtParto,
      filhoteUidAnimalOffline: filhoteUid,
      filhoteNome: filhoteNome,
      filhoteBrinco: filhoteBrinco > 0 ? filhoteBrinco : 0,
      filhoteSexo: filhoteSexo,
    );
