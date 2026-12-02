import '/data/objectbox/index.dart';
import '/core/ui/abas_pilula.dart';
import '/core/ui/cabecalho_tela.dart';
import '/app/theme/flutter_flow_theme.dart';
import '/core/ui/flutter_flow_util.dart';
import '/features/financeiro/presentation/pages/editar_relatorio_financeiro_page.dart';
import '/features/financeiro/presentation/pages/novo_relatorio_financeiro_page.dart';
import '/core/services/pdf_comum.dart';
import '/core/services/pdf_leite.dart';
import '/core/services/pdf_vendas_animais.dart'
    show montarPdfVendasAnimais, nomeArquivoVendas;
import '/domain/financeiro/relatorio_leite.dart';
import '/domain/financeiro/relatorio_vendas.dart';
import '/domain/financeiro/vendas_por_mes.dart';
import '/features/financeiro/presentation/widgets/relatorio_leite_view.dart';
import '/features/financeiro/presentation/widgets/relatorio_vendas_animais_view.dart';
import 'package:flutter/material.dart';

/// Financeiro da propriedade: abas "Relatório Leite" (relatórios mensais
/// preenchidos à mão) e "Relatório Vendas Animais" (receita das vendas).
/// Cada aba tem período, resumo e "Gerar PDF"; esta página só navega e
/// monta os PDFs com os dados da propriedade e do técnico do ObjectBox.
class RelatorioFinanceiroPage extends StatefulWidget {
  const RelatorioFinanceiroPage({
    super.key,
    required this.uidPropriedade,
    required this.nomePropriedade,
    required this.uidTecnico,
    required this.emailPropriedade,
    required this.visitaPresencial,
    required this.diasDg,
  });

  final DocumentReference? uidPropriedade;
  final String? nomePropriedade;
  final DocumentReference? uidTecnico;
  final String? emailPropriedade;
  final bool? visitaPresencial;
  final String? diasDg;

  static String routeName = 'relatorioFinanceiro';
  static String routePath = '/relatorioFinanceiro';

  @override
  State<RelatorioFinanceiroPage> createState() =>
      _RelatorioFinanceiroPageState();
}

class _RelatorioFinanceiroPageState extends State<RelatorioFinanceiroPage>
    with SingleTickerProviderStateMixin {
  final scaffoldKey = GlobalKey<ScaffoldState>();

  late final TabController _abas = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _abas.dispose();
    super.dispose();
  }

  Map<String, String> get _parametros => {
        'uidPropriedade': serializeParam(
          widget.uidPropriedade,
          ParamType.DocumentReference,
        ),
        'nomePropriedade': serializeParam(
          widget.nomePropriedade,
          ParamType.String,
        ),
        'uidTecnico': serializeParam(
          widget.uidTecnico,
          ParamType.DocumentReference,
        ),
        'emailPropriedade': serializeParam(
          widget.emailPropriedade,
          ParamType.String,
        ),
        'visitaPresencial': serializeParam(
          widget.visitaPresencial,
          ParamType.bool,
        ),
        'diasDg': serializeParam(
          widget.diasDg,
          ParamType.String,
        ),
      }.withoutNulls;

  void _abrir(FinanceiroEntity relatorio) {
    context.pushNamed(
      EditarRelatorioFinanceiroPage.routeName,
      queryParameters: {
        ..._parametros,
        'financeiroLocalId': serializeParam(relatorio.id, ParamType.int)!,
      },
    );
  }

  void _novo() {
    context.pushNamed(
      NovoRelatorioFinanceiroPage.routeName,
      queryParameters: _parametros,
    );
  }

  /// Propriedade e técnico do ObjectBox (como no Resumo do Rebanho), para o
  /// PDF sair offline.
  (CabecalhoRelatorio, String) _cabecalho() {
    final propriedade = widget.uidPropriedade == null
        ? null
        : PropriedadeRepository().getByFirestoreId(widget.uidPropriedade!.id);
    final tecnico = widget.uidTecnico == null
        ? null
        : TecnicoRepository().getByFirestoreId(widget.uidTecnico!.id);
    final pessoa = tecnico?.uidPerson == null
        ? null
        : PersonRepository().getByUid(tecnico!.uidPerson!);
    final nome = propriedade?.displayName ?? widget.nomePropriedade ?? '';
    final endereco = [propriedade?.endereco, propriedade?.cidade]
        .where((s) => (s ?? '').trim().isNotEmpty)
        .join(' - ');
    return (
      CabecalhoRelatorio(
        propriedade: nome,
        enderecoPropriedade: endereco,
        tecnico: pessoa?.displayName ?? '',
        empresaTecnico: pessoa?.empresa ?? '',
        telefoneTecnico: pessoa?.phoneNumber ?? '',
        emailTecnico: pessoa?.email ?? '',
      ),
      nome,
    );
  }

  /// Monta, grava e abre o PDF; qualquer falha vira um aviso na tela.
  Future<void> _gerar(
      Future<Uint8List> Function(CabecalhoRelatorio, RecursosPdf) montar,
      String Function(String propriedade) nomeArquivo) async {
    try {
      final (cabecalho, nome) = _cabecalho();
      final bytes = await montar(cabecalho, await carregarRecursosPdf());
      await abrirPdf(bytes, nomeArquivo(nome));
    } catch (e) {
      debugPrint('Erro ao gerar o PDF do Financeiro: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível gerar o PDF.')),
      );
    }
  }

  Future<void> _gerarPdfVendas(
          List<VendaResumo> vendas, PeriodoVendas periodo) =>
      _gerar(
        (cabecalho, recursos) => montarPdfVendasAnimais(
          vendas: vendas,
          periodo: periodo,
          cabecalho: cabecalho,
          recursos: recursos,
          geradoEm: DateTime.now(),
        ),
        (nome) => nomeArquivoVendas(nome, periodo),
      );

  Future<void> _gerarPdfLeite(List<LinhaLeite> linhas, PeriodoVendas periodo) =>
      _gerar(
        (cabecalho, recursos) => montarPdfLeite(
          linhas: linhas,
          periodo: periodo,
          cabecalho: cabecalho,
          recursos: recursos,
          geradoEm: DateTime.now(),
        ),
        (nome) => nomeArquivoLeite(nome, periodo),
      );

  @override
  Widget build(BuildContext context) {
    final propriedadePath = widget.uidPropriedade?.path ?? '';
    return Scaffold(
      key: scaffoldKey,
      backgroundColor: FlutterFlowTheme.of(context).primaryBackground,
      appBar: const CabecalhoTela(titulo: 'Relatório financeiro'),
      body: Column(
        children: [
          AbasPilula(
            controller: _abas,
            abas: const [
              AbaPilula('Relatório Leite'),
              AbaPilula('Relatório Vendas Animais'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _abas,
              children: [
                RelatorioLeiteView(
                  propriedadePath: propriedadePath,
                  aoAbrir: _abrir,
                  aoNovo: _novo,
                  aoGerarPdf: _gerarPdfLeite,
                ),
                RelatorioVendasAnimaisView(
                  propriedadePath: propriedadePath,
                  aoGerarPdf: _gerarPdfVendas,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
