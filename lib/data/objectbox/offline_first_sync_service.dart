import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '/core/connectivity/connectivity_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../core/sync/alvos_animais_produtor.dart';
import '../../core/sync/assinatura_local.dart';
import '../../core/sync/blocos.dart';
import '../../core/sync/edicao_pendente.dart';
import '../../core/sync/escuta_remota.dart';
import '../../core/sync/exclusao_remota.dart';
import '../../core/sync/chaves_uid_person.dart';
import '../../core/sync/decisao_recalculo.dart';
import '../../core/sync/fonte_download.dart';
import '../../core/sync/gravar_no_id_definitivo.dart';
import '../../core/sync/trava_de_envio.dart';
import '../../core/sync/janela_pull.dart';
import '../../core/sync/marca_sync.dart';
import '../../core/sync/queue_payload_codec.dart';
import '../../core/sync/reconciliacao_animais.dart';
import '../../core/sync/reparo_visitas.dart';
import '../../core/sync/resultado_etapa_animais.dart';
import '../../core/sync/sync_checkpoint.dart';
import '../../core/sync/total_estimado.dart';
import '../../core/sync/sync_etapa.dart';
import '../../core/sync/sync_exceptions.dart';
import '../../core/sync/upsert_referencia.dart';
import 'assinaturas_locais.dart';
import 'objectbox_service.dart';
import 'repositories/base_sync_repository.dart';
import 'repositories/financeiro_repository.dart';
import 'repositories/venda_animal_repository.dart';
import 'repositories/recomendacao_repository.dart';
import 'repositories/resumo_visita_repository.dart';
import 'repositories/tecnico_repository.dart';
import 'repositories/tratamento_repository.dart';
import 'entities/index.dart';
import '../../objectbox.g.dart' hide Query;

/// Callback para reportar progresso da sincronização
typedef SyncProgressCallback = void Function(String message, double progress);

/// Serviço completo de sincronização offline-first
/// Faz download de todos os dados do Firestore ao acessar o app
/// Trabalha localmente com ObjectBox
/// Sincroniza alterações quando online
class OfflineFirstSyncService {
  static OfflineFirstSyncService? _instance;

  final ObjectBoxService _objectBox;
  final FirebaseFirestore _firestore;
  final ConnectivityService _connectivity;

  StreamSubscription<bool>? _connectivitySubscription;
  Timer? _periodicSyncTimer;

  /// Todo envio ao Firestore passa por aqui: timer, reconexão, fila e logout
  /// disparam o push sem se coordenar, e duas rodadas juntas duplicavam
  /// registros.
  final _travaDeEnvio = TravaDeEnvio();

  final _statusController = StreamController<SyncStatus>.broadcast();
  Stream<SyncStatus> get statusStream => _statusController.stream;

  final _progressController = StreamController<SyncProgress>.broadcast();
  Stream<SyncProgress> get progressStream => _progressController.stream;

  SyncStatus _currentStatus = SyncStatus.idle;
  SyncStatus get currentStatus => _currentStatus;

  bool _isOnline = true;
  bool get isOnline => _isOnline;

  /// Último usuário sincronizado. Guardado para que o listener de reconexão
  /// (que não recebe o uid) consiga rebaixar dados como o do técnico.
  String? _lastUserId;

  bool _initialSyncComplete = false;
  bool get initialSyncComplete => _initialSyncComplete;

  OfflineFirstSyncService._({
    required ObjectBoxService objectBox,
    FirebaseFirestore? firestore,
    ConnectivityService? connectivity,
  })  : _objectBox = objectBox,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _connectivity = connectivity ?? ConnectivityService.instance;

  static OfflineFirstSyncService get instance {
    if (_instance == null) {
      throw StateError(
        'OfflineFirstSyncService não foi inicializado. '
        'Chame OfflineFirstSyncService.initialize() primeiro.',
      );
    }
    return _instance!;
  }

  static bool get isInitialized => _instance != null;

  static Future<OfflineFirstSyncService> initialize({
    FirebaseFirestore? firestore,
    ConnectivityService? connectivity,
  }) async {
    if (_instance != null) {
      return _instance!;
    }

    if (!ObjectBoxService.isInitialized) {
      await ObjectBoxService.initialize();
    }

    _instance = OfflineFirstSyncService._(
      objectBox: ObjectBoxService.instance,
      firestore: firestore,
      connectivity: connectivity,
    );

    await _instance!._setupConnectivityListener();

    return _instance!;
  }

  /// Observa a conectividade pelo `ConnectivityService` — a fonte ÚNICA do app.
  ///
  /// Antes este serviço abria o próprio listener do `connectivity_plus`, em
  /// paralelo ao da UI. Duas assinaturas independentes do mesmo evento é
  /// duplicação sem ganho: quando o evento de volta se perde (plus_plugins#479,
  /// visto em simulador e em device), as duas ficam cegas juntas e o push fica
  /// travado porque é gated em `_isOnline`. Consumindo o serviço, o re-check
  /// periódico dele destrava a UI e o sync de uma vez só.
  Future<void> _setupConnectivityListener() async {
    _isOnline = _connectivity.isOnline;

    _connectivitySubscription = _connectivity.onStatusChange.listen(
      (bool online) async {
        final wasOffline = !_isOnline;
        _isOnline = online;

        if (_isOnline && wasOffline) {
          debugPrint('🔄 Conexão restaurada - sincronizando pendências');
          // Reconectar e o momento mais provavel de haver alteracao remota
          // acumulada; sem os listeners, este pull e o que a traz.
          await _pullRemoteChanges();
          await syncPendingChangesToFirestore();
          // Rebaixa os dados do técnico (limites/plano podem ter mudado no
          // Firestore enquanto offline).
          if (_lastUserId != null) {
            await refreshTecnico(_lastUserId!);
          }
        }

        _updateStatus(_isOnline ? SyncStatus.idle : SyncStatus.offline);
      },
    );
  }

  void _updateStatus(SyncStatus status) {
    _currentStatus = status;
    _statusController.add(status);
  }

  SyncProgress? _lastProgress;

  /// Ultimo progresso emitido. A tela de sincronizacao pode montar depois do
  /// primeiro evento; sem isto ela renderizaria vazia ate o proximo lote.
  SyncProgress? get lastProgress => _lastProgress;

  void _reportProgress(
    SyncEtapa etapa,
    String message, {
    int? atual,
    int? total,
  }) {
    final progresso = SyncProgress(
      etapa: etapa,
      message: message,
      progress: progressoGlobal(etapa, atual: atual, total: total),
      atual: atual,
      total: total,
    );
    _lastProgress = progresso;
    _progressController.add(progresso);
    debugPrint(
        '📊 $message (${(progresso.progress * 100).toStringAsFixed(1)}%)');
  }

  // ==========================================================================
  // DOWNLOAD COMPLETO DO FIRESTORE (inicial ou ao trocar de dispositivo)
  // ==========================================================================

  /// Faz download completo de todos os dados do Firestore
  /// Deve ser chamado no login ou quando dados locais não existem
  /// Etapas já concluídas, lidas das marcas persistidas.
  Set<SyncEtapa> _etapasConcluidas() {
    final marcas = <SyncEtapa>{};
    for (final etapa in SyncEtapa.values) {
      final linha = _objectBox.syncMetadataBox
          .query(SyncMetadataEntity_.collectionName
              .equals(SyncCheckpoint.chaveDe(etapa)))
          .build()
          .findFirst();
      if (linha != null && linha.initialSyncComplete) marcas.add(etapa);
    }
    return marcas;
  }

  /// Fecha as marcas de etapa ao fim de um download completo bem-sucedido.
  ///
  /// Duas coisas acontecem aqui, e as duas importam:
  ///
  /// 1. `initialSyncComplete` volta a `false`, para que um próximo
  ///    `performFullDownload` (troca de aparelho, logout/login) recomece do
  ///    zero em vez de achar que já baixou tudo.
  /// 2. `lastIncrementalSync` recebe AGORA. Sem isso o primeiro pull
  ///    incremental veria a marca nula, cairia no início dos tempos e
  ///    rebaixaria a base inteira minutos depois de terminar o download
  ///    completo — justamente o consumo que se quer eliminar.
  ///
  /// `_updateSyncMetadata` não serve aqui: ele só sabe LIGAR o
  /// `initialSyncComplete`, nunca desligar.
  void _fecharMarcasDeEtapa() {
    final agora = DateTime.now().toUtc();
    for (final etapa in SyncEtapa.values) {
      final chave = SyncCheckpoint.chaveDe(etapa);
      final linha = _objectBox.syncMetadataBox
              .query(SyncMetadataEntity_.collectionName.equals(chave))
              .build()
              .findFirst() ??
          SyncMetadataEntity(collectionName: chave);
      linha.initialSyncComplete = false;
      linha.lastIncrementalSync = agora;
      _objectBox.syncMetadataBox.put(linha);
    }
  }

  /// Referência do técnico LOGADO, remontada do ObjectBox sem ida à rede.
  ///
  /// Usada em dois lugares: quando a etapa `tecnico` foi pulada por já ter
  /// concluído, e no pull incremental.
  ///
  /// O filtro por `uidPerson` não é detalhe: o cache de um aparelho de PRODUTOR
  /// também contém o documento do técnico dele. Pegar "o primeiro técnico da
  /// box" faria o pull baixar o rebanho inteiro daquele técnico — animais de
  /// outros produtores. Casando com o usuário logado, isto devolve `null` em
  /// aparelho de produtor, e o pull vira no-op ali (produtor continua servido
  /// pelo download completo).
  DocumentReference? _tecnicoRefLocal() {
    final userId = _lastUserId ?? FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return null;

    final tecnico = _objectBox.tecnicoBox
        .query(TecnicoEntity_.uidPerson.equals(userId))
        .build()
        .findFirst();

    final firestoreId = tecnico?.firestoreId;
    if (firestoreId == null) return null;
    return _firestore.doc('tecnico/$firestoreId');
  }

  /// Descarta o documento de técnico quando o login já resolveu que a conta é
  /// de PRODUTOR: com `tecnicoRef` nulo, as etapas seguintes usam o caminho das
  /// propriedades dele. É o que impede um técnico fantasma de sequestrar o
  /// download inteiro.
  DocumentReference? _refDaFonte(
    DocumentReference? tecnicoRef,
    bool? ehProdutor,
  ) =>
      fonteDeDownload(
                ehProdutor: ehProdutor,
                temDocumentoDeTecnico: tecnicoRef != null,
              ) ==
              FonteDeDownload.produtor
          ? null
          : tecnicoRef;

