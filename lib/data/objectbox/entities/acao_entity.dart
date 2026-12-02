import 'package:objectbox/objectbox.dart';

import 'syncable_entity.dart';

/// Entidade Acao para armazenamento local com ObjectBox
/// Sincroniza com a subcoleção 'acoes' do Firestore
@Entity()
class AcaoEntity implements SyncableEntity {
  @override
  @Id()
  int id = 0;

  /// ID do documento no Firestore
  @override
  @Unique()
  String? firestoreId;

  /// Path do documento pai
  @override
  String? parentPath;

  /// Referência ao animal (path)
  String? uidAnimalAnimaisProdutoresPath;

  /// Identidade local do animal quando a ação é feita sobre um animal criado
  /// offline (ainda sem `firestoreId`/path). Permite religar a ação ao animal
  /// após este sincronizar. Indexado para o lookup por uidAnimalOffline.
  @Index()
  String? uidAnimalOffline;

  String? nomeAnimal;
  String? acao;
  String? obsVisita;
  String? touroInseminacao;
  String? dataVisita;
  String? dataPartoPrevisto;
  String? dataSecPrevista;
  String? dataPrePartoPrevista;
  String? dtPP;
  String? dtDgMais;
  String? dtDgMenos;
  String? dtAborto;

  /// Ação "Parto": data do parto e o filhote (quando cadastrado). O vínculo é
  /// o `uidAnimalOffline` do filhote, que existe desde a criação offline.
  String? dtParto;
  String? filhoteUidAnimalOffline;
  String? filhoteNome;
  int filhoteBrinco = 0;

  /// 'Bezerras' ou 'Bezerros'.
  String? filhoteSexo;
  String? uidPropriedadePath;

  @Property(type: PropertyType.date)
  DateTime? dataDaAcao;

  /// Campos de controle de sincronização
  @override
  @Property(type: PropertyType.date)
  DateTime? lastModified;

  @override
  @Property(type: PropertyType.date)
  DateTime? lastSynced;

  @override
  bool needsSync;
  @override
  bool isDeleted;

  AcaoEntity({
    this.firestoreId,
    this.parentPath,
    this.uidAnimalAnimaisProdutoresPath,
    this.uidAnimalOffline,
    this.nomeAnimal,
    this.acao,
    this.obsVisita,
    this.touroInseminacao,
    this.dataVisita,
    this.dataPartoPrevisto,
    this.dataSecPrevista,
    this.dataPrePartoPrevista,
    this.dtPP,
    this.dtDgMais,
    this.dtDgMenos,
    this.dtAborto,
    this.dtParto,
    this.filhoteUidAnimalOffline,
    this.filhoteNome,
    this.filhoteBrinco = 0,
    this.filhoteSexo,
    this.uidPropriedadePath,
    this.dataDaAcao,
    this.lastModified,
    this.lastSynced,
    this.needsSync = false,
    this.isDeleted = false,
  });

  factory AcaoEntity.fromFirestore(
    Map<String, dynamic> data,
    String docId,
    String parentPath,
  ) {
    return AcaoEntity(
      firestoreId: docId,
      parentPath: parentPath,
      uidAnimalAnimaisProdutoresPath: data['uidAnimalAnimaisProdutores']?.path,
      nomeAnimal: data['nomeAnimal'] as String?,
      acao: data['acao'] as String?,
      obsVisita: data['obsVisita'] as String?,
      touroInseminacao: data['touroInseminacao'] as String?,
      dataVisita: data['dataVisita'] as String?,
      dataPartoPrevisto: data['dataPartoPrevisto'] as String?,
      dataSecPrevista: data['dataSecPrevista'] as String?,
      dataPrePartoPrevista: data['dataPrePartoPrevista'] as String?,
      dtPP: data['dtPP'] as String?,
      dtDgMais: data['dtDgMais'] as String?,
      dtDgMenos: data['dtDgMenos'] as String?,
      dtAborto: data['dtAborto'] as String?,
      dtParto: data['dtParto'] as String?,
      filhoteUidAnimalOffline: data['filhoteUidAnimalOffline'] as String?,
      filhoteNome: data['filhoteNome'] as String?,
      filhoteBrinco: (data['filhoteBrinco'] as num?)?.toInt() ?? 0,
      filhoteSexo: data['filhoteSexo'] as String?,
      uidPropriedadePath: data['uidPropriedade']?.path,
      dataDaAcao: data['dataDaAcao'] != null
          ? (data['dataDaAcao'] as dynamic).toDate()
          : null,
      lastModified: DateTime.now(),
      lastSynced: DateTime.now(),
      needsSync: false,
      isDeleted: false,
    );
  }

  @override
  Map<String, dynamic> toFirestore() {
    return {
      'nomeAnimal': nomeAnimal,
      'acao': acao,
      'obsVisita': obsVisita,
      'touroInseminacao': touroInseminacao,
      'dataVisita': dataVisita,
      'dataPartoPrevisto': dataPartoPrevisto,
      'dataSecPrevista': dataSecPrevista,
      'dataPrePartoPrevista': dataPrePartoPrevista,
      'dtPP': dtPP,
      'dtDgMais': dtDgMais,
      'dtDgMenos': dtDgMenos,
      'dtAborto': dtAborto,
      'dtParto': dtParto,
      'filhoteUidAnimalOffline': filhoteUidAnimalOffline,
      'filhoteNome': filhoteNome,
      'filhoteBrinco': filhoteBrinco,
      'filhoteSexo': filhoteSexo,
      'dataDaAcao': dataDaAcao,
    };
  }

  @override
  void markAsModified() {
    lastModified = DateTime.now();
    needsSync = true;
  }
}
