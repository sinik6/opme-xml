import 'dart:async';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/auth/auth_provider.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/utils/web_download.dart';
import '../../../../../shared/widgets/animations.dart';
import '../../../../../shared/widgets/editorial_components.dart';
import '../../../../../shared/widgets/paginated_table.dart';

/// Tela final de Glosas — "Conferência de Itens Mais Glosados — SERVIR"
/// (`specs/features/019-glosas-controle-passivo/spec.md`).
///
/// - Tab 1 **Conferência**: KPIs globais (bloco `totais`), tabela agregada por
///   `codigo_item` e drawer de contas vinculadas (refactor-2026 §2.3).
/// - Tab 2 **Materiais & Glosas**: contrato estrito de 5 campos + totais e
///   exportação XLSX/CSV (controle-passivo INV-01/INV-06, AC-04).
///
/// Somente consulta: o backend é ReadOnly (`INV-01` do opme-xml-refactor-2026).
/// Sem seletor de convênio: escopo único SERVIR (`RN-019-08`).

// ---------------------------------------------------------------------------
// Modelos leves (parse do contrato real da API — valores monetários como
// `Decimal` exato via `CurrencyFormatter.toDecimal`, CONST-001).
// ---------------------------------------------------------------------------

class GlosaTotais {
  final int totalItensUnicos;
  final int totalOcorrencias;
  final Decimal valorGlosado;
  final Decimal valorRecuperado;
  final Decimal glosaLiquida;

  const GlosaTotais({
    required this.totalItensUnicos,
    required this.totalOcorrencias,
    required this.valorGlosado,
    required this.valorRecuperado,
    required this.glosaLiquida,
  });

  factory GlosaTotais.fromMap(Map<String, dynamic> map) {
    return GlosaTotais(
      totalItensUnicos: (map['total_itens_unicos'] as num?)?.toInt() ?? 0,
      totalOcorrencias: (map['total_ocorrencias'] as num?)?.toInt() ?? 0,
      valorGlosado: CurrencyFormatter.toDecimal(map['valor_glosado_total']),
      valorRecuperado: CurrencyFormatter.toDecimal(map['valor_recuperado_total']),
      glosaLiquida: CurrencyFormatter.toDecimal(map['glosa_liquida_total']),
    );
  }
}

class ItemGlosadoAgg {
  final String codigoItem;
  final String descricao;
  final String tipoItem;
  final String? registroAnvisa;
  final int qtdOcorrencias;
  final Decimal valorGlosado;
  final Decimal valorRecuperado;
  final Decimal glosaLiquida;
  final int contasRelacionadas;

  const ItemGlosadoAgg({
    required this.codigoItem,
    required this.descricao,
    required this.tipoItem,
    required this.registroAnvisa,
    required this.qtdOcorrencias,
    required this.valorGlosado,
    required this.valorRecuperado,
    required this.glosaLiquida,
    required this.contasRelacionadas,
  });