  Future<void> performFullDownload({
    required String userId,
    bool? ehProdutor,
    SyncProgressCallback? onProgress,
  }) async {
    _lastUserId = userId;
    if (!_isOnline) {
      debugPrint('📴 Offline - download adiado');
      _updateStatus(SyncStatus.offline);
      throw const SyncOfflineException();
    }

    _updateStatus(SyncStatus.syncing);

    final checkpoint = SyncCheckpoint(_etapasConcluidas());
    if (checkpoint.concluidas.isNotEmpty) {
      debugPrint(
          '↻ Retomando download: ${checkpoint.pendentes.length} etapa(s) '
          'pendente(s) de ${SyncEtapa.values.length}');
    }

    // A referência do técnico é produzida pela etapa `tecnico` e consumida por
    // quatro etapas seguintes. Se aquela etapa já concluiu numa tentativa
    // anterior, remonta do ObjectBox em vez de rebaixar o documento.
    DocumentReference? tecnicoRef = _refDaFonte(
      checkpoint.concluidas.contains(SyncEtapa.tecnico)
          ? _tecnicoRefLocal()
          : null,
      ehProdutor,
    );

    SyncEtapa? etapaAtual;
    try {
      for (final etapa in checkpoint.pendentes) {
        etapaAtual = etapa;
        switch (etapa) {
          case SyncEtapa.referencias:
            _reportProgress(etapa, 'Tabelas de referência');
            await _downloadReferenceTables();
          case SyncEtapa.usuario:
            _reportProgress(etapa, 'Seus dados');
            await _downloadPerson(userId);
          case SyncEtapa.tecnico:
            _reportProgress(etapa, 'Dados do técnico');
            tecnicoRef =
                _refDaFonte(await _downloadTecnico(userId), ehProdutor);
          case SyncEtapa.produtores:
            _reportProgress(etapa, 'Produtores');
            if (tecnicoRef != null) {
              await _downloadProdutoresDoTecnico(tecnicoRef);
            } else {
              await _downloadProdutor(userId);
            }
          case SyncEtapa.propriedades:
            _reportProgress(etapa, 'Propriedades');
            await _downloadTodasPropriedades(tecnicoRef, userId);
          case SyncEtapa.animais:
            await _downloadTodosAnimais(tecnicoRef);
          case SyncEtapa.acoes:
            await _downloadAcoes(tecnicoRef);
          case SyncEtapa.financeiro:
            _reportProgress(etapa, 'Financeiro e visitas');
            await _downloadFinanceiroEVisitas();
        }
        _registrarContagemDaEtapa(etapa);
        _updateSyncMetadata(SyncCheckpoint.chaveDe(etapa), DateTime.now(),
            complete: true);
      }

      // Marca sincronização inicial como completa
      _updateSyncMetadata('initial_download', DateTime.now(), complete: true);
      _registrarPullNoServidor();
      // O download acima já gravou as propriedades no path correto — dispensa o
      // reparo pontual em instalações novas.
      _updateSyncMetadata(_kReparoPathPropriedades, DateTime.now(),
          complete: true);
      _initialSyncComplete = true;
      // As marcas cumpriram seu papel. Zerá-las deixa um próximo download
      // completo recomeçar do zero, e carimbar `lastIncrementalSync` evita que
      // o primeiro pull rebaixe a base inteira.
      _fecharMarcasDeEtapa();

      _reportProgress(SyncEtapa.financeiro, 'Concluído', atual: 1, total: 1);
      _updateStatus(SyncStatus.completed);
    } on SyncOfflineException {
      rethrow;
    } catch (e) {
      _updateStatus(SyncStatus.error);
      if (ehErroDeCota(e)) {
        debugPrint('⚠️ Cota do Firestore atingida na etapa $etapaAtual: $e');
        throw SyncCotaExcedidaException(etapaAtual, e);
      }
      debugPrint('❌ Erro no download completo (etapa $etapaAtual): $e');
      throw SyncFalhaException(etapaAtual, e);
    }
  }

  /// Baixa tabelas de referência (grupos, raças, status, etc.)
  /// Cada tabela é gravada com [_gravarReferencias], que reaproveita o `id`
  /// local do registro já existente. Sem isso o `put` insere de novo e viola o
  /// índice único de `firestoreId` no segundo download completo do aparelho —
  /// derrubando o download inteiro aqui no primeiro passo, antes de qualquer
  /// propriedade ou animal descer.
  Future<void> _downloadReferenceTables() async {
    // Grupos
    final grupos = await _firestore.collection('grupo').get();
    _gravarReferencias<GrupoEntity>(
      _objectBox.grupoBox,
      grupos.docs.map((d) => GrupoEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint('📦 ${grupos.docs.length} grupos baixados');

    // Raças
    final racas = await _firestore.collection('racas').get();
    _gravarReferencias<RacaEntity>(
      _objectBox.racaBox,
      racas.docs.map((d) => RacaEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint('📦 ${racas.docs.length} raças baixadas');

    // Status Animais
    final statusAnimais = await _firestore.collection('status_animais').get();
    _gravarReferencias<StatusAnimalEntity>(
      _objectBox.statusAnimalBox,
      statusAnimais.docs
          .map((d) => StatusAnimalEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint('📦 ${statusAnimais.docs.length} status animais baixados');

    // Status Produtivo
    final statusProdutivo =
        await _firestore.collection('status_produtivo').get();
    _gravarReferencias<StatusProdutivoEntity>(
      _objectBox.statusProdutivoBox,
      statusProdutivo.docs
          .map((d) => StatusProdutivoEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint('📦 ${statusProdutivo.docs.length} status produtivo baixados');

    // Tipo Ações
    final tipoAcoes = await _firestore.collection('tipo_acoes').get();
    _gravarReferencias<TipoAcaoEntity>(
      _objectBox.tipoAcaoBox,
      tipoAcoes.docs.map((d) => TipoAcaoEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint('📦 ${tipoAcoes.docs.length} tipos de ações baixados');

    // Calendário Sanitário
    final calendario =
        await _firestore.collection('calendario_sanitario').get();
    _gravarReferencias<CalendarioSanitarioEntity>(
      _objectBox.calendarioSanitarioBox,
      calendario.docs
          .map((d) => CalendarioSanitarioEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint(
        '📦 ${calendario.docs.length} itens do calendário sanitário baixados');

    // Cidades
    final cidades = await _firestore.collection('cidades').get();
    _gravarReferencias<CidadeEntity>(
      _objectBox.cidadeBox,
      cidades.docs.map((d) => CidadeEntity.fromFirestore(d.data(), d.id)),
      (e) => e.firestoreId,
      (e) => e.id,
      (e, id) => e.id = id,
    );
    debugPrint('📦 ${cidades.docs.length} cidades baixadas');
  }

  /// Grava uma tabela de referência como upsert: quem já existe é atualizado,
  /// quem é novo é inserido.
  void _gravarReferencias<T>(
    Box<T> box,
    Iterable<T> baixados,
    String? Function(T) firestoreIdDe,
    int Function(T) idDe,
    void Function(T, int) definirId,
  ) {
    final lista = baixados.toList();
    reaproveitarIds<T>(
      existentes: box.getAll(),
      baixados: lista,
      firestoreIdDe: firestoreIdDe,
      idDe: idDe,
      definirId: definirId,
    );
    box.putMany(lista);
  }

  /// Baixa dados de Person do usuário
  Future<void> _downloadPerson(String userId) async {
    final snapshot = await _firestore
        .collection('person')
        .where('uid', isEqualTo: userId)
        .get();

    for (final doc in snapshot.docs) {
      _upsertPerson(doc);
    }
    debugPrint('👤 ${snapshot.docs.length} pessoa(s) baixada(s)');
  }

  void _upsertPerson(QueryDocumentSnapshot doc) {
    final existing = _objectBox.personBox
        .query(PersonEntity_.firestoreId.equals(doc.id))
        .build()
        .findFirst();

    if (existing != null) {
      existing.updateFromFirestore(doc.data() as Map<String, dynamic>);
      _objectBox.personBox.put(existing);
    } else {
      final entity = PersonEntity.fromFirestore(
        doc.data() as Map<String, dynamic>,
        doc.id,
      );
      _objectBox.personBox.put(entity);
    }
  }

  /// Baixa dados de Técnico
  Future<DocumentReference?> _downloadTecnico(String userId) async {
    // `uidPerson` foi gravado de duas formas ao longo do tempo (uid do Auth e
    // id do documento `person`), entao a consulta aceita as duas. O id local
    // vem da box: a etapa `usuario` roda antes desta e ja baixou a pessoa.
    final personLocal = _objectBox.personBox
        .query(PersonEntity_.uid.equals(userId))
        .build()
        .findFirst();

    final snapshot = await _firestore
        .collection('tecnico')
        .where('uidPerson',
            whereIn: chavesUidPerson(
              authUid: userId,
              personDocId: personLocal?.firestoreId,
            ))
        .get();

    DocumentReference? tecnicoRef;

    for (final doc in snapshot.docs) {
      tecnicoRef = doc.reference;

      final existing = _objectBox.tecnicoBox
          .query(TecnicoEntity_.firestoreId.equals(doc.id))
          .build()
          .findFirst();

      if (existing != null) {
        // Débito/devolução de vaga ainda na fila: o servidor não tem o delta,
        // então a cota local é a verdadeira até a fila subir.
        final manter = cotaLocalAPreservar(
          local: existing,
          filaPendente: TecnicoRepository().temOperacaoPendente(doc.id),
        );
        existing.updateFromFirestore(doc.data());
        if (manter != null) {
          aplicarAposGravar(
              fresca: existing, campos: manter, filaPendente: false);
        }
        _objectBox.tecnicoBox.put(existing);
      } else {
        final entity = TecnicoEntity.fromFirestore(doc.data(), doc.id);
        _objectBox.tecnicoBox.put(entity);
      }
    }

    debugPrint('👨‍⚕️ ${snapshot.docs.length} técnico(s) baixado(s)');
    return tecnicoRef;
  }

  /// Baixa todos os produtores vinculados a um técnico
  Future<void> _downloadProdutoresDoTecnico(
      DocumentReference tecnicoRef) async {
    final snapshot = await _firestore
        .collection('produtor')
        .where('uidTecnico', isEqualTo: tecnicoRef)
        .get();

    for (final doc in snapshot.docs) {
      _upsertProdutor(doc);
    }
    debugPrint('🌾 ${snapshot.docs.length} produtor(es) do técnico baixado(s)');
  }

  /// Baixa dados de Produtor do próprio usuário
  Future<void> _downloadProdutor(String userId) async {
    final personSnapshot = await _firestore
        .collection('person')
        .where('uid', isEqualTo: userId)
        .limit(1)
        .get();

    if (personSnapshot.docs.isEmpty) return;

    final personRef = personSnapshot.docs.first.reference;

    final snapshot = await _firestore
        .collection('produtor')
        .where('uidPerson', isEqualTo: personRef)
        .get();

    for (final doc in snapshot.docs) {
      _upsertProdutor(doc);
    }
    debugPrint('🌾 ${snapshot.docs.length} produtor(es) baixado(s)');
  }

  void _upsertProdutor(QueryDocumentSnapshot doc) {
    final existing = _objectBox.produtorBox
        .query(ProdutorEntity_.firestoreId.equals(doc.id))
        .build()
        .findFirst();

    if (existing != null) {
      existing.updateFromFirestore(doc.data() as Map<String, dynamic>);
      _objectBox.produtorBox.put(existing);
    } else {
      final entity = ProdutorEntity.fromFirestore(
        doc.data() as Map<String, dynamic>,
        doc.id,
      );
      _objectBox.produtorBox.put(entity);
    }
  }

  /// Baixa as propriedades do usuário logado.
  ///
  /// As propriedades vivem na subcoleção `propriedades` do documento do TÉCNICO
  /// (`tecnico/{id}/propriedades`) — o mesmo caminho que a UI usa para criar e
  /// ler propriedades. O `parentPath` é derivado do próprio documento, para que
  /// os paths de sincronização e de edição não possam divergir.
  Future<void> _downloadTodasPropriedades(
    DocumentReference? tecnicoRef,
    String userId,
  ) async {
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;

    if (tecnicoRef != null) {
      docs = (await tecnicoRef.collection('propriedades').get()).docs;
    } else {
      // Usuário produtor: não tem subcoleção própria. Encontra suas propriedades
      // pelo vínculo `uidPersonProdutor`, sob qualquer técnico.
      final personSnapshot = await _firestore
          .collection('person')
          .where('uid', isEqualTo: userId)
          .limit(1)
          .get();

      if (personSnapshot.docs.isEmpty) {
        debugPrint('🏡 0 propriedade(s) baixada(s) — person não encontrado');
        return;
      }

      docs = (await _firestore
              .collectionGroup('propriedades')
              .where('uidPersonProdutor',
                  isEqualTo: personSnapshot.docs.first.reference)
              .get())
          .docs;
    }

    for (final doc in docs) {
      final parentPath = doc.reference.parent.parent!.path;

      // Excluída de vez (esvaziada da lixeira) em outro aparelho.
      if (ehExclusaoRemota(doc.data())) {
        _removerLocais(_objectBox.propriedadeBox,
            PropriedadeEntity_.firestoreId, {doc.id});
        continue;
      }

      final existing = _objectBox.propriedadeBox
          .query(PropriedadeEntity_.firestoreId.equals(doc.id))
          .build()
          .findFirst();

      if (existing != null) {
        existing.updateFromFirestore(doc.data());
        // Corrige registros legados gravados com o path do produtor.
        existing.parentPath = parentPath;
        _objectBox.propriedadeBox.put(existing);
      } else {
        _objectBox.propriedadeBox.put(
          PropriedadeEntity.fromFirestore(doc.data(), doc.id, parentPath),
        );
      }
    }
    debugPrint('🏡 ${docs.length} propriedade(s) baixada(s)');
  }

  /// Baixa todos os animais das propriedades locais
  /// Baixa os animais do técnico.
  ///
  /// Os animais vivem na subcoleção `animaisProdutores` do documento do TÉCNICO
  /// (não da propriedade); cada animal referencia sua propriedade no campo
  /// `uidTecnicoPropriedade`. Por isso o `parentPath` da entidade é o path do
  /// documento do técnico — o que também alinha os paths de sincronização e de
  /// edição (`<parentPath>/animaisProdutores/<id>`).
  /// Quem entra como PRODUTOR não tem documento de técnico, e antes o download
  /// desistia na primeira linha (`if (tecnicoRef == null) return`) — o produtor
  /// ficava só com os animais criados offline naquele aparelho. Ele chega no
  /// rebanho pelo caminho das propriedades dele, que o download anterior já
  /// gravou com o `parentPath` do técnico dono, e busca filtrando por
  /// propriedade: o que enxerga é o dele, não o rebanho inteiro do técnico.
  /// Total da etapa segundo a última sincronização bem-sucedida.
  ///
  /// Para as etapas sem contador no documento do técnico (ações), a estimativa
  /// vem do que a execução anterior de fato baixou, guardado em
  /// `SyncMetadataEntity.recordCount`. Na primeira sincronização de um aparelho
  /// não há estimativa, e a barra fica indeterminada.
  int? _totalEstimadoDaEtapa(SyncEtapa etapa) {
    final marca = _objectBox.syncMetadataBox
        .query(SyncMetadataEntity_.collectionName
            .equals(SyncCheckpoint.chaveDe(etapa)))
        .build()
        .findFirst();
    return totalEstimado(marca?.recordCount);
  }

  /// Quantos registros a etapa tem localmente agora. Vira a estimativa da
  /// próxima sincronização.
  int _contagemLocalDaEtapa(SyncEtapa etapa) => switch (etapa) {
        SyncEtapa.animais => _objectBox.animalBox.count(),
        SyncEtapa.acoes => _objectBox.acaoBox.count(),
        SyncEtapa.propriedades => _objectBox.propriedadeBox.count(),
        _ => 0,
      };

  /// Guarda a contagem da etapa recém-concluída, para a barra da próxima
  /// sincronização ter um total sem precisar de `count()` no Firestore.
  void _registrarContagemDaEtapa(SyncEtapa etapa) {
    final quantidade = _contagemLocalDaEtapa(etapa);
    if (quantidade <= 0) return;

    final chave = SyncCheckpoint.chaveDe(etapa);
    final linha = _objectBox.syncMetadataBox
            .query(SyncMetadataEntity_.collectionName.equals(chave))
            .build()
            .findFirst() ??
        SyncMetadataEntity(collectionName: chave);
    linha.recordCount = quantidade;
    _objectBox.syncMetadataBox.put(linha);
  }

  /// Total de animais do técnico, lido do documento que a etapa `tecnico` já
  /// baixou — sem nenhuma ida à rede.
  ///
  /// Substitui o `count()` do Firestore, que era uma *aggregation query* com
  /// cota própria: esgotada, ela derrubava o download inteiro de animais antes
  /// da primeira página. O total alimenta APENAS a barra de progresso; a
  /// paginação nunca dependeu dele.
  ///
  /// O contador é denormalizado (o app o mantém), então pode ter derivado do
  /// valor real. Para barra de progresso isso basta: `progressoGlobal` já faz
  /// `clamp(0,1)`, então subestimar não passa de 100% nem inverte a barra.
  int? _totalAnimaisDoTecnico() {
    final userId = _lastUserId ?? FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return null;

    final tecnico = _objectBox.tecnicoBox
        .query(TecnicoEntity_.uidPerson.equals(userId))
        .build()
        .findFirst();

    return totalEstimado(tecnico?.quantidadeAnimaisCadastrados);
  }

  Future<void> _downloadTodosAnimais(DocumentReference? tecnicoRef) async {
    int totalAnimais = 0;

    if (tecnicoRef != null) {
      final colecao = tecnicoRef.collection('animaisProdutores');
      // Contador do tecnico primeiro (mais fiel ao remoto); se estiver
      // zerado, cai para o que a execucao anterior baixou.
      final total =
          _totalAnimaisDoTecnico() ?? _totalEstimadoDaEtapa(SyncEtapa.animais);
      totalAnimais = await _baixarAnimaisPaginado(
        colecao,
        tecnicoRef.path,
        total,
        0,
      );
    } else {
      // Produtor: chega no rebanho pelo caminho das propriedades dele, e
      // filtrando por propriedade — enxerga o dele, nao o rebanho do tecnico.
      final alvos = alvosAnimaisProdutor(_objectBox.propriedadeBox.getAll());

      final consultas = {
        for (final alvo in alvos)
          alvo: _firestore
              .doc(alvo.tecnicoPath)
              .collection('animaisProdutores')
              .where('uidTecnicoPropriedade',
                  isEqualTo: _firestore.doc(alvo.propriedadePath)),
      };

      // Produtor nao tem contador proprio: o campo de quantidade vive no
      // documento do TECNICO, e quem entra como produtor nao e dono dele. Sem
      // estimativa, a barra fica indeterminada — que e o comportamento honesto.
      const int? total = null;

      int falhas = 0;
      Object? primeiroErro;

      for (final entrada in consultas.entries) {
        try {
          final antes = totalAnimais;
          totalAnimais = await _baixarAnimaisPaginado(
            entrada.value,
            entrada.key.tecnicoPath,
            total,
            totalAnimais,
          );
          debugPrint('   ↳ ${entrada.key.propriedadePath}: '
              '${totalAnimais - antes} animal(is)');
        } catch (e) {
          falhas++;
          primeiroErro ??= e;
          debugPrint(
              '⚠️ Erro ao baixar animais de ${entrada.key.propriedadePath}: $e');
          // Cota estourada aborta a etapa em vez de ser engolida: se fosse
          // engolida, o laco de checkpoint marcaria a etapa como concluida sem
          // ter baixado nada, e a retomada a pularia para sempre.
          if (ehErroDeCota(e)) rethrow;
        }
      }

      // O `catch` de `performFullDownload` embrulha isto em
      // `SyncFalhaException(etapa)`, e a tela diz qual etapa quebrou em vez de
      // dar o download por concluido com zero animais.
      final fatal = erroFatalDaEtapaAnimais(
        alvos: consultas.length,
        falhas: falhas,
        primeiroErro: primeiroErro,
      );
      if (fatal != null) throw fatal;
    }

    debugPrint('🐄 $totalAnimais animal(is) baixado(s)');
  }

  /// Tamanho do lote de download e gravacao. 250 e nao 500 por causa do ritmo:
  /// cada lote e uma amostra para o estimador, e com 500 haveria so 6 amostras
  /// em 3000 animais — o ritmo mal apareceria antes de terminar.
  static const int _loteDownload = 250;

  /// Baixa animais em paginas, reportando progresso a cada lote. Devolve o
  /// acumulado atualizado.
  Future<int> _baixarAnimaisPaginado(
    Query<Map<String, dynamic>> consulta,
    String parentPath,
    int? total,
    int acumulado,
  ) async {
    DocumentSnapshot? ultimo;

    while (true) {
      var pagina = consulta.orderBy(FieldPath.documentId).limit(_loteDownload);
      if (ultimo != null) pagina = pagina.startAfterDocument(ultimo);

      final snapshot = await pagina.get();
      if (snapshot.docs.isEmpty) break;

      acumulado += _salvarAnimais(snapshot.docs, parentPath);
      ultimo = snapshot.docs.last;

      _reportProgress(
        SyncEtapa.animais,
        'Animais',
        atual: acumulado,
        total: total,
      );

      // Devolve a isolate principal ao event loop para a UI respirar entre
      // lotes; sem isso a barra de progresso nao anima.
      await Future<void>.delayed(Duration.zero);

      if (snapshot.docs.length < _loteDownload) break;
    }

    return acumulado;
  }

  /// Grava um lote de animais baixados numa unica transacao.
  ///
  /// A versao anterior fazia, por animal, uma query e um `put` — 3000 queries e
  /// 3000 transacoes na isolate principal, o que congelava a UI thread por
  /// dezenas de segundos no primeiro login de um tecnico grande.
  int _salvarAnimais(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String parentPath,
  ) {
    if (docs.isEmpty) return 0;

    final separados =
        separarExclusoes(docs, idDe: (d) => d.id, dadosDe: (d) => d.data());
    _removerLocais(
        _objectBox.animalBox, AnimalEntity_.firestoreId, separados.excluidos);
    final vivos = separados.vivos;
    if (vivos.isEmpty) return docs.length;

    final ids = vivos.map((d) => d.id).toList();
    final existentes = _objectBox.animalBox
        .query(AnimalEntity_.firestoreId.oneOf(ids))
        .build()
        .find();

    final aGravar = reconciliarAnimais(
      docs: vivos.map((d) => DocAnimal(d.id, d.data())).toList(),
      existentesPorFirestoreId: {
        for (final e in existentes) e.firestoreId!: e,
      },
      parentPath: parentPath,
    );

    _objectBox.animalBox.putMany(aGravar);
    return docs.length;
  }

  /// Grava ações baixadas reaproveitando o `id` local das que já existem.
  ///
  /// `AcaoEntity.firestoreId` é `@Unique` e `fromFirestore` devolve sempre
  /// `id = 0`. Um `putMany` direto seria INSERT e, no segundo download do mesmo
  /// documento, estouraria a constraint — que é exatamente o problema que
  /// `reaproveitarIds` já resolve para as tabelas de referência.
  void _salvarAcoes(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String parentPath,
  ) {
    if (docs.isEmpty) return;

    // Exclusão vinda de outro aparelho vence até edição local pendente: o
    // documento já está excluído para todo mundo.
    final separados =
        separarExclusoes(docs, idDe: (d) => d.id, dadosDe: (d) => d.data());
    _removerLocais(
        _objectBox.acaoBox, AcaoEntity_.firestoreId, separados.excluidos);
    final vivos = separados.vivos;
    if (vivos.isEmpty) return;

    final ids = vivos.map((d) => d.id).toList();
    final existentes = _objectBox.acaoBox
        .query(AcaoEntity_.firestoreId.oneOf(ids))
        .build()
        .find();

    final aplicaveis = semEdicaoPendente(ids, existentes).toSet();
    final baixados = [
      for (final doc in vivos)
        if (aplicaveis.contains(doc.id))
          AcaoEntity.fromFirestore(doc.data(), doc.id, parentPath),
    ];

    reaproveitarIds<AcaoEntity>(
      existentes: existentes,
      baixados: baixados,
      firestoreIdDe: (e) => e.firestoreId,
      idDe: (e) => e.id,
      definirId: (e, id) => e.id = id,
    );

    _objectBox.acaoBox.putMany(baixados);
  }

  /// Baixa ações e tratamentos.
  ///
  /// As AÇÕES vivem na subcoleção `acoes` do TÉCNICO
  /// (`tecnico/{id}/acoes`), cada uma com `uidAnimalAnimaisProdutores` e
  /// `uidPropriedade` ligando ao animal/propriedade — por isso o `parentPath`
  /// da AcaoEntity é o path do técnico. Tratamentos, ações sanitárias e
  /// recomendações são subcoleções da PROPRIEDADE e vêm em
  /// `_downloadFinanceiroEVisitas`.
  Future<void> _downloadAcoes(DocumentReference? tecnicoRef) async {
    int totalAcoes = 0;

    // Ações do técnico.
    if (tecnicoRef != null) {
      try {
        final colecao = tecnicoRef.collection('acoes');
        final total = _totalEstimadoDaEtapa(SyncEtapa.acoes);
        DocumentSnapshot? ultimo;

        while (true) {
          var pagina =
              colecao.orderBy(FieldPath.documentId).limit(_loteDownload);
          if (ultimo != null) pagina = pagina.startAfterDocument(ultimo);

          final snapshot = await pagina.get();
          if (snapshot.docs.isEmpty) break;

          _salvarAcoes(snapshot.docs, tecnicoRef.path);

          totalAcoes += snapshot.docs.length;
          ultimo = snapshot.docs.last;

          _reportProgress(
            SyncEtapa.acoes,
            'Ações e tratamentos',
            atual: totalAcoes,
            total: total,
          );
          await Future<void>.delayed(Duration.zero);

          if (snapshot.docs.length < _loteDownload) break;
        }
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar ações: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }
    } else {
      // Produtor: mesma lacuna dos animais. Sem isto o histórico do prontuário
      // chega vazio, mesmo com os animais já baixados.
      for (final alvo
          in alvosAnimaisProdutor(_objectBox.propriedadeBox.getAll())) {
        try {
          // Busca pelos ANIMAIS da propriedade, não por `uidPropriedade`: DG,
          // secagem e aborto gravavam a ação SEM esse campo, e 6 mil ações
          // históricas ficariam invisíveis ao produtor para sempre. Os animais
          // já estão locais — a etapa deles roda antes desta.
          final refsAnimais = [
            for (final animal in _objectBox.animalBox
                .query(AnimalEntity_.uidTecnicoPropriedadePath
                    .equals(alvo.propriedadePath))
                .build()
                .find())
              if ((animal.firestoreId ?? '').isNotEmpty)
                _firestore.doc(
                    '${alvo.tecnicoPath}/animaisProdutores/${animal.firestoreId}'),
          ];

          final acoesDoAlvo = <AcaoEntity>[];
          // `whereIn` aceita no máximo 30 valores por consulta.
          for (final bloco in emBlocos(refsAnimais, 30)) {
            final acoesSnapshot = await _firestore
                .doc(alvo.tecnicoPath)
                .collection('acoes')
                .where('uidAnimalAnimaisProdutores', whereIn: bloco)
                .get();
            acoesDoAlvo.addAll([
              for (final doc in acoesSnapshot.docs)
                _comExclusao(
                    doc.data(),
                    AcaoEntity.fromFirestore(
                        doc.data(), doc.id, alvo.tecnicoPath)),
            ]);
          }

          _gravarSincronizaveis<AcaoEntity>(
            _objectBox.acaoBox,
            acoesDoAlvo,
            AcaoEntity_.firestoreId,
          );
          totalAcoes += acoesDoAlvo.length;
        } catch (e) {
          debugPrint('⚠️ Erro ao baixar ações de ${alvo.propriedadePath}: $e');
          // Cota estourada aborta a etapa em vez de ser engolida: se fosse
          // engolida, o laco de checkpoint marcaria a etapa como concluida sem
          // ter baixado nada, e a retomada a pularia para sempre.
          if (ehErroDeCota(e)) rethrow;
        }
      }
    }

    debugPrint('📋 $totalAcoes ação(ões) baixada(s)');
  }

  /// Grava um lote de documentos baixados preservando o `id` local de quem já
  /// existe com o mesmo `firestoreId`.
  ///
  /// `fromFirestore` devolve sempre `id = 0` e `firestoreId` é `@Unique`: um
  /// `put` direto é INSERT e, no segundo download do mesmo documento (troca de
  /// conta no aparelho, re-download automático), estoura a constraint. O erro
  /// caía no `catch` do laço e o resto daquela coleção não era gravado — sem
  /// nada na tela dizendo que faltou dado.
  ///
  /// Uma consulta e uma transação por coleção, em vez de um `put` por
  /// documento.
  void _gravarSincronizaveis<T extends SyncableEntity>(
    Box<T> box,
    List<T> baixados,
    QueryStringProperty<T> firestoreIdProp,
  ) {
    if (baixados.isEmpty) return;

    final ids = [
      for (final e in baixados)
        if (e.firestoreId != null && e.firestoreId!.isNotEmpty) e.firestoreId!,
    ];

    reaproveitarIds<T>(
      existentes: ids.isEmpty
          ? <T>[]
          : box.query(firestoreIdProp.oneOf(ids)).build().find(),
      baixados: baixados,
      firestoreIdDe: (e) => e.firestoreId,
      idDe: (e) => e.id,
      definirId: (e, id) => e.id = id,
    );

    // Exclusão vinda de outro aparelho: remove o registro local (já com o id
    // reaproveitado acima) em vez de gravar.
    final excluidos = [
      for (final e in baixados)
        if (e.isDeleted && e.id != 0) e.id,
    ];
    if (excluidos.isNotEmpty) box.removeMany(excluidos);
    box.putMany([
      for (final e in baixados)
        if (!e.isDeleted) e,
    ]);
  }

  /// Marca como excluída a entidade cujo documento remoto é uma exclusão
  /// (ver `exclusao_remota.dart`); [_gravarSincronizaveis] então a remove.
  T _comExclusao<T extends SyncableEntity>(
    Map<String, dynamic> data,
    T entidade,
  ) {
    if (ehExclusaoRemota(data)) entidade.isDeleted = true;
    return entidade;
  }

  /// Remove do ObjectBox os registros cujos documentos remotos foram
  /// excluídos.
  void _removerLocais<T>(
    Box<T> box,
    QueryStringProperty<T> firestoreIdProp,
    Set<String> firestoreIds,
  ) {
    if (firestoreIds.isEmpty) return;
    final query =
        box.query(firestoreIdProp.oneOf(firestoreIds.toList())).build();
    final removidos = query.remove();
    query.close();
    if (removidos > 0) {
      debugPrint('🗑️ $removidos excluído(s) por outro aparelho');
    }
  }

  /// Baixa dados financeiros e visitas
  Future<void> _downloadFinanceiroEVisitas() async {
    final propriedades = _objectBox.propriedadeBox.getAll();
    int totalFinanceiro = 0;
    int totalVisitas = 0;
    int totalTratamentos = 0;
    int totalRecomendacoes = 0;

    for (final prop in propriedades) {
      if (prop.firestoreId == null || prop.parentPath == null) continue;

      final propRef =
          _firestore.doc('${prop.parentPath}/propriedades/${prop.firestoreId}');

      // Baixa dados financeiros
      try {
        final financeiroSnapshot = await propRef.collection('financeiro').get();
        _gravarSincronizaveis<FinanceiroEntity>(
          _objectBox.financeiroBox,
          [
            for (final doc in financeiroSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  FinanceiroEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    parentPath: propRef.path,
                  )),
          ],
          FinanceiroEntity_.firestoreId,
        );
        totalFinanceiro += financeiroSnapshot.docs.length;
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar financeiro: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }

      // Vendas de animais (aba Vendas do financeiro)
      try {
        final vendasSnapshot = await propRef.collection('vendasAnimais').get();
        _gravarSincronizaveis<VendaAnimalEntity>(
          _objectBox.vendaAnimalBox,
          [
            for (final doc in vendasSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  VendaAnimalEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    parentPath: propRef.path,
                  )),
          ],
          VendaAnimalEntity_.firestoreId,
        );
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar vendas de animais: $e');
        if (ehErroDeCota(e)) rethrow;
      }

      // Baixa ações sanitárias (subcoleção da PROPRIEDADE; antes o download
      // varria `animal/acoes_sanitario`, coleção que nada escreve).
      try {
        final sanitarioSnapshot =
            await propRef.collection('acoesSanitario').get();
        _gravarSincronizaveis<AcaoSanitarioEntity>(
          _objectBox.acaoSanitarioBox,
          [
            for (final doc in sanitarioSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  AcaoSanitarioEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    parentPath: propRef.path,
                  )),
          ],
          AcaoSanitarioEntity_.firestoreId,
        );
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar ações sanitárias: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }

      // Baixa resumos de visitas. `resumo_da_visita` é TOP-LEVEL no
      // Firestore (o app grava com FirebaseFirestore.instance.collection),
      // não subcoleção da propriedade — antes o download procurava aninhado e
      // por isso a tabela local ficava vazia. O recorte por propriedade vira
      // filtro na query.
      try {
        final visitasSnapshot = await _firestore
            .collection('resumo_da_visita')
            .where('uidPropriedade', isEqualTo: propRef)
            .get();
        _gravarSincronizaveis<ResumoVisitaEntity>(
          _objectBox.resumoVisitaBox,
          _preservarAssinaturasLocais([
            for (final doc in visitasSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  ResumoVisitaEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    parentPath: 'resumo_da_visita',
                  )),
          ]),
          ResumoVisitaEntity_.firestoreId,
        );
        totalVisitas += visitasSnapshot.docs.length;
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar visitas: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }

      // Baixa tratamentos. Passam a ser subcoleção da PROPRIEDADE (antes o
      // download varria animal/tratamentos); o vínculo com a visita é o campo
      // `uidResumoDaVisita`.
      try {
        final tratamentosSnapshot =
            await propRef.collection('tratamentos').get();
        _gravarSincronizaveis<TratamentoEntity>(
          _objectBox.tratamentoBox,
          [
            for (final doc in tratamentosSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  TratamentoEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    parentPath: propRef.path,
                  )),
          ],
          TratamentoEntity_.firestoreId,
        );
        totalTratamentos += tratamentosSnapshot.docs.length;
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar tratamentos: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }

      // Baixa recomendações
      try {
        final recomendacoesSnapshot =
            await propRef.collection('recomendacoes').get();
        _gravarSincronizaveis<RecomendacaoEntity>(
          _objectBox.recomendacaoBox,
          [
            for (final doc in recomendacoesSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  RecomendacaoEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    parentPath: propRef.path,
                  )),
          ],
          RecomendacaoEntity_.firestoreId,
        );
        totalRecomendacoes += recomendacoesSnapshot.docs.length;
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar recomendações: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }

      // Baixa ações da visita
      try {
        final acoesDaVisitaSnapshot =
            await propRef.collection('acoes_da_visita').get();
        _gravarSincronizaveis<AcaoDaVisitaEntity>(
          _objectBox.acaoDaVisitaBox,
          [
            for (final doc in acoesDaVisitaSnapshot.docs)
              _comExclusao(
                  doc.data(),
                  AcaoDaVisitaEntity.fromFirestore(
                    doc.data(),
                    doc.id,
                    propRef.path,
                  )),
          ],
          AcaoDaVisitaEntity_.firestoreId,
        );
      } catch (e) {
        debugPrint('⚠️ Erro ao baixar ações da visita: $e');
        // Cota estourada aborta a etapa em vez de ser engolida: se fosse
        // engolida, o laco de checkpoint marcaria a etapa como concluida sem
        // ter baixado nada, e a retomada a pularia para sempre.
        if (ehErroDeCota(e)) rethrow;
      }
    }

    debugPrint('💰 $totalFinanceiro registro(s) financeiro(s) baixados');
    debugPrint('💊 $totalTratamentos tratamento(s) baixados');
    debugPrint(
        '📝 $totalVisitas visita(s) e $totalRecomendacoes recomendação(ões) baixadas');
  }

  // ==========================================================================
  // SINCRONIZAÇÃO DE ALTERAÇÕES LOCAIS PARA O FIRESTORE
  // ==========================================================================

  /// Sincroniza todas as alterações pendentes para o Firestore
  ///
  /// Uma rodada por vez: pedidos que chegam enquanto outra envia se juntam na
  /// próxima (ver [TravaDeEnvio.agendar]).
  Future<void> syncPendingChangesToFirestore() async {
    if (!_isOnline) {
      debugPrint('📴 Offline - sincronização adiada');
      return;
    }

    await _travaDeEnvio.agendar(_enviarPendencias);
  }

  Future<void> _enviarPendencias() async {
    if (!_isOnline) return;

    _updateStatus(SyncStatus.syncing);

    try {
      // Sincroniza entidades com needsSync = true. Propriedades primeiro: seus
      // filhos referenciam o path da propriedade (o Firestore não valida a
      // existência da ref, mas manter a ordem é mais coerente).
      await _syncModifiedPropriedades();
      await _syncModifiedAnimals();
      await _syncModifiedAcoes();
      await _syncModifiedTratamentos();
      await _syncModifiedFinanceiro();
      await _syncModifiedVendas();
      await _syncModifiedVisitas();

      // Processa operações pendentes na fila
      await _processPendingOperations();

      _updateStatus(SyncStatus.completed);
      debugPrint('✅ Sincronização de alterações concluída');
    } catch (e) {
      debugPrint('❌ Erro na sincronização: $e');
      _updateStatus(SyncStatus.error);
    }
  }

  /// Payload da propriedade, reanexando o produtor (`uidPersonProdutor`) quando
  /// já vinculado. Alinhado com `PropriedadeRepository.firestorePayloadFor`.
  Map<String, dynamic> _propriedadePayload(PropriedadeEntity prop) {
    final data = prop.toFirestore();
    if (prop.uidPersonProdutorPath != null) {
      data['uidPersonProdutor'] = _firestore.doc(prop.uidPersonProdutorPath!);
    }
    return BaseSyncRepository.carimbarLastModified(data);
  }

  /// Sincroniza propriedades modificadas localmente. A propriedade nasce com um
  /// firestoreId real e sobe sozinha ao reconectar (sem depender da ativação),
  /// via `set(merge)` idempotente. Backfill: propriedade legada sem firestoreId
  /// ganha um id gerado aqui.
  Future<void> _syncModifiedPropriedades() async {
    final modified = _objectBox.propriedadeBox
        .query(PropriedadeEntity_.needsSync.equals(true))
        .build()
        .find();

    for (final prop in modified) {
      try {
        if (prop.parentPath == null) continue;
        prop.firestoreId ??=
            _firestore.collection('${prop.parentPath}/propriedades').doc().id;

        // set-merge cobre create e update (incl. soft-delete via isDeleted no
        // payload) sem apagar o uidPersonProdutor vinculado na ativação.
        await _firestore
            .doc('${prop.parentPath}/propriedades/${prop.firestoreId}')
            .set(_propriedadePayload(prop), SetOptions(merge: true));
        prop.needsSync = false;
        prop.lastSynced = DateTime.now();
        _objectBox.propriedadeBox.put(prop);
      } catch (e) {
        debugPrint('❌ Erro ao sincronizar propriedade ${prop.firestoreId}: $e');
      }
    }

    if (modified.isNotEmpty) {
      debugPrint('🏡 ${modified.length} propriedade(s) sincronizada(s)');
    }
  }

  /// Sincroniza animais modificados localmente
  Future<void> _syncModifiedAnimals() async {
    final modified = _objectBox.animalBox
        .query(AnimalEntity_.needsSync.equals(true))
        .build()
        .find();

    var enviados = 0;
    for (final animal in modified) {
      try {
        if (animal.firestoreId != null && animal.parentPath != null) {
          // set-merge cobre create (id pré-gerado) e update idempotentemente.
          final docRef = _firestore.doc(
            '${animal.parentPath}/animaisProdutores/${animal.firestoreId}',
          );
          await docRef.set(_animalPayload(animal), SetOptions(merge: true));
          animal.needsSync = false;
          animal.lastSynced = DateTime.now();
          _objectBox.animalBox.put(animal);
          enviados++;
        } else if (animal.firestoreId == null &&
            animal.parentPath != null &&
            !animal.isDeleted) {
          // Novo animal (criado offline) - criar no Firestore e reconciliar.
          final collectionRef =
              _firestore.collection('${animal.parentPath}/animaisProdutores');
          final docRef = await collectionRef.add(_animalPayload(animal));
          animal.firestoreId = docRef.id;
          animal.needsSync = false;
          animal.lastSynced = DateTime.now();
          _objectBox.animalBox.put(animal);
          enviados++;
          _resolveAcoesParaAnimalSincronizado(animal);
        }
      } catch (e) {
        debugPrint('❌ Erro ao sincronizar animal ${animal.firestoreId}: $e');
      }
    }

    if (modified.isNotEmpty) {
      // Conta o que REALMENTE subiu: antes imprimia o total de pendentes, e
      // uma falha (ex.: permission-denied) aparecia no log como sucesso.
      debugPrint(
          '🐄 $enviados de ${modified.length} animal(is) sincronizado(s)');
    }
  }

  /// Payload da ação para o Firestore, reanexando as referências
  /// (`DocumentReference`) que a entity pura não constrói — `uidAnimalAnimaisProdutores`
  /// e `uidPropriedade`. Mantém o laço por-entidade alinhado com
  /// `AcaoRepository.firestorePayloadFor` (sem o qual as ações sincronizadas por
  /// aqui perderiam o vínculo com o animal/propriedade).
  Map<String, dynamic> _acaoPayload(AcaoEntity acao) {
    final data = acao.toFirestore();
    if (acao.uidAnimalAnimaisProdutoresPath != null) {
      data['uidAnimalAnimaisProdutores'] =
          _firestore.doc(acao.uidAnimalAnimaisProdutoresPath!);
    }
    if (acao.uidPropriedadePath != null) {
      data['uidPropriedade'] = _firestore.doc(acao.uidPropriedadePath!);
    }
    return BaseSyncRepository.carimbarLastModified(data);
  }

  /// Payload do animal para o Firestore, reanexando o vínculo com a propriedade
  /// (`uidTecnicoPropriedade` como `DocumentReference`) que a entity pura não
  /// constrói. Sem isto, animal criado offline sobe SEM o vínculo. Alinhado com
  /// `AnimalRepository.firestorePayloadFor`.
  Map<String, dynamic> _animalPayload(AnimalEntity animal) {
    final data = animal.toFirestore();
    if (animal.uidTecnicoPropriedadePath != null) {
      data['uidTecnicoPropriedade'] =
          _firestore.doc(animal.uidTecnicoPropriedadePath!);
    }
    return BaseSyncRepository.carimbarLastModified(data);
  }

  /// Sincroniza ações modificadas localmente
  Future<void> _syncModifiedAcoes() async {
    final modified = _objectBox.acaoBox
        .query(AcaoEntity_.needsSync.equals(true))
        .build()
        .find();

    for (final acao in modified) {
      try {
        if (acao.firestoreId != null &&
            acao.parentPath != null &&
            _acaoVinculoResolvido(acao)) {
          // set-merge cobre create (id pré-gerado) e update. A guarda de vínculo
          // segura ações sobre animal-offline LEGADO até o animal subir e a
          // cascata preencher `uidAnimalAnimaisProdutoresPath`.
          final docRef = _firestore.doc(
            '${acao.parentPath}/acoes/${acao.firestoreId}',
          );
          await docRef.set(_acaoPayload(acao), SetOptions(merge: true));
          acao.needsSync = false;
          acao.lastSynced = DateTime.now();
          _objectBox.acaoBox.put(acao);
        } else if (acao.firestoreId == null &&
            acao.parentPath != null &&
            !acao.isDeleted &&
            _acaoVinculoResolvido(acao)) {
          // Nova ação - criar no Firestore (não ressuscita soft-delete pendente;
          // não cria se o vínculo com animal-offline ainda não foi resolvido).
          final collectionRef =
              _firestore.collection('${acao.parentPath}/acoes');
          final docRef = await collectionRef.add(_acaoPayload(acao));
          acao.firestoreId = docRef.id;
          acao.needsSync = false;
          acao.lastSynced = DateTime.now();
          _objectBox.acaoBox.put(acao);
        }
      } catch (e) {
        debugPrint('❌ Erro ao sincronizar ação ${acao.firestoreId}: $e');
      }
    }

    if (modified.isNotEmpty) {
      debugPrint('📋 ${modified.length} ação(ões) sincronizada(s)');
    }
  }

  /// `true` se a ação NÃO tem dependência pendente de um animal criado offline:
  /// ou não referencia animal-offline (`uidAnimalOffline` vazio), ou o vínculo
  /// já foi resolvido (`uidAnimalAnimaisProdutoresPath` preenchido pela cascata
  /// [_resolveAcoesParaAnimalSincronizado] quando o animal sincronizou).
  ///
  /// Segura a criação de uma ação sobre animal-offline até o animal subir, para
  /// não gravar no Firestore uma ação SEM a `DocumentReference` do animal.
  bool _acaoVinculoResolvido(AcaoEntity acao) =>
      acao.uidAnimalOffline == null ||
      acao.uidAnimalOffline!.isEmpty ||
      acao.uidAnimalAnimaisProdutoresPath != null;

  /// Quando um animal criado offline finalmente sobe e ganha `firestoreId`,
  /// preenche o vínculo (`uidAnimalAnimaisProdutoresPath`) das ações criadas
  /// referenciando esse animal só pela identidade local (`uidAnimalOffline`) e
  /// as remarca para sync. Como `_syncModifiedAnimals` roda ANTES de
  /// `_syncModifiedAcoes` no mesmo ciclo, essas ações são criadas logo em
  /// seguida já com a `DocumentReference` correta do animal.
  void _resolveAcoesParaAnimalSincronizado(AnimalEntity animal) {
    final uidOffline = animal.uidAnimalOffline;
    if (uidOffline == null ||
        uidOffline.isEmpty ||
        animal.firestoreId == null) {
      return;
    }
    final novoPath =
        '${animal.parentPath}/animaisProdutores/${animal.firestoreId}';
    final pendentes = _objectBox.acaoBox
        .query(AcaoEntity_.uidAnimalOffline.equals(uidOffline))
        .build()
        .find()
        .where((a) => a.uidAnimalAnimaisProdutoresPath == null && !a.isDeleted)
        .toList();
    for (final acao in pendentes) {
      acao.uidAnimalAnimaisProdutoresPath = novoPath;
      acao.needsSync = true;
      _objectBox.acaoBox.put(acao);
    }
    if (pendentes.isNotEmpty) {
      debugPrint(
          '🔗 ${pendentes.length} ação(ões) vinculada(s) ao animal recém-sincronizado');
    }
  }

  /// Sincroniza tratamentos modificados localmente
  Future<void> _syncModifiedTratamentos() async {
    final modified = _objectBox.tratamentoBox
        .query(TratamentoEntity_.needsSync.equals(true))
        .build()
        .find();

    var enviados = 0;
    for (final tratamento in modified) {
      try {
        if (tratamento.parentPath == null) continue;
        if (tratamento.lastSynced != null && tratamento.firestoreId != null) {
          // Já está no servidor: `update` falha em vez de ressuscitar um
          // documento apagado lá (limpeza de duplicatas).
          final docRef = _firestore.doc(
            '${tratamento.parentPath}/tratamentos/${tratamento.firestoreId}',
          );
          await docRef.update(_payloadTratamento(tratamento));
        } else if (!tratamento.isDeleted) {
          // Nunca subiu. Antes era `collection.add()`: cada tentativa — rodada
          // repetida, envio da tela ainda em voo — criava outro documento, e o
          // receituário mostrava o animal duas vezes.
          await gravarNoIdDefinitivo(
            firestore: _firestore,
            colecaoPath: '${tratamento.parentPath}/tratamentos',
            firestoreId: tratamento.firestoreId,
            payload: _payloadTratamento(tratamento),
            fixarIdLocal: (id) {
              tratamento.firestoreId = id;
              _objectBox.tratamentoBox.put(tratamento);
            },
          );
        } else {
          continue;
        }
        tratamento.needsSync = false;
        tratamento.lastSynced = DateTime.now();
        _objectBox.tratamentoBox.put(tratamento);
        enviados++;
      } catch (e) {
        debugPrint(
            '❌ Erro ao sincronizar tratamento ${tratamento.firestoreId}: $e');
      }
    }

    if (modified.isNotEmpty) {
      debugPrint(
          '💊 $enviados de ${modified.length} tratamento(s) sincronizado(s)');
    }
  }

  /// Sincroniza dados financeiros modificados
  Future<void> _syncModifiedFinanceiro() async {
    final modified = _objectBox.financeiroBox
        .query(FinanceiroEntity_.needsSync.equals(true))
        .build()
        .find();

    for (final fin in modified) {
      try {
        // O entity guarda os caminhos; o Firestore espera DocumentReference.
        // Sem reanexar, as telas que filtram por `uidPropriedade` (indices
        // zootecnicos) nao encontrariam o documento.
        Map<String, dynamic> payload(FinanceiroEntity e) =>
            FinanceiroRepository(firestore: _firestore).payloadParaGravar(e);

        if (fin.parentPath == null) continue;
        if (fin.lastSynced != null && fin.firestoreId != null) {
          final docRef = _firestore.doc(
            '${fin.parentPath}/financeiro/${fin.firestoreId}',
          );
          await docRef.update(payload(fin));
        } else if (!fin.isDeleted) {
          // Novo registro: id definitivo + set(merge), como nos tratamentos.
          // O `add` criava um documento por tentativa.
          await gravarNoIdDefinitivo(
            firestore: _firestore,
            colecaoPath: '${fin.parentPath}/financeiro',
            firestoreId: fin.firestoreId,
            payload: payload(fin),
            fixarIdLocal: (id) {
              fin.firestoreId = id;
              _objectBox.financeiroBox.put(fin);
            },
          );
        } else {
          continue;
        }
        fin.needsSync = false;
        fin.lastSynced = DateTime.now();
        _objectBox.financeiroBox.put(fin);
      } catch (e) {
        debugPrint('❌ Erro ao sincronizar financeiro ${fin.firestoreId}: $e');
      }
    }

    if (modified.isNotEmpty) {
      debugPrint(
          '💰 ${modified.length} registro(s) financeiro(s) sincronizado(s)');
    }
  }

  /// Sincroniza vendas de animais modificadas. Mesmo molde do
  /// [_syncModifiedFinanceiro]: em erro (inclusive permissão negada) o
  /// registro continua `needsSync` e é reenviado no próximo ciclo.
  Future<void> _syncModifiedVendas() async {
    final modified = _objectBox.vendaAnimalBox
        .query(VendaAnimalEntity_.needsSync.equals(true))
        .build()
        .find();

    for (final venda in modified) {
      try {
        Map<String, dynamic> payload(VendaAnimalEntity e) =>
            VendaAnimalRepository(firestore: _firestore).payloadParaGravar(e);

        if (venda.parentPath == null) continue;
        switch (envioDaVenda(venda)) {
          case EnvioVenda.atualizar:
            await _firestore
                .doc('${venda.parentPath}/vendasAnimais/${venda.firestoreId}')
                .update(payload(venda));
          case EnvioVenda.criar:
            await gravarNoIdDefinitivo(
              firestore: _firestore,
              colecaoPath: '${venda.parentPath}/vendasAnimais',
              firestoreId: venda.firestoreId,
              payload: payload(venda),
              fixarIdLocal: (id) {
                venda.firestoreId = id;
                _objectBox.vendaAnimalBox.put(venda);
              },
            );
          case EnvioVenda.nadaAEnviar:
            venda.needsSync = false;
            _objectBox.vendaAnimalBox.put(venda);
            continue;
        }
        venda.needsSync = false;
        venda.lastSynced = DateTime.now();
        _objectBox.vendaAnimalBox.put(venda);
      } catch (e) {
        debugPrint('❌ Erro ao sincronizar venda ${venda.firestoreId}: $e');
      }
    }
  }

  /// Payload do tratamento, com as referências reanexadas e o carimbo.
  ///
  /// Delega ao repositório: enquanto cada caminho de escrita montava o seu, a
  /// criação online (que passa pelo repositório) subia sem os vínculos e este
  /// laço subia com eles.
  Map<String, dynamic> _payloadTratamento(TratamentoEntity t) =>
      TratamentoRepository(firestore: _firestore).payloadParaGravar(t);

  /// Payload da visita, com referências, datas e carimbo. Delega ao
  /// repositório pelo mesmo motivo do tratamento: uma definição só.
  Map<String, dynamic> _payloadVisita(ResumoVisitaEntity v) =>
      ResumoVisitaRepository(firestore: _firestore).payloadParaGravar(v);

  /// Mantém nas visitas baixadas as assinaturas que ainda não subiram ao
  /// Storage (ver [assinaturaAposDownload]).
  List<ResumoVisitaEntity> _preservarAssinaturasLocais(
      List<ResumoVisitaEntity> baixadas) {
    final ids = [
      for (final v in baixadas)
        if (v.firestoreId != null) v.firestoreId!,
    ];
    if (ids.isEmpty) return baixadas;
    final locais = {
      for (final v in _objectBox.resumoVisitaBox
          .query(ResumoVisitaEntity_.firestoreId.oneOf(ids).and(
              ResumoVisitaEntity_.assinaturaTecnico
                  .startsWith(prefixoAssinaturaLocal)
                  .or(ResumoVisitaEntity_.assinaturaProdutor
                      .startsWith(prefixoAssinaturaLocal))))
          .build()
          .find())
        v.firestoreId: v,
    };
    if (locais.isEmpty) return baixadas;
    for (final v in baixadas) {
      final local = locais[v.firestoreId];
      if (local == null) continue;
      v.assinaturaTecnico = assinaturaAposDownload(
          local: local.assinaturaTecnico, baixada: v.assinaturaTecnico);
      v.assinaturaProdutor = assinaturaAposDownload(
          local: local.assinaturaProdutor, baixada: v.assinaturaProdutor);
    }
    return baixadas;
  }

  /// Sincroniza visitas modificadas
  Future<void> _syncModifiedVisitas() async {
    // Sem await: o upload das imagens não segura o resto do sync. A visita
    // sobe já agora sem a assinatura local (o payload a omite) e ganha a URL
    // quando o arquivo chegar ao Storage.
    unawaited(AssinaturasLocais.enviarPendentes());

    final modified = _objectBox.resumoVisitaBox
        .query(ResumoVisitaEntity_.needsSync.equals(true))
        .build()
        .find();

    for (final visita in modified) {
      try {
        if (visita.firestoreId != null && visita.parentPath != null) {
          final docRef =
              _firestore.doc('resumo_da_visita/${visita.firestoreId}');
          // `set(merge)` e não `update`: com id pré-gerado o documento pode
          // ainda não existir no Firestore na primeira subida.
          await docRef.set(_payloadVisita(visita), SetOptions(merge: true));
          visita.needsSync = false;
          visita.lastSynced = DateTime.now();
          _objectBox.resumoVisitaBox.put(visita);
        } else if (visita.firestoreId == null &&
            visita.parentPath != null &&
            !visita.isDeleted) {
          // Nova visita (criada offline) - criar no Firestore e reconciliar.
          final collectionRef = _firestore.collection('resumo_da_visita');
          final docRef = await collectionRef.add(_payloadVisita(visita));
          visita.firestoreId = docRef.id;
          visita.needsSync = false;
          visita.lastSynced = DateTime.now();
          _objectBox.resumoVisitaBox.put(visita);
        }
      } catch (e) {
        debugPrint('❌ Erro ao sincronizar visita ${visita.firestoreId}: $e');
      }
    }

    if (modified.isNotEmpty) {
      debugPrint('📝 ${modified.length} visita(s) sincronizada(s)');
    }
  }

  /// Processa operações pendentes da fila
  Future<void> _processPendingOperations() async {
    final pendingOps = _objectBox.pendingOperationBox
        .query()
        .order(PendingOperationEntity_.priority)
        .order(PendingOperationEntity_.createdAt)
        .build()
        .find();

    for (final op in pendingOps) {
      try {
        await _executePendingOperation(op);
        _objectBox.pendingOperationBox.remove(op.id);
      } catch (e) {
        op.retryCount++;
        op.lastError = e.toString();
        _objectBox.pendingOperationBox.put(op);

        if (op.retryCount >= 5) {
          debugPrint('⚠️ Operação ${op.id} excedeu máximo de tentativas');
        }
      }
    }

    if (pendingOps.isNotEmpty) {
      debugPrint(
          '📤 ${pendingOps.length} operação(ões) pendente(s) processada(s)');
    }
  }

  Future<void> _executePendingOperation(PendingOperationEntity op) async {
    if (op.documentPath == null) return;

    final docRef = _firestore.doc(op.documentPath!);
    final data =
        op.dataJson != null ? QueuePayloadCodec.decode(op.dataJson!) : null;

    switch (op.operationType) {
      case 'CREATE':
        await _executeQueuedCreate(op, docRef, data);
        break;
      case 'UPDATE':
        if (data != null) {
          await docRef.update(BaseSyncRepository.carimbarLastModified(data));
        }
        break;
      case 'DELETE':
        // Inclui DELETEs enfileirados por versões anteriores do app.
        await marcarExcluido(docRef);
        break;
    }
  }

  /// Executa um CREATE da fila relendo o ESTADO ATUAL da entity (em vez do
  /// snapshot capturado no enqueue) e reconciliando a entity local depois.
  ///
  /// Duas correções num passo, válidas para os repositórios SEM laço próprio
  /// (os com laço não enfileiram CREATE):
  /// 1. **Snapshot velho**: a fila guardava o payload do momento do enqueue, então
  ///    uma edição feita offline DEPOIS do enqueue e ANTES do reconnect se perdia.
  ///    Relendo `entity.toFirestore()` aqui, o doc sobe com o estado mais recente.
  /// 2. **Reconcile**: a fila não gravava `firestoreId`/`needsSync` de volta —
  ///    deixando a entity dirty (edição futura virava no-op; duplicata via
  ///    listener). Como o doc é criado em `.../{collectionName}/{objectboxId}`,
  ///    `docRef.id` é o `firestoreId` e o id local é o último segmento do path.
  ///
  /// Se a entity foi soft-deletada offline antes do 1º sync, NÃO a cria (não
  /// ressuscita). Para coleções sem acessor (ex.: tabelas de referência) cai no
  /// snapshot da fila, sem reconciliar.
  Future<void> _executeQueuedCreate(
    PendingOperationEntity op,
    DocumentReference<Map<String, dynamic>> docRef,
    Map<String, dynamic>? snapshot,
  ) async {
    final objectboxId = int.tryParse(op.documentPath?.split('/').last ?? '');
    final accessor = _accessorFor(op.collectionName);
    final current = (accessor != null && objectboxId != null)
        ? accessor.get(objectboxId)
        : null;

    if (current != null && current.isDeleted) return; // não ressuscita

    final payload = current?.toFirestore() ?? snapshot;
    if (payload == null) return;
    await docRef.set(BaseSyncRepository.carimbarLastModified(payload));

    if (current != null && accessor != null) {
      current.firestoreId = docRef.id;
      current.needsSync = false;
      current.lastSynced = DateTime.now();
      accessor.put(current);
    }
  }

  /// Acessor `get`/`put` tipado da box de uma coleção SEM laço próprio. Retorna
  /// `null` para coleções com laço (que não passam CREATE pela fila) e tabelas
  /// de referência. Reusado para reler o estado atual e reconciliar no CREATE.
  ({SyncableEntity? Function(int id) get, void Function(SyncableEntity e) put})?
      _accessorFor(String? collectionName) {
    switch (collectionName) {
      case 'person':
        return (
          get: _objectBox.personBox.get,
          put: (e) => _objectBox.personBox.put(e as PersonEntity),
        );
      case 'tecnico':
        return (
          get: _objectBox.tecnicoBox.get,
          put: (e) => _objectBox.tecnicoBox.put(e as TecnicoEntity),
        );
      case 'produtor':
        return (
          get: _objectBox.produtorBox.get,
          put: (e) => _objectBox.produtorBox.put(e as ProdutorEntity),
        );
      case 'propriedades':
        return (
          get: _objectBox.propriedadeBox.get,
          put: (e) => _objectBox.propriedadeBox.put(e as PropriedadeEntity),
        );
      case 'acoes_da_visita':
        return (
          get: _objectBox.acaoDaVisitaBox.get,
          put: (e) => _objectBox.acaoDaVisitaBox.put(e as AcaoDaVisitaEntity),
        );
      case 'acoesSanitario':
        return (
          get: _objectBox.acaoSanitarioBox.get,
          put: (e) => _objectBox.acaoSanitarioBox.put(e as AcaoSanitarioEntity),
        );
      case 'recomendacoes':
        return (
          get: _objectBox.recomendacaoBox.get,
          put: (e) => _objectBox.recomendacaoBox.put(e as RecomendacaoEntity),
        );
    }
    return null;
  }

  // ==========================================================================
  // VERIFICAÇÃO E SINCRONIZAÇÃO INCREMENTAL
  // ==========================================================================

  /// Marca de reparo (uma vez por instalação) do path das propriedades.
  static const _kReparoPathPropriedades = 'reparo_path_propriedades_v1';

  /// Reparo pontual para instalações que já sincronizaram antes da correção:
  /// o download antigo lia as propriedades de `produtor/{id}/propriedades` (path
  /// errado) e gravava o `parentPath` do produtor, então elas nunca casavam com
  /// as queries da UI (que usam `tecnico/{id}`). Re-baixa SÓ as propriedades,
  /// corrigindo o `parentPath` — não força um download completo.
  Future<void> repararPathPropriedades(String userId) async {
    if (!_isOnline) return;

    final marca = _objectBox.syncMetadataBox
        .query(
            SyncMetadataEntity_.collectionName.equals(_kReparoPathPropriedades))
        .build()
        .findFirst();
    if (marca != null && marca.initialSyncComplete) return;

    try {
      final tecnicoRef = await _downloadTecnico(userId);
      await _downloadTodasPropriedades(tecnicoRef, userId);
      _updateSyncMetadata(_kReparoPathPropriedades, DateTime.now(),
          complete: true);
      debugPrint('🛠️ Reparo do path das propriedades concluído');
    } catch (e) {
      // Sem marcar como concluído: tenta de novo no próximo login.
      debugPrint('⚠️ Falha ao reparar o path das propriedades: $e');
    }
  }

  static const _kReparoVinculosVisitas = 'reparo_vinculos_receituario_v2';

  /// Reenvia as visitas locais para completar, no servidor, os vínculos que
  /// faltaram.
  ///
  /// Visita criada ONLINE subia com cinco campos e nenhuma referência, porque a
  /// reanexação vivia só no laço de reenvio daqui. O documento existe, mas o
  /// download de visitas filtra por `uidPropriedade`: o receituário não chegava
  /// ao produtor, e o técnico perderia essas visitas ao sair da conta. O
  /// payload agora é o do repositório (completo), então basta marcar as visitas
  /// como pendentes: o push reescreve cada uma com `set(merge)`, que acrescenta
  /// campo e não apaga nada.
  ///
  /// Uma vez por instalação (marca em `SyncMetadata`), e só em aparelho de
  /// TÉCNICO: o produtor não reescreve documento de visita que não é dele.
  Future<void> repararVinculosDeVisitas() async {
    if (!_isOnline) return;

    final marca = _objectBox.syncMetadataBox
        .query(
            SyncMetadataEntity_.collectionName.equals(_kReparoVinculosVisitas))
        .build()
        .findFirst();
    if (marca != null && marca.initialSyncComplete) return;

    if (!ehAparelhoDeTecnico(
      tecnicoPath: _tecnicoRefLocal()?.path,
      propriedades: _objectBox.propriedadeBox.getAll(),
    )) {
      return;
    }

    try {
      final aReenviar =
          _objectBox.resumoVisitaBox.getAll().where(precisaReenviarVinculo);
      if (aReenviar.isEmpty) {
        _updateSyncMetadata(_kReparoVinculosVisitas, DateTime.now(),
            complete: true);
        return;
      }

      for (final visita in aReenviar) {
        visita.needsSync = true;
      }
      _objectBox.resumoVisitaBox.putMany(aReenviar.toList());
      debugPrint('🛠️ ${aReenviar.length} visita(s) marcada(s) para reenvio');

      // Tratamentos e recomendações têm o mesmo defeito de origem: subiram sem
      // `uidAnimal`/`uidResumoDaVisita`, e sem o vínculo com a visita o
      // receituário não agrupa o tratamento na seção da recomendação.
      final tratamentos =
          _objectBox.tratamentoBox.getAll().where(jaSubiu).toList();
      for (final t in tratamentos) {
        t.needsSync = true;
      }
      _objectBox.tratamentoBox.putMany(tratamentos);

      final recomendacoes =
          _objectBox.recomendacaoBox.getAll().where(jaSubiu).toList();
      debugPrint('🛠️ ${tratamentos.length} tratamento(s) e '
          '${recomendacoes.length} recomendação(ões) para reenvio');

      // Pela trava: estes laços são os mesmos do push e não podem rodar junto
      // com uma rodada dele.
      await _travaDeEnvio.executar(() async {
        await _syncModifiedVisitas();
        await _syncModifiedTratamentos();
      });
      // Recomendação não tem laço próprio: sobe pelo repositório.
      final repoRecomendacao = RecomendacaoRepository(firestore: _firestore);
      for (final r in recomendacoes) {
        await repoRecomendacao.save(r);
      }
      final pendentes = _objectBox.resumoVisitaBox
          .query(ResumoVisitaEntity_.needsSync.equals(true))
          .build()
          .count();
      if (pendentes == 0) {
        _updateSyncMetadata(_kReparoVinculosVisitas, DateTime.now(),
            complete: true);
        debugPrint('🛠️ Vínculos das visitas reparados');
      } else {
        // Sem marcar: o que sobrou tenta de novo no próximo login.
        debugPrint('⚠️ $pendentes visita(s) ainda pendente(s) de reenvio');
      }
    } catch (e) {
      debugPrint('⚠️ Falha ao reparar os vínculos das visitas: $e');
    }
  }

  /// Rebaixa apenas os dados do técnico do Firestore (limites/plano, contadores)
  /// e atualiza a `TecnicoEntity` local. Diferente do técnico, esses valores
  /// costumam mudar no backend (mudança de plano) sem qualquer escrita no app,
  /// então precisam ser puxados; o `performFullDownload` só roda no 1º login.
  /// Chamado ao abrir o app (logado) e ao voltar online. No-op se offline.
  Future<void> refreshTecnico(String userId) async {
    if (!_isOnline) return;
    _lastUserId = userId;
    // Um download completo em progresso já baixa o técnico — evita corrida de
    // escrita concorrente na mesma box.
    if (_currentStatus == SyncStatus.syncing) return;
    try {
      await _downloadTecnico(userId);
      debugPrint('👨‍⚕️ Dados do técnico atualizados');
    } catch (e) {
      debugPrint('⚠️ Falha ao atualizar dados do técnico: $e');
    }
  }

  /// Verifica se precisa de sincronização inicial
  bool needsInitialSync() {
    final metadata = _objectBox.syncMetadataBox
        .query(SyncMetadataEntity_.collectionName.equals('initial_download'))
        .build()
        .findFirst();

    return metadata == null || !metadata.initialSyncComplete;
  }

  /// Traz do Firestore o que mudou desde a última sincronização.
  ///
  /// Duas queries delta (animais e ações) em vez de reler coleções inteiras.
  /// É a rede de segurança do [iniciarEscutaRemota]: roda no ciclo periódico e
  /// ao reconectar, e cobre o que o listener não viu (app fechado, listener
  /// derrubado).
  ///
  /// Técnico e produtor usam os mesmos alvos da escuta ([alvosDeEscuta]). Antes
  /// era no-op para o produtor, que só recebia animais novos no login seguinte.
  ///
  /// Documentos sem o campo `lastModified` são invisíveis a um filtro de
  /// intervalo. Isso é esperado: o carimbo só passou a existir a partir da
  /// versão que introduziu o pull, e o download completo (sem filtro) continua
  /// trazendo a base inteira no primeiro login.
  Future<void> _pullRemoteChanges() async {
    // Timer, reconexão, abertura e retorno do app podem disparar juntos; um
    // pull por vez basta (o seguinte relê a mesma janela).
    if (!_isOnline || _puxando) return;
    _puxando = true;
    try {
      await _pullRemoteChangesAgora();
    } finally {
      _puxando = false;
    }
  }

  bool _puxando = false;

  Future<void> _pullRemoteChangesAgora() async {
    final alvos = _alvosLocais();
    if (alvos.isEmpty) return;

    final animais = await _pullColecao(
      etapa: SyncEtapa.animais,
      alvos: alvos.where((a) => a.tipo == TipoEscuta.animais).toList(),
    );
    final acoes = await _pullColecao(
      etapa: SyncEtapa.acoes,
      alvos: alvos.where((a) => a.tipo == TipoEscuta.acoes).toList(),
    );
    // Receituário: visitas, tratamentos e recomendações dividem a marca da
    // etapa `financeiro`, a mesma que o download completo usa para eles.
    final receituario = await _pullColecao(
      etapa: SyncEtapa.financeiro,
      alvos:
          alvos.where((a) => _etapaDe(a.tipo) == SyncEtapa.financeiro).toList(),
    );
    if (animais && acoes && receituario) _registrarPullNoServidor();
  }

  static const String _kUltimoPullServidor = 'ultimo_pull_servidor';

  /// Quando o aparelho conseguiu, pela última vez, ler TUDO do servidor (não
  /// do cache). Base da rede de segurança de [puxarAlteracoes].
  void _registrarPullNoServidor() {
    final linha = _marcaPorChave(_kUltimoPullServidor) ??
        SyncMetadataEntity(collectionName: _kUltimoPullServidor);
    linha.lastIncrementalSync = DateTime.now().toUtc();
    _objectBox.syncMetadataBox.put(linha);
  }

  /// `lastModified` (hora do servidor) de cada documento recebido.
  static Iterable<DateTime?> _lastModifiedDe(
          List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) =>
      docs.map((d) {
        final v = d.data()['lastModified'];
        return v is Timestamp ? v.toDate() : null;
      });

  /// Executa o delta de UMA etapa (em todos os alvos dela) e avança a marca.
  ///
  /// A leitura é SÓ do servidor: com internet instável o `get()` padrão
  /// devolve o cache sem erro, e a marca avançava sobre dados que não tinham
  /// descido (aparelho que volta depois de dias parado ficava "congelado").
  /// A marca avança para o `lastModified` mais recente recebido — hora do
  /// servidor, não do relógio do aparelho. Devolve `true` se leu tudo.
  Future<bool> _pullColecao({
    required SyncEtapa etapa,
    required List<AlvoEscuta> alvos,
    // Falso quando só uma parte dos alvos da etapa foi lida (o receituário de
    // uma propriedade): avançar a marca da etapa pularia as visitas.
    bool avancarMarcaDaEtapa = true,
  }) async {
    final chaveEtapa = SyncCheckpoint.chaveDe(etapa);
    final recebidosDaEtapa = <DateTime?>[];

    try {
      // Cada alvo le a SUA marca: os de escuta compartilham a da etapa, os de
      // pull tem a propria. Ver [chaveDeMarca].
      for (final alvo in alvos) {
        final chave = chaveDeMarca(alvo, chaveEtapa);
        final marca = _marcaPorChave(chave);
        final desde = JanelaPull.desde(marca?.lastIncrementalSync);

        final snapshot = await _consultaDelta(alvo, desde)
            .get(const GetOptions(source: Source.server));
        if (snapshot.docs.isNotEmpty) {
          _aplicarDelta(alvo, snapshot.docs);
          debugPrint('↓ ${snapshot.docs.length} ${etapa.name} atualizado(s)');
        }
        final recebidos = _lastModifiedDe(snapshot.docs).toList();

        // So os alvos de pull avancam aqui: a marca da etapa e avancada uma
        // vez no fim, depois de todos os alvos dela terem sido lidos.
        if (alvo.apenasPull) {
          _avancarMarca(chave, marca, recebidos);
        } else {
          recebidosDaEtapa.addAll(recebidos);
        }
      }
      if (avancarMarcaDaEtapa) {
        _avancarMarca(chaveEtapa, _marcaPorChave(chaveEtapa), recebidosDaEtapa);
      }
      return true;
    } catch (e) {
      // Pull é oportunista: falhar aqui não pode derrubar o push que vem em
      // seguida nem marcar o app como quebrado. Sem servidor (offline ou
      // instável) cai aqui e a marca NÃO avança.
      debugPrint('⚠️ Pull de ${etapa.name} falhou: $e');
      return false;
    }
  }

  /// Etapa cuja marca de sincronização vale para este tipo de escuta. O
  /// receituário (visitas, tratamentos, recomendações) compartilha a marca da
  /// etapa `financeiro`, que é a que o download completo usa para ele.
  static SyncEtapa _etapaDe(TipoEscuta tipo) => switch (tipo) {
        TipoEscuta.animais => SyncEtapa.animais,
        TipoEscuta.acoes => SyncEtapa.acoes,
        TipoEscuta.visitas ||
        TipoEscuta.tratamentos ||
        TipoEscuta.recomendacoes ||
        TipoEscuta.vendas =>
          SyncEtapa.financeiro,
      };

  SyncMetadataEntity? _marcaDe(SyncEtapa etapa) =>
      _marcaPorChave(SyncCheckpoint.chaveDe(etapa));

  SyncMetadataEntity? _marcaPorChave(String chave) => _objectBox.syncMetadataBox
      .query(SyncMetadataEntity_.collectionName.equals(chave))
      .build()
      .findFirst();

  void _avancarMarca(
      String chave, SyncMetadataEntity? marca, Iterable<DateTime?> recebidos) {
    final nova = marcaApos(
        atual: marca?.lastIncrementalSync, lastModifiedRecebidos: recebidos);
    if (nova == null || nova == marca?.lastIncrementalSync) return;
    final linha = marca ?? SyncMetadataEntity(collectionName: chave);
    linha.lastIncrementalSync = nova;
    _objectBox.syncMetadataBox.put(linha);
  }

  List<AlvoEscuta> _alvosLocais() => alvosDeEscuta(
        tecnicoPath: _tecnicoRefLocal()?.path,
        propriedades: _objectBox.propriedadeBox.getAll(),
        // No aparelho do tecnico, tratamentos e recomendacoes entram so para as
        // propriedades com visita recente — e so no pull. Ver [apenasPull].
        propriedadesComVisita: propriedadesComVisitaRecente(
          _objectBox.resumoVisitaBox.getAll(),
          agora: DateTime.now(),
        ),
      );

  Query<Map<String, dynamic>> _consultaDelta(AlvoEscuta alvo, DateTime desde) {
    Query<Map<String, dynamic>> query = _firestore.collection(alvo.colecaoPath);
    if (alvo.campoFiltro != null) {
      query = query.where(alvo.campoFiltro!,
          isEqualTo: _firestore.doc(alvo.valorRefPath!));
    }
    return query.where('lastModified',
        isGreaterThan: Timestamp.fromDate(desde));
  }

  void _aplicarDelta(
    AlvoEscuta alvo,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    switch (alvo.tipo) {
      case TipoEscuta.animais:
        _salvarAnimais(docs, alvo.parentPath);
      case TipoEscuta.acoes:
        _salvarAcoes(docs, alvo.parentPath);
      case TipoEscuta.visitas:
        _gravarSincronizaveis<ResumoVisitaEntity>(
          _objectBox.resumoVisitaBox,
          _preservarAssinaturasLocais([
            for (final doc in docs)
              _comExclusao(
                  doc.data(),
                  ResumoVisitaEntity.fromFirestore(doc.data(), doc.id,
                      parentPath: alvo.parentPath)),
          ]),
          ResumoVisitaEntity_.firestoreId,
        );
      case TipoEscuta.tratamentos:
        _gravarSincronizaveis<TratamentoEntity>(
          _objectBox.tratamentoBox,
          [
            for (final doc in docs)
              _comExclusao(
                  doc.data(),
                  TratamentoEntity.fromFirestore(doc.data(), doc.id,
                      parentPath: alvo.parentPath)),
          ],
          TratamentoEntity_.firestoreId,
        );
      case TipoEscuta.recomendacoes:
        _gravarSincronizaveis<RecomendacaoEntity>(
          _objectBox.recomendacaoBox,
          [
            for (final doc in docs)
              _comExclusao(
                  doc.data(),
                  RecomendacaoEntity.fromFirestore(doc.data(), doc.id,
                      parentPath: alvo.parentPath)),
          ],
          RecomendacaoEntity_.firestoreId,
        );
      case TipoEscuta.vendas:
        _gravarSincronizaveis<VendaAnimalEntity>(
          _objectBox.vendaAnimalBox,
          [
            for (final doc in docs)
              _comExclusao(
                  doc.data(),
                  VendaAnimalEntity.fromFirestore(doc.data(), doc.id,
                      parentPath: alvo.parentPath)),
          ],
          VendaAnimalEntity_.firestoreId,
        );
    }
  }

  // ---------------------------------------------------------------------------
  // Escuta em tempo real
  // ---------------------------------------------------------------------------

  final Map<AlvoEscuta, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _escutas = {};

  /// Abre um listener por alvo, cada um filtrado por `lastModified` a partir
  /// da marca da etapa.
  ///
  /// Os 40 listeners antigos (`RemoteSyncListenersService`) foram trocados
  /// pelo pull porque reliam a coleção INTEIRA a cada attach. Com o filtro de
  /// intervalo, o attach só lê o que mudou desde a última sincronização — e a
  /// partir daí cada gravação de outro aparelho chega em segundos. Sem isto, a
  /// bezerra de um parto lançado pelo técnico só aparecia para o produtor no
  /// login seguinte.
  ///
  /// Idempotente: fecha as escutas anteriores antes de abrir as novas (troca
  /// de conta, propriedades novas).
  void iniciarEscutaRemota() {
    pararEscutaRemota();

    for (final alvo in _alvosLocais()) {
      // Alvo de pull nao abre conexao: e o que evita as 60 escutas de um
      // tecnico com 30 propriedades.
      if (alvo.apenasPull) continue;

      final etapa = _etapaDe(alvo.tipo);
      final desde = JanelaPull.desde(_marcaDe(etapa)?.lastIncrementalSync);

      _escutas[alvo] = _consultaDelta(alvo, desde).snapshots().listen(
        (snapshot) {
          final mudados = {
            for (final c in snapshot.docChanges)
              if (c.type != DocumentChangeType.removed) c.doc.id,
          };
          // Eco da própria escrita ainda não confirmada: o ObjectBox já tem o
          // dado, e o `lastModified` ainda é nulo (serverTimestamp pendente).
          final docs = [
            for (final d in snapshot.docs)
              if (mudados.contains(d.id) && !d.metadata.hasPendingWrites) d,
          ];
          if (docs.isEmpty) return;
          _aplicarDelta(alvo, docs);
          debugPrint('⚡ ${docs.length} ${alvo.tipo.name} em tempo real');
        },
        onError: (Object e) =>
            debugPrint('⚠️ Escuta de ${alvo.tipo.name} caiu: $e'),
      );
    }
    debugPrint('👂 ${_escutas.length} escuta(s) remota(s) ativa(s)');
  }

  /// Fecha todas as escutas (logout, dispose).
  void pararEscutaRemota() {
    for (final escuta in _escutas.values) {
      escuta.cancel();
    }
    _escutas.clear();
  }

  /// Puxa agora o que mudou no Firestore, sem esperar o ciclo de 5 minutos.
  ///
  /// Chamado quando o app abre com sessão salva e quando volta do segundo
  /// plano: o timer periódico só corre com o app na tela, então o técnico que
  /// abria o app para ver o que o produtor lançou esperava até 5 minutos pelo
  /// receituário. Antes do primeiro download completo não faz nada.
  Future<void> puxarAlteracoes() async {
    if (needsInitialSync()) return;
    if (await _ressincronizarSeParadoHaMuitoTempo()) return;
    await _pullRemoteChanges();
  }

  bool _ressincronizando = false;

  /// Rede de segurança: aparelho que ficou mais de [kLimiteSemSincronizar]
  /// sem falar com o servidor (ex.: celular na manutenção) refaz o download
  /// completo sozinho — o que antes exigia deslogar.
  Future<bool> _ressincronizarSeParadoHaMuitoTempo() async {
    if (!_isOnline || _ressincronizando) return false;
    if (!precisaRessincronizar(
      ultimoPullServidor:
          _marcaPorChave(_kUltimoPullServidor)?.lastIncrementalSync,
      agora: DateTime.now(),
    )) {
      return false;
    }
    debugPrint('🔁 Aparelho parado há mais de '
        '${kLimiteSemSincronizar.inDays} dias: refazendo o download completo');
    try {
      await ressincronizarTudo();
      return true;
    } catch (e) {
      debugPrint('⚠️ Ressincronização completa falhou: $e');
      return false;
    }
  }

  /// Baixa tudo de novo do servidor sem deslogar (botão "Sincronizar tudo de
  /// novo" do perfil e rede de segurança do aparelho parado). Envia as
  /// pendências locais ANTES, para o download não passar por cima delas.
  /// Lança [SyncOfflineException] sem internet e repassa outras falhas.
  Future<void> ressincronizarTudo() async {
    if (!_isOnline) throw const SyncOfflineException();
    if (_ressincronizando) return;
    final userId = FirebaseAuth.instance.currentUser?.uid ?? _lastUserId;
    if (userId == null) throw StateError('Nenhum usuário logado.');

    _ressincronizando = true;
    try {
      await syncPendingChangesToFirestore();
      await performFullDownload(
        userId: userId,
        // Técnico "fantasma" (doc de técnico com o uid de um produtor): só é
        // técnico quem é dono de alguma propriedade local.
        ehProdutor: !ehAparelhoDeTecnico(
          tecnicoPath: _tecnicoRefLocal()?.path,
          propriedades: _objectBox.propriedadeBox.getAll(),
        ),
      );
      _registrarPullNoServidor();
      iniciarEscutaRemota();
    } finally {
      _ressincronizando = false;
    }
  }

  /// Puxa os tratamentos e recomendações de UMA propriedade, para o técnico
  /// ver no receituário o que o produtor acabou de lançar (IATF, CG II...).
  ///
  /// No técnico essas coleções não têm escuta em tempo real (seriam duas
  /// conexões por propriedade) e o pull periódico só as cobre a cada 5 minutos
  /// e só com visita recente — ver [alvosDoReceituario]. No produtor elas já
  /// são escutadas em tempo real, e aqui não faz nada.
  Future<void> puxarReceituario(String propriedadePath) async {
    if (!_isOnline || propriedadePath.isEmpty || needsInitialSync()) return;
    if (!ehAparelhoDeTecnico(
      tecnicoPath: _tecnicoRefLocal()?.path,
      propriedades: _objectBox.propriedadeBox.getAll(),
    )) {
      return;
    }
    await _pullColecao(
      etapa: SyncEtapa.financeiro,
      alvos: alvosDoReceituario(propriedadePath),
      avancarMarcaDaEtapa: false,
    );
  }

  /// Busca as vendas de animais de uma propriedade (ao abrir a aba Vendas).
  /// Vale para técnico e produtor: as vendas não têm escuta em tempo real.
  Future<void> puxarVendas(String propriedadePath) async {
    if (!_isOnline || propriedadePath.isEmpty || needsInitialSync()) return;
    await _pullColecao(
      etapa: SyncEtapa.financeiro,
      alvos: alvosDeVendas(propriedadePath),
      avancarMarcaDaEtapa: false,
    );
  }

  /// Inicia sincronização periódica em background
  void startPeriodicSync({Duration interval = const Duration(minutes: 5)}) {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(interval, (_) async {
      if (_isOnline) {
        // Pull antes do push: alteracao remota entra no ObjectBox antes de o
        // push decidir o que ainda esta pendente.
        await _pullRemoteChanges();
        await syncPendingChangesToFirestore();
      }
    });
  }

  /// Para sincronização periódica
  void stopPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
  }

  void _updateSyncMetadata(
    String collection,
    DateTime timestamp, {
    bool complete = false,
  }) {
    var metadata = _objectBox.syncMetadataBox
        .query(SyncMetadataEntity_.collectionName.equals(collection))
        .build()
        .findFirst();

    if (metadata == null) {
      metadata = SyncMetadataEntity(
        collectionName: collection,
        lastFullSync: timestamp,
        initialSyncComplete: complete,
      );
    } else {
      metadata.lastFullSync = timestamp;
      if (complete) metadata.initialSyncComplete = true;
    }

    _objectBox.syncMetadataBox.put(metadata);
  }

  /// Adiciona operação à fila de pendências (para operações offline)
  void queueOperation({
    required String operationType,
    required String collectionName,
    required String documentPath,
    String? firestoreId,
    Map<String, dynamic>? data,
    int priority = 3,
  }) {
    final op = PendingOperationEntity(
      operationType: operationType,
      collectionName: collectionName,
      documentPath: documentPath,
      firestoreId: firestoreId,
      dataJson: data != null ? QueuePayloadCodec.encode(data) : null,
      createdAt: DateTime.now(),
      priority: priority,
    );

    _objectBox.pendingOperationBox.put(op);

    if (_isOnline) {
      syncPendingChangesToFirestore();
    }
  }

  /// Limpa todos os dados locais (para logout)
  Future<void> clearLocalData() async {
    await _objectBox.clearAllData();
    _initialSyncComplete = false;
  }

  void dispose() {
    pararEscutaRemota();
    _connectivitySubscription?.cancel();
    _periodicSyncTimer?.cancel();
    _statusController.close();
    _progressController.close();
    _instance = null;
  }
}

/// Status da sincronização
enum SyncStatus {
  idle,
  syncing,
  completed,
  error,
  offline,
}

/// Progresso da sincronizacao. Carrega apenas fatos — etapa e quantos de
/// quantos. Ritmo e ETA sao derivados na apresentacao pelo `SyncRateEstimator`.
class SyncProgress {
  const SyncProgress({
    required this.etapa,
    required this.message,
    required this.progress,
    this.atual,
    this.total,
  });

  final SyncEtapa etapa;
  final String message;
  final double progress;

  /// Preenchidos so nas etapas que sabem contar (animais, acoes).
  final int? atual;
  final int? total;
}