  factory ItemGlosadoAgg.fromMap(Map<String, dynamic> map) {
    final glosado = CurrencyFormatter.toDecimal(map['valor_glosado_total']);
    final recuperado = CurrencyFormatter.toDecimal(map['valor_recuperado_total']);
    return ItemGlosadoAgg(
      codigoItem: (map['item__codigo_item'] ?? '').toString(),
      descricao: (map['item__descricao'] ?? '').toString(),
      tipoItem: (map['item__tipo_item'] ?? '').toString(),
      registroAnvisa: map['item__registro_anvisa']?.toString(),
      qtdOcorrencias: (map['qtd_ocorrencias'] as num?)?.toInt() ?? 0,
      valorGlosado: glosado,
      valorRecuperado: recuperado,
      glosaLiquida: map['glosa_liquida_total'] != null
          ? CurrencyFormatter.toDecimal(map['glosa_liquida_total'])
          : (glosado - recuperado),
      contasRelacionadas: (map['contas_relacionadas_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ContaVinculada {
  final String numeroConta;
  final String numeroGuia;
  final String unidadeNome;
  final String? convenioNome;
  final String? competencia;
  final int qtdOcorrencias;
  final Decimal valorGlosado;
  final Decimal valorRecuperado;

  const ContaVinculada({
    required this.numeroConta,
    required this.numeroGuia,
    required this.unidadeNome,
    required this.convenioNome,
    required this.competencia,
    required this.qtdOcorrencias,
    required this.valorGlosado,
    required this.valorRecuperado,
  });

  factory ContaVinculada.fromMap(Map<String, dynamic> map) {
    return ContaVinculada(
      numeroConta: (map['conta__numero_conta'] ?? '').toString(),
      numeroGuia: (map['conta__numero_guia'] ?? '').toString(),
      unidadeNome: (map['conta__unidade__nome'] ?? '').toString(),
      convenioNome: map['conta__convenio__nome']?.toString(),
      competencia: map['conta__competencia']?.toString(),
      qtdOcorrencias: (map['qtd_ocorrencias'] as num?)?.toInt() ?? 0,
      valorGlosado: CurrencyFormatter.toDecimal(map['valor_glosado_total']),
      valorRecuperado: CurrencyFormatter.toDecimal(map['valor_recuperado_total']),
    );
  }
}

class ContasTotais {
  final int totalContas;
  final Decimal valorGlosado;
  final Decimal valorRecuperado;

  const ContasTotais({
    required this.totalContas,
    required this.valorGlosado,
    required this.valorRecuperado,
  });

  factory ContasTotais.fromMap(Map<String, dynamic> map) {
    return ContasTotais(
      totalContas: (map['total_contas'] as num?)?.toInt() ?? 0,
      valorGlosado: CurrencyFormatter.toDecimal(map['valor_glosado_total']),
      valorRecuperado: CurrencyFormatter.toDecimal(map['valor_recuperado_total']),
    );
  }
}

class MateriaisRow {
  final String codigoItem;
  final String nomeItem;
  final Decimal valor;
  final String? codigoGlosa;
  final Decimal valorGlosa;

  const MateriaisRow({
    required this.codigoItem,
    required this.nomeItem,
    required this.valor,
    required this.codigoGlosa,
    required this.valorGlosa,
  });

  factory MateriaisRow.fromMap(Map<String, dynamic> map) {
    return MateriaisRow(
      codigoItem: (map['codigo_item'] ?? '').toString(),
      nomeItem: (map['nome_item'] ?? '').toString(),
      valor: CurrencyFormatter.toDecimal(map['valor']),
      codigoGlosa: map['codigo_glosa']?.toString(),
      valorGlosa: CurrencyFormatter.toDecimal(map['valor_glosa']),
    );
  }
}

class MateriaisTotais {
  final Decimal valor;
  final Decimal valorGlosa;
  final Decimal valorLiquido;

  const MateriaisTotais({
    required this.valor,
    required this.valorGlosa,
    required this.valorLiquido,
  });

  factory MateriaisTotais.fromMap(Map<String, dynamic> map) {
    return MateriaisTotais(
      valor: CurrencyFormatter.toDecimal(map['valor']),
      valorGlosa: CurrencyFormatter.toDecimal(map['valor_glosa']),
      valorLiquido: CurrencyFormatter.toDecimal(map['valor_liquido']),
    );
  }
}

/// Gera as últimas [meses] competências `MM/AAAA` até o mês corrente.
List<String> _gerarCompetencias(int meses) {
  final now = DateTime.now();
  return List<String>.generate(meses, (i) {
    final d = DateTime(now.year, now.month - i);
    return '${d.month.toString().padLeft(2, '0')}/${d.year}';
  });
}

// ---------------------------------------------------------------------------
// Tela
// ---------------------------------------------------------------------------

class GlosasConferenciaScreen extends ConsumerStatefulWidget {
  const GlosasConferenciaScreen({super.key});

  @override
  ConsumerState<GlosasConferenciaScreen> createState() =>
      _GlosasConferenciaScreenState();
}

class _GlosasConferenciaScreenState
    extends ConsumerState<GlosasConferenciaScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // Conferência (tab 1)
  String _competencia = _gerarCompetencias(1).first;
  List<ItemGlosadoAgg> _itens = <ItemGlosadoAgg>[];
  GlosaTotais? _totais;
  int _page = 1;
  int _pageCount = 1;
  int _countTotal = 0;
  bool _isLoadingItens = false;
  String? _itensError;
  final TextEditingController _buscaController = TextEditingController();
  Timer? _buscaDebounce;

  // Drawer de contas vinculadas
  String? _contasError;
  ItemGlosadoAgg? _itemSelecionado;
  List<ContaVinculada> _contas = <ContaVinculada>[];
  ContasTotais? _contasTotais;

  // Materiais & Glosas (tab 2)
  List<MateriaisRow> _materiais = <MateriaisRow>[];
  int _materiaisVisibleLimit = 50;
  MateriaisTotais? _materiaisTotais;
  bool _isLoadingMateriais = false;
  String? _materiaisError;
  bool _exportando = false;
  String? _statusGlosa;
  final TextEditingController _codigoGlosaController = TextEditingController();

  bool get _isWide => MediaQuery.sizeOf(context).width >= 720;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging &&
          _tabController.index == 1 &&
          _materiais.isEmpty &&
          _materiaisError == null) {
        _loadMateriais();
      }
    });
    _loadItens();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _buscaDebounce?.cancel();
    _buscaController.dispose();
    _codigoGlosaController.dispose();
    super.dispose();
  }

  // -----------------------------------------------------------------------
  // Carga de dados
  // -----------------------------------------------------------------------

  Future<void> _loadItens() async {
    setState(() {
      _isLoadingItens = true;
      _itensError = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final pageSize = ref.read(pageSizeProvider);
      final res = await api.getItensMaisGlosados(
        competencia: _competencia,
        unidadeId: unidadeId,
        pageSize: pageSize,
        page: _page,
      );
      final rawList = res['results'] as List? ?? const [];
      final parsed = rawList
          .whereType<Map>()
          .map((m) => ItemGlosadoAgg.fromMap(Map<String, dynamic>.from(m)))
          .toList();
      final totaisMap = res['totais'];
      if (!mounted) return;
      setState(() {
        _itens = parsed;
        _totais = totaisMap is Map
            ? GlosaTotais.fromMap(Map<String, dynamic>.from(totaisMap))
            : null;
        _countTotal = (res['count'] as num?)?.toInt() ?? parsed.length;
        _pageCount = (_countTotal / pageSize).ceil().clamp(1, 9999);
        _isLoadingItens = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingItens = false;
        _itensError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar os itens mais glosados.',
        );
      });
    }
  }

  Future<void> _loadMateriais() async {
    setState(() {
      _isLoadingMateriais = true;
      _materiaisError = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final res = await api.getMateriaisGlosas(
        unidadeId: unidadeId,
        codigoGlosa: _codigoGlosaController.text.trim().isEmpty
            ? null
            : _codigoGlosaController.text.trim(),
        statusGlosa: _statusGlosa,
        pageSize: 500,
      );
      final rawList = res['items'] as List? ?? const [];
      final totaisMap = res['totais'];
      if (!mounted) return;
      setState(() {
        _materiais = rawList
            .whereType<Map>()
            .map((m) => MateriaisRow.fromMap(Map<String, dynamic>.from(m)))
            .toList();
        _materiaisVisibleLimit = 50;
        _materiaisTotais = totaisMap is Map
            ? MateriaisTotais.fromMap(Map<String, dynamic>.from(totaisMap))
            : null;
        _isLoadingMateriais = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingMateriais = false;
        _materiaisError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar materiais e glosas.',
        );
      });
    }
  }

  Future<void> _exportar(String formato) async {
    setState(() => _exportando = true);
    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final response = await api.exportarMateriaisGlosas(
        formato: formato,
        unidadeId: unidadeId,
        codigoGlosa: _codigoGlosaController.text.trim().isEmpty
            ? null
            : _codigoGlosaController.text.trim(),
        statusGlosa: _statusGlosa,
      );
      final data = response.data;
      if (data is! List || data.isEmpty) {
        throw StateError('Resposta de exportação vazia.');
      }
      final bytes = Uint8List.fromList(data.cast<int>());
      final fileName = extractDownloadFileName(
        response.headers.map,
        fallback: 'materiais_glosas.$formato',
      );
      await downloadBytesInBrowser(bytes, fileName);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Falha ao exportar materiais e glosas.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  void _onBuscaChanged(String _) {
    _buscaDebounce?.cancel();
    _buscaDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() {});
    });
  }

  Future<void> _abrirDrawerContas(ItemGlosadoAgg itemEntrada) async {
    setState(() {
      _itemSelecionado = itemEntrada;
      _contasError = null;
      _contas = <ContaVinculada>[];
      _contasTotais = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final res = await api.getContasPorItemGlosado(
        codigoItem: itemEntrada.codigoItem,
        competencia: _competencia,
        unidadeId: unidadeId,
        pageSize: 100,
      );
      final rawList = res['results'] as List? ?? const [];
      final totaisMap = res['totais'];
      if (!mounted) return;
      setState(() {
        _contas = rawList
            .whereType<Map>()
            .map((m) => ContaVinculada.fromMap(Map<String, dynamic>.from(m)))
            .toList();
        _contasTotais = totaisMap is Map
            ? ContasTotais.fromMap(Map<String, dynamic>.from(totaisMap))
            : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _contasError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar as contas do item.',
        );
      });
    }

    if (!mounted) return;
    if (_contasError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_contasError!)),
      );
      return;
    }
    final item = _itemSelecionado;
    if (item == null) return;
    if (_isWide) {
      await showDialog<void>(
        context: context,
        builder: (_) => _ContasDialog(
          item: item,
          contas: _contas,
          totais: _contasTotais,
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _ContasDialog(
          isSheet: true,
          item: item,
          contas: _contas,
          totais: _contasTotais,
        ),
      );
    }
  }

  // -----------------------------------------------------------------------
  // Build
  // -----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _loadItens();
        if (_materiais.isNotEmpty || _materiaisError != null) _loadMateriais();
      }
    });

    final hPad = AppSpacing.pageHorizontal(MediaQuery.sizeOf(context).width);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                AppSpacingLg,
                hPad,
                AppSpacingMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context),
                  const SizedBox(height: AppSpacingMd),
                  _buildKpiRow(context, cs),
                ],
              ),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyTabBarDelegate(
              backgroundColor: theme.scaffoldBackgroundColor,
              borderColor: cs.outlineVariant,
              horizontalPadding: hPad,
              tabBar: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Colors.transparent,
                labelColor: cs.primary,
                unselectedLabelColor: cs.onSurfaceVariant,
                indicatorColor: cs.primary,
                tabs: const [
                  Tab(text: 'Conferência'),
                  Tab(text: 'Materiais & Glosas'),
                ],
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildConferenciaTab(context),
            _buildMateriaisTab(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final competencias = _gerarCompetencias(24);

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacingMd,
      runSpacing: AppSpacingSm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Itens Mais Glosados — SERVIR',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Conferência de glosas por item e controle passivo de materiais.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<String>(
            key: ValueKey('comp_$_competencia'),
            initialValue: _competencia,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Competência',
              prefixIcon: Icon(Icons.calendar_month_outlined, size: 18),
              border: OutlineInputBorder(),
            ),
            items: competencias
                .map((c) => DropdownMenuItem<String>(value: c, child: Text(c)))
                .toList(),
            onChanged: (value) {
              if (value == null || value == _competencia) return;
              setState(() {
                _competencia = value;
                _page = 1;
              });
              _loadItens();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildKpiRow(BuildContext context, ColorScheme cs) {
    final totais = _totais;
    Widget content;
    if (_isLoadingItens && totais == null) {
      content = Row(
        children: List.generate(
          4,
          (i) => Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i < 3 ? AppSpacingMd : 0),
              child: const SkeletonCard(),
            ),
          ),
        ),
      );
    } else {
      final glosadoBruto = totais?.valorGlosado ?? Decimal.zero;
      final glosaLiquida = totais?.glosaLiquida ?? Decimal.zero;
      final recuperado = (glosadoBruto - glosaLiquida) > Decimal.zero
          ? (glosadoBruto - glosaLiquida)
          : Decimal.zero;
      final brutoNum = glosadoBruto.toDouble();
      final perdaFrac = brutoNum > 0
          ? (glosaLiquida.toDouble() / brutoNum).clamp(0.0, 1.0)
          : 1.0;
      final perdaPct = (perdaFrac * 100).round();
      final recPct = 100 - perdaPct;

      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EditorialHeroMetric(
            eyebrow: 'Glosa líquida do período',
            value: CurrencyFormatter.format(glosaLiquida),
            description:
                'Glosado bruto menos o recuperado. Valor pago = (apresentado − glosado) + recuperado, conforme o padrão TISS.',
            fontSize: 56,
          ),
          const SizedBox(height: 24),
          EditorialHatchBar(
            primaryFraction: perdaFrac,
            primaryLabel: 'Perda $perdaPct%',
            secondaryLabel: 'Recuperado $recPct%',
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: AppSpacingMd,
            runSpacing: AppSpacingMd,
            children: [
              SizedBox(
                width: 220,
                child: AnimatedKpiCard(
                  title: 'Itens Únicos',
                  icon: Icons.medical_services_outlined,
                  numericValue: (totais?.totalItensUnicos ?? 0).toDouble(),
                  isInteger: true,
                  formattedValue:
                      NumberFormatter.formatInteger(totais?.totalItensUnicos ?? 0),
                ),
              ),
              SizedBox(
                width: 220,
                child: AnimatedKpiCard(
                  title: 'Ocorrências de Glosa',
                  icon: Icons.repeat_outlined,
                  numericValue: (totais?.totalOcorrencias ?? 0).toDouble(),
                  isInteger: true,
                  formattedValue:
                      NumberFormatter.formatInteger(totais?.totalOcorrencias ?? 0),
                ),
              ),
              SizedBox(
                width: 220,
                child: AnimatedKpiCard(
                  title: 'Valor Glosado',
                  icon: Icons.trending_down_outlined,
                  formattedValue: CurrencyFormatter.formatCompact(glosadoBruto),
                  accentColor: cs.onSurface,
                ),
              ),
              SizedBox(
                width: 220,
                child: AnimatedKpiCard(
                  title: 'Glosa Líquida',
                  icon: Icons.account_balance_wallet_outlined,
                  formattedValue: CurrencyFormatter.formatCompact(glosaLiquida),
                  accentColor: cs.onSurface,
                ),
              ),
              if (recuperado > Decimal.zero)
                SizedBox(
                  width: 220,
                  child: AnimatedKpiCard(
                    title: 'Recuperado',
                    icon: Icons.check_circle_outline,
                    formattedValue: CurrencyFormatter.formatCompact(recuperado),
                    accentColor: cs.onSurface,
                  ),
                ),
            ],
          ),
        ],
      );
    }
    return content;
  }

  // -----------------------------------------------------------------------
  // Tab 1 — Conferência (itens mais glosados)
  // -----------------------------------------------------------------------

  List<ItemGlosadoAgg> get _itensFiltrados {
    final q = StringFormatter.normalizeForSearch(_buscaController.text);
    if (q.isEmpty) return _itens;
    return _itens.where((item) {
      final alvo = StringFormatter.normalizeForSearch(
        '${item.codigoItem} ${item.descricao} ${item.registroAnvisa ?? ''}',
      );
      return alvo.contains(q);
    }).toList();
  }

  Widget _buildConferenciaTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: AppSpacing.pageInsets(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _buscaController,
            builder: (context, value, _) {
              return TextField(
                controller: _buscaController,
                onChanged: _onBuscaChanged,
                decoration: InputDecoration(
                  hintText:
                      'Filtrar por código, descrição ou registro ANVISA (competência carregada)',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: value.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Limpar filtro',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _buscaDebounce?.cancel();
                            _buscaController.clear();
                            setState(() {});
                          },
                        ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacingMd),
          if (_itensError != null && _itens.isEmpty)
            _buildErrorCard(context, _itensError!, cs, _loadItens)
          else if (_isLoadingItens)
            const SkeletonTable(rows: 6, columns: 6)
          else if (_itens.isEmpty)
            _buildEmptyState(context, cs)
          else
            FadeSlideIn(
              delay: const Duration(milliseconds: 60),
              child: _isWide
                  ? _buildItensTable(context, cs)
                  : _buildItensCards(context, cs),
            ),
          if (_itens.isNotEmpty) ...[
            const SizedBox(height: AppSpacingSm),
            _buildPaginationRow(context, cs),
          ],
        ],
      ),
    );
  }

  Widget _buildItensTable(BuildContext context, ColorScheme cs) {
    final itens = _itensFiltrados;
    final baseIndex = (_page - 1) * ref.read(pageSizeProvider);

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacingMd, vertical: 12),
            color: cs.surfaceContainerHigh,
            child: const Row(
              children: [
                SizedBox(
                  width: 36,
                  child: Text('#', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                SizedBox(
                  width: 110,
                  child: Text('Código', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                Expanded(
                  child: Text('Descrição', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                SizedBox(
                  width: 110,
                  child: Text('Tipo', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                SizedBox(
                  width: 80,
                  child: Text('Ocorr.',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                SizedBox(
                  width: 130,
                  child: Text('Vl. Glosado',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                SizedBox(width: 44),
              ],
            ),
          ),
          ...List.generate(itens.length, (i) {
            final item = itens[i];
            return RepaintBoundary(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _abrirDrawerContas(item),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacingMd,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: cs.outlineVariant)),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 36,
                          child: Text(
                            '${baseIndex + i + 1}',
                            style: AppTypography.code.copyWith(
                              color: cs.onSurfaceVariant,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 110,
                          child: Text(
                            item.codigoItem,
                            style: AppTypography.code.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.descricao,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (item.registroAnvisa != null &&
                                  item.registroAnvisa!.isNotEmpty)
                                Text(
                                  'ANVISA ${item.registroAnvisa}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 110,
                          child: _buildTipoBadge(context, cs, item.tipoItem),
                        ),
                        SizedBox(
                          width: 80,
                          child: Text(
                            NumberFormatter.formatInteger(item.qtdOcorrencias),
                            textAlign: TextAlign.right,
                            style: AppTypography.code.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 130,
                          child: Text(
                            CurrencyFormatter.format(item.valorGlosado),
                            textAlign: TextAlign.right,
                            style: AppTypography.monetary.copyWith(
                              color: cs.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: IconButton(
                            tooltip: 'Ver contas vinculadas',
                            icon: const Icon(Icons.chevron_right, size: 20),
                            onPressed: () => _abrirDrawerContas(item),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildItensCards(BuildContext context, ColorScheme cs) {
    final itens = _itensFiltrados;
    return Column(
      children: itens.map((item) {
        return Container(
          margin: const EdgeInsets.only(bottom: AppSpacingSm),
          padding: const EdgeInsets.all(AppSpacingMd),
          decoration: BoxDecoration(
            color: Theme.of(context).cardTheme.color ?? cs.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadiusLg),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.codigoItem,
                      style: const TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(item.descricao),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: AppSpacingSm,
                      runSpacing: AppSpacingSm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildTipoBadge(context, cs, item.tipoItem),
                        Text(
                          '${NumberFormatter.formatInteger(item.qtdOcorrencias)} ocorrências',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacingSm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyFormatter.format(item.valorGlosado),
                    style: TextStyle(
                      color: cs.error,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _abrirDrawerContas(item),
                    icon: const Icon(Icons.list_alt, size: 16),
                    label: const Text('Contas'),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildTipoBadge(BuildContext context, ColorScheme cs, String tipoItem) {
    final isOpme = tipoItem.trim().toLowerCase() == 'opme';
    final label = tipoItem.trim().isEmpty ? '—' : tipoItem.trim().toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isOpme ? cs.primary.withValues(alpha: 0.08) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadiusSm),
        border: Border.all(
          color: isOpme ? cs.primary.withValues(alpha: 0.4) : cs.outlineVariant,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: isOpme ? cs.primary : cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildPaginationRow(BuildContext context, ColorScheme cs) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Página anterior',
          onPressed: _page > 1
              ? () {
                  setState(() => _page -= 1);
                  _loadItens();
                }
              : null,
          icon: const Icon(Icons.chevron_left, size: 20),
        ),
        const SizedBox(width: AppSpacingSm),
        Text(
          'Página $_page de $_pageCount ($_countTotal itens)',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        const SizedBox(width: AppSpacingSm),
        IconButton(
          tooltip: 'Próxima página',
          onPressed: _page < _pageCount
              ? () {
                  setState(() => _page += 1);
                  _loadItens();
                }
              : null,
          icon: const Icon(Icons.chevron_right, size: 20),
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context, ColorScheme cs) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacingXl),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, size: 44, color: cs.onSurfaceVariant),
          const SizedBox(height: AppSpacingMd),
          Text(
            'Nenhuma glosa encontrada em $_competencia',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacingSm),
          Text(
            'Importe demonstrativos do Servir em Importações para conferir as glosas.',
            style: TextStyle(color: cs.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacingMd),
          OutlinedButton.icon(
            onPressed: () => context.go('/importacoes'),
            icon: const Icon(Icons.folder_zip_outlined, size: 16),
            label: const Text('Ir para Importações'),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------------
  // Tab 2 — Materiais & Glosas (contrato de 5 campos)
  // -----------------------------------------------------------------------

  Widget _buildMateriaisTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final visibleMateriais = _materiais.length > _materiaisVisibleLimit
        ? _materiais.sublist(0, _materiaisVisibleLimit)
        : _materiais;
    final hasMoreMateriais = _materiais.length > _materiaisVisibleLimit;

    return SingleChildScrollView(
      padding: AppSpacing.pageInsets(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacingSm,
            runSpacing: AppSpacingSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _codigoGlosaController,
                  decoration: const InputDecoration(
                    labelText: 'Código da glosa',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _loadMateriais(),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('status_$_statusGlosa'),
                  initialValue: _statusGlosa,
                  isDense: true,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Status de glosa',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem<String>(value: null, child: Text('Todos')),
                    DropdownMenuItem<String>(
                      value: 'com_glosa',
                      child: Text('Com glosa'),
                    ),
                    DropdownMenuItem<String>(
                      value: 'sem_glosa',
                      child: Text('Sem glosa'),
                    ),
                  ],
                  onChanged: (value) {
                    setState(() => _statusGlosa = value);
                    _loadMateriais();
                  },
                ),
              ),
              FilledButton.icon(
                onPressed: _isLoadingMateriais ? null : _loadMateriais,
                icon: const Icon(Icons.filter_list, size: 16),
                label: const Text('Aplicar filtros'),
              ),
              const SizedBox(width: AppSpacingSm),
              FilledButton.icon(
                onPressed: _exportando ? null : () => _exportar('xlsx'),
                icon: _exportando
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.grid_on, size: 16),
                label: const Text('Exportar XLSX'),
              ),
              OutlinedButton.icon(
                onPressed: _exportando ? null : () => _exportar('csv'),
                icon: const Icon(Icons.table_view, size: 16),
                label: const Text('Exportar CSV'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacingMd),
          if (_materiaisTotais != null) ...[
            Container(
              padding: const EdgeInsets.all(AppSpacingMd),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadiusLg),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Wrap(
                spacing: AppSpacingLg,
                runSpacing: AppSpacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildTotalItem(
                    context,
                    'Valor',
                    CurrencyFormatter.format(_materiaisTotais!.valor),
                  ),
                  _buildTotalItem(
                    context,
                    'Valor Glosa',
                    CurrencyFormatter.format(_materiaisTotais!.valorGlosa),
                    color: cs.error,
                  ),
                  _buildTotalItem(
                    context,
                    'Valor Líquido',
                    CurrencyFormatter.format(_materiaisTotais!.valorLiquido),
                    color: cs.primary,
                  ),
                  Text(
                    '${NumberFormatter.formatInteger(_materiais.length)} itens',
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacingMd),
          ],
          if (_materiaisError != null && _materiais.isEmpty)
            _buildErrorCard(context, _materiaisError!, cs, _loadMateriais)
          else if (_isLoadingMateriais)
            const SkeletonTable(rows: 6, columns: 5)
          else if (_materiais.isEmpty)
            _buildEmptyState(context, cs)
          else
            PaginatedTable<MateriaisRow>(
              minWidth: 780,
              data: visibleMateriais,
              hasMore: hasMoreMateriais,
              onLoadMore: () {
                setState(() => _materiaisVisibleLimit += 50);
              },
              columns: const [
                DataColumn(label: Text('Código do Item')),
                DataColumn(label: Text('Nome do Item')),
                DataColumn(label: Text('Valor'), numeric: true),
                DataColumn(label: Text('Código da Glosa')),
                DataColumn(label: Text('Valor Glosa'), numeric: true),
              ],
              rowBuilder: (row, index) {
                return DataRow(
                  key: ValueKey('mat_${row.codigoItem}_$index'),
                  cells: [
                    DataCell(
                      Text(
                        row.codigoItem,
                        style: AppTypography.code.copyWith(color: cs.onSurface),
                      ),
                    ),
                    DataCell(Text(row.nomeItem)),
                    DataCell(
                      Text(
                        CurrencyFormatter.format(row.valor),
                        style:
                            AppTypography.monetary.copyWith(color: cs.onSurface),
                      ),
                    ),
                    DataCell(
                      Text(
                        row.codigoGlosa ?? '—',
                        style: AppTypography.code.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        CurrencyFormatter.format(row.valorGlosa),
                        style: AppTypography.monetary.copyWith(
                          color: row.valorGlosa > Decimal.zero
                              ? cs.error
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildTotalItem(BuildContext context, String label, String value, {Color? color}) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildErrorCard(BuildContext context, String message, ColorScheme cs,
      Future<void> Function() retry) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacingLg),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.error.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Icon(Icons.error_outline, size: 40, color: cs.error),
          const SizedBox(height: AppSpacingMd),
          Text('Não foi possível carregar', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacingSm),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: AppSpacingMd),
          OutlinedButton.icon(
            onPressed: retry,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Drawer / bottom sheet de contas vinculadas (refactor-2026 §2.3)
// ---------------------------------------------------------------------------

class _ContasDialog extends StatelessWidget {
  final bool isSheet;
  final ItemGlosadoAgg item;
  final List<ContaVinculada> contas;
  final ContasTotais? totais;

  const _ContasDialog({
    this.isSheet = false,
    required this.item,
    required this.contas,
    this.totais,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final content = Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      padding: const EdgeInsets.all(AppSpacingLg),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Contas onde ${item.codigoItem} foi glosado',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.descricao,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Fechar',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacingMd),
          if (contas.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacingMd),
              child: Text(
                'Nenhuma conta vinculada a este item na competência.',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            )
          else ...[
            if (totais != null) ...[
              Wrap(
                spacing: AppSpacingLg,
                runSpacing: AppSpacingSm,
                children: [
                  _chip(context, 'Contas',
                      NumberFormatter.formatInteger(totais!.totalContas)),
                  _chip(context, 'Vl. Glosado',
                      CurrencyFormatter.format(totais!.valorGlosado),
                      color: cs.error),
                  _chip(context, 'Vl. Recuperado',
                      CurrencyFormatter.format(totais!.valorRecuperado),
                      color: cs.primary),
                ],
              ),
              const SizedBox(height: AppSpacingMd),
            ],
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: contas.map((conta) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: AppSpacingSm),
                      padding: const EdgeInsets.all(AppSpacingMd),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Conta ${conta.numeroConta}'
                                  '${conta.numeroGuia.isNotEmpty ? ' · Guia ${conta.numeroGuia}' : ''}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    conta.unidadeNome,
                                    if (conta.competencia != null) conta.competencia!,
                                    '${NumberFormatter.formatInteger(conta.qtdOcorrencias)} ocorrências',
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            CurrencyFormatter.format(conta.valorGlosado),
                            style: TextStyle(
                              color: cs.error,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (isSheet) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: content,
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: content,
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, String label, String value, {Color? color}) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;
  final Color backgroundColor;
  final Color borderColor;
  final double horizontalPadding;

  const _StickyTabBarDelegate({
    required this.tabBar,
    required this.backgroundColor,
    required this.borderColor,
    this.horizontalPadding = AppSpacingLg,
  });

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _StickyTabBarDelegate oldDelegate) {
    return tabBar != oldDelegate.tabBar ||
        backgroundColor != oldDelegate.backgroundColor ||
        borderColor != oldDelegate.borderColor ||
        horizontalPadding != oldDelegate.horizontalPadding;
  }
}
