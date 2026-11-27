import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

class ClassificacaoFilaScreen extends ConsumerStatefulWidget {
  const ClassificacaoFilaScreen({super.key});

  @override
  ConsumerState<ClassificacaoFilaScreen> createState() =>
      _ClassificacaoFilaScreenState();
}

class _ClassificacaoFilaScreenState
    extends ConsumerState<ClassificacaoFilaScreen>
    with SingleTickerProviderStateMixin {
  static const List<(String, String)> _tiposItemOpcoes = [
    ('opme', 'OPME'),
    ('medicamento', 'Medicamento'),
    ('material_comum', 'Material Comum'),
    ('taxa_diaria', 'Taxa / Diária'),
    ('agregado_mat_med_opme', 'Agregado MAT/MED/OPME'),
    ('outro', 'Outro'),
  ];

  static const List<(String, String)> _origensOpcoes = [
    ('catalogo', 'Catálogo TUSS'),
    ('regex', 'Regra / Regex'),
    ('similaridade', 'Similaridade'),
    ('aprendida', 'Aprendida'),
    ('manual', 'Manual'),
  ];

  static const List<(String, String)> _tiposRegraOpcoes = [
    ('prefixo_codigo', 'Prefixo de Código'),
    ('tabela', 'Tabela (TUSS/TNUMM/CBHPM)'),
    ('palavra_chave', 'Palavra-chave'),
    ('regex', 'Regex'),
    ('registro_anvisa', 'Registro ANVISA'),
    ('codigo_exato', 'Código Exato'),
  ];

  late final TabController _tabController;
  final TextEditingController _revisaoSearchController =
      TextEditingController();
  final TextEditingController _catalogoSearchController =
      TextEditingController();
  final TextEditingController _regrasSearchController = TextEditingController();
  final TextEditingController _aprendidasSearchController =
      TextEditingController();
  Timer? _searchDebounce;

  // Estatísticas do topo
  Map<String, dynamic>? _stats;
  bool _loadingStats = true;
  String? _statsError;

  // Aba 1 — Fila de Revisão Humana
  List<Map<String, dynamic>> _revisoes = const [];
  bool _loadingRevisoes = true;
  String? _revisoesError;
  String? _revisoesNextCursor;
  String _revisaoStatus = 'pendente';
  String? _revisaoTipoSugerido;
  String? _revisaoOrigem;
  final Set<String> _mutatingRevisaoIds = <String>{};

  // Aba 2 — Catálogo Mestre OPME
  bool _catalogoInitialized = false;
  List<Map<String, dynamic>> _catalogoItens = const [];
  bool _loadingCatalogo = false;
  String? _catalogoError;
  String? _catalogoNextCursor;
  String? _catalogoTipo;
  bool? _catalogoAtivo;
  bool _reloadingCache = false;
  final Set<String> _mutatingCatalogoIds = <String>{};

  // Aba 3 — Regras Determinísticas & Classificações Aprendidas
  int _regrasSubView = 0; // 0 = Regras, 1 = Aprendidas
  bool _regrasInitialized = false;
  List<Map<String, dynamic>> _regras = const [];
  bool _loadingRegras = false;
  String? _regrasError;
  String? _regrasNextCursor;
  String? _regraTipoFiltro;
  bool? _regraAtivoFiltro;
  final Set<String> _mutatingRegraIds = <String>{};

  bool _aprendidasInitialized = false;
  List<Map<String, dynamic>> _aprendidas = const [];
  bool _loadingAprendidas = false;
  String? _aprendidasError;
  String? _aprendidasNextCursor;
  String? _aprendidaTipoFiltro;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this)
      ..addListener(_handleTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadStats();
      _loadRevisoes(reset: true);
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tabController
      ..removeListener(_handleTabChanged)
      ..dispose();
    _revisaoSearchController.dispose();
    _catalogoSearchController.dispose();
    _regrasSearchController.dispose();
    _aprendidasSearchController.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == 1 && !_catalogoInitialized) {
      _catalogoInitialized = true;
      _loadCatalogo(reset: true);
    } else if (_tabController.index == 2) {
      if (!_regrasInitialized) {
        _regrasInitialized = true;
        _loadRegras(reset: true);
      }
      if (!_aprendidasInitialized) {
        _aprendidasInitialized = true;
        _loadAprendidas(reset: true);
      }
    }
  }

  void _scheduleSearch(VoidCallback callback) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 380), () {
      if (mounted) callback();
    });
  }

  List<Map<String, dynamic>> _extractMapList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  int _parseScore(dynamic raw) {
    if (raw == null) return 0;
    if (raw is int) return raw.clamp(0, 100);
    if (raw is num) return raw.round().clamp(0, 100);
    final parsed = double.tryParse(raw.toString().trim());
    if (parsed == null) return 0;
    return parsed.round().clamp(0, 100);
  }

  double _parseMetricDouble(dynamic raw) {
    if (raw == null) return 0;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString()) ?? 0;
  }

  // ---------------------------------------------------------------------------
  // Carregamento de Dados (API Real)
  // ---------------------------------------------------------------------------

  Future<void> _loadStats() async {
    setState(() {
      _loadingStats = true;
      _statsError = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final data = await api.getRevisaoEstatisticas();
      if (!mounted) return;
      setState(() {
        _stats = data;
        _loadingStats = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingStats = false;
        _statsError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar as estatísticas de revisão.',
        );
      });
    }
  }

  Future<void> _loadRevisoes({bool reset = false}) async {
    if (!reset && (_loadingRevisoes || _revisoesNextCursor == null)) return;

    setState(() {
      _loadingRevisoes = true;
      if (reset) {
        _revisoesError = null;
        _revisoesNextCursor = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final cursor = reset ? null : _revisoesNextCursor;
      final search = _revisaoSearchController.text.trim();

      final Map<String, dynamic> res;
      if (_revisaoStatus == 'pendente') {
        res = await api.getRevisoesPendentes(
          cursor: cursor,
          pageSize: pageSize,
          tipoSugerido: _revisaoTipoSugerido,
          classificacaoOrigem: _revisaoOrigem,
          search: search.isEmpty ? null : search,
        );
      } else {
        res = await api.getRevisoes(
          cursor: cursor,
          pageSize: pageSize,
          status: _revisaoStatus == 'todos' ? null : _revisaoStatus,
          tipoSugerido: _revisaoTipoSugerido,
          classificacaoOrigem: _revisaoOrigem,
          search: search.isEmpty ? null : search,
        );
      }

      if (!mounted) return;
      final batch = _extractMapList(res['results']);
      final nextCursor = res['next_cursor']?.toString();

      setState(() {
        _revisoes = reset ? batch : [..._revisoes, ...batch];
        _revisoesNextCursor =
            (nextCursor != null && nextCursor.isNotEmpty) ? nextCursor : null;
        _loadingRevisoes = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingRevisoes = false;
        _revisoesError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Falha ao consultar a fila de revisão.',
        );
      });
    }
  }

  Future<void> _loadCatalogo({bool reset = false}) async {
    if (!reset && (_loadingCatalogo || _catalogoNextCursor == null)) return;

    setState(() {
      _loadingCatalogo = true;
      if (reset) {
        _catalogoError = null;
        _catalogoNextCursor = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final search = _catalogoSearchController.text.trim();
      final res = await api.getCatalogoOpme(
        cursor: reset ? null : _catalogoNextCursor,
        pageSize: pageSize,
        tipo: _catalogoTipo,
        ativo: _catalogoAtivo,
        search: search.isEmpty ? null : search,
      );

      if (!mounted) return;
      final batch = _extractMapList(res['results']);
      final nextCursor = res['next_cursor']?.toString();

      setState(() {
        _catalogoItens = reset ? batch : [..._catalogoItens, ...batch];
        _catalogoNextCursor =
            (nextCursor != null && nextCursor.isNotEmpty) ? nextCursor : null;
        _loadingCatalogo = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCatalogo = false;
        _catalogoError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Falha ao consultar o catálogo OPME.',
        );
      });
    }
  }

  Future<void> _loadRegras({bool reset = false}) async {
    if (!reset && (_loadingRegras || _regrasNextCursor == null)) return;

    setState(() {
      _loadingRegras = true;
      if (reset) {
        _regrasError = null;
        _regrasNextCursor = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final search = _regrasSearchController.text.trim();
      final res = await api.getRegrasClassificacao(
        cursor: reset ? null : _regrasNextCursor,
        pageSize: pageSize,
        tipoRegra: _regraTipoFiltro,
        ativo: _regraAtivoFiltro,
        search: search.isEmpty ? null : search,
      );

      if (!mounted) return;
      final batch = _extractMapList(res['results']);
      final nextCursor = res['next_cursor']?.toString();

      setState(() {
        _regras = reset ? batch : [..._regras, ...batch];
        _regrasNextCursor =
            (nextCursor != null && nextCursor.isNotEmpty) ? nextCursor : null;
        _loadingRegras = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingRegras = false;
        _regrasError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Falha ao carregar regras determinísticas.',
        );
      });
    }
  }

  Future<void> _loadAprendidas({bool reset = false}) async {
    if (!reset && (_loadingAprendidas || _aprendidasNextCursor == null)) return;

    setState(() {
      _loadingAprendidas = true;
      if (reset) {
        _aprendidasError = null;
        _aprendidasNextCursor = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final search = _aprendidasSearchController.text.trim();
      final res = await api.getClassificacoesAprendidas(
        cursor: reset ? null : _aprendidasNextCursor,
        pageSize: pageSize,
        tipoItem: _aprendidaTipoFiltro,
        search: search.isEmpty ? null : search,
      );

      if (!mounted) return;
      final batch = _extractMapList(res['results']);
      final nextCursor = res['next_cursor']?.toString();

      setState(() {
        _aprendidas = reset ? batch : [..._aprendidas, ...batch];
        _aprendidasNextCursor =
            (nextCursor != null && nextCursor.isNotEmpty) ? nextCursor : null;
        _loadingAprendidas = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingAprendidas = false;
        _aprendidasError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Falha ao carregar classificações aprendidas.',
        );
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Mutações — Revisão Humana, Catálogo & Regras
  // ---------------------------------------------------------------------------

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    final appColors = context.appColors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? cs.error : appColors.success,
      ),
    );
  }

  Future<void> _aprovarRapido(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _mutatingRevisaoIds.contains(id)) return;

    final tipoSugerido = item['tipo_sugerido']?.toString().trim() ?? 'outro';
    final codigo =
        item['codigo_item']?.toString() ??
        item['item_conta_codigo']?.toString() ??
        id;

    setState(() => _mutatingRevisaoIds.add(id));
    try {
      final api = ref.read(apiClientProvider);
      await api.aprovarRevisao(id, tipoConfirmado: tipoSugerido);
      if (!mounted) return;
      _showFeedback(
        'Item $codigo confirmado como ${TipoItemChip.formatTipo(tipoSugerido)}.',
      );
      await Future.wait([
        _loadStats(),
        _loadRevisoes(reset: true),
      ]);
      if (_aprendidasInitialized) {
        _loadAprendidas(reset: true);
      }
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _mutatingRevisaoIds.remove(id));
      }
    }
  }

  Future<void> _abrirModalCorrigir(Map<String, dynamic> item) async {
    final result = await showDialog<({String tipo, String observacao})>(
      context: context,
      builder: (ctx) => _CorrigirRevisaoDialog(
        item: item,
        tiposOpcoes: _tiposItemOpcoes,
      ),
    );
    if (result == null || !mounted) return;

    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final codigo =
        item['codigo_item']?.toString() ??
        item['item_conta_codigo']?.toString() ??
        id;

    setState(() => _mutatingRevisaoIds.add(id));
    try {
      final api = ref.read(apiClientProvider);
      await api.aprovarRevisao(
        id,
        tipoConfirmado: result.tipo,
        observacao: result.observacao,
      );
      if (!mounted) return;
      _showFeedback(
        'Item $codigo classificado como ${TipoItemChip.formatTipo(result.tipo)}.',
      );
      await Future.wait([
        _loadStats(),
        _loadRevisoes(reset: true),
      ]);
      if (_aprendidasInitialized) {
        _loadAprendidas(reset: true);
      }
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _mutatingRevisaoIds.remove(id));
      }
    }
  }

  Future<void> _abrirModalRejeitar(Map<String, dynamic> item) async {
    final observacao = await showDialog<String>(
      context: context,
      builder: (ctx) => _RejeitarRevisaoDialog(item: item),
    );
    if (observacao == null || !mounted) return;

    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final codigo =
        item['codigo_item']?.toString() ??
        item['item_conta_codigo']?.toString() ??
        id;

    setState(() => _mutatingRevisaoIds.add(id));
    try {
      final api = ref.read(apiClientProvider);
      await api.rejeitarRevisao(id, observacao: observacao);
      if (!mounted) return;
      _showFeedback('Sugestão do item $codigo rejeitada.');
      await Future.wait([
        _loadStats(),
        _loadRevisoes(reset: true),
      ]);
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _mutatingRevisaoIds.remove(id));
      }
    }
  }

  Future<void> _recarregarCacheCatalogo() async {
    if (_reloadingCache) return;
    setState(() => _reloadingCache = true);
    try {
      final api = ref.read(apiClientProvider);
      await api.recarregarCacheCatalogo();
      if (!mounted) return;
      _showFeedback('Cache do motor de classificação OPME recarregado com sucesso.');
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _reloadingCache = false);
      }
    }
  }

  Future<void> _abrirModalNovoCatalogo() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => _NovoCatalogoOpmeDialog(
        onSubmit: (payload) async {
          final api = ref.read(apiClientProvider);
          await api.createCatalogoOpme(payload);
        },
      ),
    );
    if (created == true && mounted) {
      _showFeedback('Item adicionado ao Catálogo Mestre OPME.');
      _loadCatalogo(reset: true);
    }
  }

  Future<void> _toggleCatalogoAtivo(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _mutatingCatalogoIds.contains(id)) return;

    final atualAtivo = item['ativo'] == true;
    final novoAtivo = !atualAtivo;

    setState(() => _mutatingCatalogoIds.add(id));
    try {
      final api = ref.read(apiClientProvider);
      await api.updateCatalogoOpme(id, {'ativo': novoAtivo});
      if (!mounted) return;
      setState(() {
        _catalogoItens = _catalogoItens.map((row) {
          if (row['id']?.toString() == id) {
            return {...row, 'ativo': novoAtivo};
          }
          return row;
        }).toList();
      });
      _showFeedback(
        novoAtivo ? 'Item ativado no catálogo.' : 'Item inativado no catálogo.',
      );
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _mutatingCatalogoIds.remove(id));
      }
    }
  }

  Future<void> _abrirModalNovaRegra() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => _NovaRegraDialog(
        tiposRegra: _tiposRegraOpcoes,
        tiposResultado: _tiposItemOpcoes,
        onSubmit: (payload) async {
          final api = ref.read(apiClientProvider);
          await api.createRegraClassificacao(payload);
        },
      ),
    );
    if (created == true && mounted) {
      _showFeedback('Regra determinística criada com sucesso.');
      _loadRegras(reset: true);
    }
  }

  Future<void> _toggleRegraAtiva(Map<String, dynamic> regra) async {
    final id = regra['id']?.toString() ?? '';
    if (id.isEmpty || _mutatingRegraIds.contains(id)) return;

    final novoAtivo = !(regra['ativo'] == true);
    setState(() => _mutatingRegraIds.add(id));
    try {
      final api = ref.read(apiClientProvider);
      await api.updateRegraClassificacao(id, {'ativo': novoAtivo});
      if (!mounted) return;
      setState(() {
        _regras = _regras.map((r) {
          if (r['id']?.toString() == id) {
            return {...r, 'ativo': novoAtivo};
          }
          return r;
        }).toList();
      });
      _showFeedback(novoAtivo ? 'Regra ativada.' : 'Regra desativada.');
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _mutatingRegraIds.remove(id));
      }
    }
  }

  Future<void> _confirmarExclusaoRegra(Map<String, dynamic> regra) async {
    final id = regra['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final padrao = regra['padrao']?.toString() ?? id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir Regra Determinística'),
        content: Text(
          'Tem certeza que deseja excluir permanentemente a regra "$padrao"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _mutatingRegraIds.add(id));
    try {
      final api = ref.read(apiClientProvider);
      await api.deleteRegraClassificacao(id);
      if (!mounted) return;
      setState(() {
        _regras = _regras.where((r) => r['id']?.toString() != id).toList();
      });
      _showFeedback('Regra "$padrao" excluída.');
    } catch (e) {
      _showFeedback(ApiClient.extractErrorMessage(e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _mutatingRegraIds.remove(id));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Build Principal
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    ref.listen<int?>(selectedUnidadeIdProvider, (previous, next) {
      if (previous != next) {
        _loadStats();
        _loadRevisoes(reset: true);
      }
    });

    ref.listen<int>(pageSizeProvider, (previous, next) {
      if (previous != next) {
        _loadRevisoes(reset: true);
        if (_catalogoInitialized) _loadCatalogo(reset: true);
        if (_regrasInitialized) _loadRegras(reset: true);
        if (_aprendidasInitialized) _loadAprendidas(reset: true);
      }
    });

    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacingLg,
                AppSpacingLg,
                AppSpacingLg,
                AppSpacingMd,
              ),
              child: _buildKpiHeader(context),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyTabBarDelegate(
              backgroundColor: theme.scaffoldBackgroundColor,
              borderColor: cs.outlineVariant,
              tabBar: TabBar(
                controller: _tabController,
                isScrollable: MediaQuery.sizeOf(context).width < 720,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.fact_check_outlined, size: 18),
                    text: 'Fila de Revisão Humana',
                  ),
                  Tab(
                    icon: Icon(Icons.medical_services_outlined, size: 18),
                    text: 'Catálogo Mestre OPME',
                  ),
                  Tab(
                    icon: Icon(Icons.auto_fix_high_outlined, size: 18),
                    text: 'Regras & Aprendizado',
                  ),
                ],
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildRevisaoTab(context, authState),
            _buildCatalogoTab(context, authState),
            _buildRegrasAprendizadoTab(context, authState),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiHeader(BuildContext context) {
    final cs = context.colorScheme;
    final appColors = context.appColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_statsError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacingMd),
            child: _InlineErrorBanner(
              message: _statsError!,
              onRetry: _loadStats,
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final cols = maxW >= 1100
                ? 4
                : maxW >= 620
                    ? 2
                    : 1;
            const gap = AppSpacingMd;
            final itemWidth = (maxW - gap * (cols - 1)) / cols;

            if (_loadingStats && _stats == null) {
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: List.generate(
                  4,
                  (_) => SizedBox(
                    width: itemWidth,
                    child: const SkeletonCard(height: 124),
                  ),
                ),
              );
            }

            final cards = <Widget>[
              AnimatedKpiCard(
                title: 'Total Analisado',
                numericValue: _parseMetricDouble(_stats?['total']),
                isInteger: true,
                subtitle: 'Itens avaliados na fila',
                icon: Icons.analytics_outlined,
                accentColor: cs.primary,
                onTap: () {
                  _tabController.animateTo(0);
                  if (_revisaoStatus != 'todos') {
                    setState(() => _revisaoStatus = 'todos');
                    _loadRevisoes(reset: true);
                  }
                },
              ),
              AnimatedKpiCard(
                title: 'Pendentes de Revisão',
                numericValue: _parseMetricDouble(_stats?['pendentes']),
                isInteger: true,
                subtitle: 'Aguardando validação humana',
                icon: Icons.pending_actions_rounded,
                accentColor: appColors.warning,
                onTap: () {
                  _tabController.animateTo(0);
                  if (_revisaoStatus != 'pendente') {
                    setState(() => _revisaoStatus = 'pendente');
                    _loadRevisoes(reset: true);
                  }
                },
              ),
              AnimatedKpiCard(
                title: 'Aprovadas',
                numericValue: _parseMetricDouble(_stats?['aprovados']),
                isInteger: true,
                subtitle: 'Confirmadas ou corrigidas',
                icon: Icons.verified_outlined,
                accentColor: appColors.success,
                onTap: () {
                  _tabController.animateTo(0);
                  if (_revisaoStatus != 'aprovado') {
                    setState(() => _revisaoStatus = 'aprovado');
                    _loadRevisoes(reset: true);
                  }
                },
              ),
              AnimatedKpiCard(
                title: 'Rejeitadas',
                numericValue: _parseMetricDouble(_stats?['rejeitados']),
                isInteger: true,
                subtitle: 'Descartadas na auditoria',
                icon: Icons.cancel_outlined,
                accentColor: cs.error,
                onTap: () {
                  _tabController.animateTo(0);
                  if (_revisaoStatus != 'rejeitado') {
                    setState(() => _revisaoStatus = 'rejeitado');
                    _loadRevisoes(reset: true);
                  }
                },
              ),
            ];

            return FadeSlideIn(
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                children: cards
                    .map((card) => SizedBox(width: itemWidth, child: card))
                    .toList(),
              ),
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Aba 1 — Fila de Revisão Humana
  // ---------------------------------------------------------------------------

  Widget _buildRevisaoTab(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Padding(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildRevisaoFilterBar(context),
          if (_revisoesError != null) ...[
            const SizedBox(height: AppSpacingSm),
            _InlineErrorBanner(
              message: _revisoesError!,
              onRetry: () => _loadRevisoes(reset: true),
            ),
          ],
          const SizedBox(height: AppSpacingMd),
          Expanded(
            child: PaginatedTable<Map<String, dynamic>>(
              minWidth: 1020,
              isLoading: _loadingRevisoes,
              hasMore: _revisoesNextCursor != null,
              onLoadMore: () => _loadRevisoes(reset: false),
              loadingWidget: const SingleChildScrollView(
                physics: NeverScrollableScrollPhysics(),
                child: SkeletonTable(rows: 5, columns: 7),
              ),
              emptyMessage: 'Nenhum item encontrado na fila de revisão',
              emptySubtitle:
                  'Ajuste os filtros de status, tipo sugerido ou origem para visualizar outros registros.',
              columns: const [
                DataColumn(label: Text('Código')),
                DataColumn(label: Text('Descrição')),
                DataColumn(label: Text('Sugerido / Confirmado')),
                DataColumn(label: Text('Score')),
                DataColumn(label: Text('Origem')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('Ações')),
              ],
              data: _revisoes,
              rowBuilder: (item, index) {
                final id = item['id']?.toString() ?? '$index';
                final codigo =
                    item['codigo_item']?.toString() ??
                    item['item_conta_codigo']?.toString() ??
                    '—';
                final descricao = item['descricao']?.toString() ?? '—';
                final codigoTabela =
                    item['codigo_tabela']?.toString().trim() ?? '';
                final matchTuss =
                    item['catalogo_match_codigo']?.toString().trim() ?? '';
                final tipoSugerido =
                    item['tipo_sugerido']?.toString().trim() ?? 'outro';
                final tipoConfirmado =
                    item['tipo_confirmado']?.toString().trim() ?? '';
                final score = _parseScore(item['score_final']);
                final origemRaw =
                    item['classificacao_origem']?.toString() ?? '';
                final statusRaw =
                    item['status']?.toString().trim().toLowerCase() ??
                    'pendente';
                final isBusy = _mutatingRevisaoIds.contains(id);

                final Color scoreColor;
                if (score >= 80) {
                  scoreColor = appColors.success;
                } else if (score >= 55) {
                  scoreColor = appColors.warning;
                } else {
                  scoreColor = cs.error;
                }

                final metaParts = <String>[
                  if (codigoTabela.isNotEmpty) 'Tab. $codigoTabela',
                  if (matchTuss.isNotEmpty) 'Match TUSS: $matchTuss',
                ];

                return DataRow(
                  key: ValueKey('revisao-$id'),
                  cells: [
                    DataCell(
                      SelectableText(
                        codigo.isEmpty ? '—' : codigo,
                        style: AppTypography.code.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: descricao,
                              child: Text(
                                descricao,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (metaParts.isNotEmpty)
                              Text(
                                metaParts.join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.code.copyWith(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TipoItemChip(tipo: tipoSugerido),
                          if (tipoConfirmado.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 14,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            TipoItemChip(tipo: tipoConfirmado),
                          ],
                        ],
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 40,
                            child: Text(
                              '$score%',
                              style: AppTypography.code.copyWith(
                                color: scoreColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 72,
                            height: 7,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(AppRadiusFull),
                              child: LinearProgressIndicator(
                                value: (score.clamp(0, 100)) / 100.0,
                                backgroundColor: cs.surfaceContainerHighest,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  scoreColor,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      Text(
                        formatSnakeLabelSafe(
                          origemRaw,
                          emptyFallback: 'Automática',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(_buildRevisaoStatusChip(context, statusRaw)),
                    DataCell(
                      _buildRevisaoActionsCell(
                        context,
                        item: item,
                        statusRaw: statusRaw,
                        podeEditar: authState.podeEditar,
                        isBusy: isBusy,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRevisaoFilterBar(BuildContext context) {
    final cs = context.colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacingMd),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Wrap(
        spacing: AppSpacingMd,
        runSpacing: AppSpacingSm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 260,
            child: TextField(
              controller: _revisaoSearchController,
              decoration: InputDecoration(
                labelText: 'Buscar código ou descrição',
                prefixIcon: const Icon(Icons.search_rounded, size: 19),
                isDense: true,
                suffixIcon: _revisaoSearchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Limpar busca',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _revisaoSearchController.clear();
                          setState(() {});
                          _loadRevisoes(reset: true);
                        },
                      )
                    : null,
              ),
              onChanged: (_) {
                setState(() {});
                _scheduleSearch(() => _loadRevisoes(reset: true));
              },
              onSubmitted: (_) => _loadRevisoes(reset: true),
            ),
          ),
          SizedBox(
            width: 170,
            child: _CompactDropdownFilter<String>(
              label: 'Status',
              value: _revisaoStatus,
              items: const [
                DropdownMenuItem(value: 'pendente', child: Text('Pendentes')),
                DropdownMenuItem(value: 'aprovado', child: Text('Aprovados')),
                DropdownMenuItem(value: 'rejeitado', child: Text('Rejeitados')),
                DropdownMenuItem(value: 'todos', child: Text('Todos')),
              ],
              onChanged: (val) {
                if (val == null || val == _revisaoStatus) return;
                setState(() => _revisaoStatus = val);
                _loadRevisoes(reset: true);
              },
            ),
          ),
          SizedBox(
            width: 210,
            child: _CompactDropdownFilter<String?>(
              label: 'Tipo Sugerido',
              value: _revisaoTipoSugerido,
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Todos os tipos'),
                ),
                ..._tiposItemOpcoes.map(
                  (opt) => DropdownMenuItem<String?>(
                    value: opt.$1,
                    child: Text(opt.$2),
                  ),
                ),
              ],
              onChanged: (val) {
                setState(() => _revisaoTipoSugerido = val);
                _loadRevisoes(reset: true);
              },
            ),
          ),
          SizedBox(
            width: 185,
            child: _CompactDropdownFilter<String?>(
              label: 'Origem',
              value: _revisaoOrigem,
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Todas as origens'),
                ),
                ..._origensOpcoes.map(
                  (opt) => DropdownMenuItem<String?>(
                    value: opt.$1,
                    child: Text(opt.$2),
                  ),
                ),
              ],
              onChanged: (val) {
                setState(() => _revisaoOrigem = val);
                _loadRevisoes(reset: true);
              },
            ),
          ),
          IconButton.outlined(
            tooltip: 'Atualizar fila e estatísticas',
            onPressed: () {
              _loadStats();
              _loadRevisoes(reset: true);
            },
            icon: const Icon(Icons.refresh_rounded, size: 19),
          ),
        ],
      ),
    );
  }

  StatusChip _buildRevisaoStatusChip(BuildContext context, String status) {
    final appColors = context.appColors;
    final cs = context.colorScheme;

    switch (status) {
      case 'aprovado':
        return StatusChip(
          label: 'Aprovado',
          icon: Icons.check_circle_outline_rounded,
          backgroundColor: appColors.success.withValues(alpha: 0.14),
          textColor: appColors.success,
        );
      case 'rejeitado':
        return StatusChip(
          label: 'Rejeitado',
          icon: Icons.cancel_outlined,
          backgroundColor: cs.error.withValues(alpha: 0.14),
          textColor: cs.error,
        );
      case 'em_analise':
        return StatusChip(
          label: 'Em Análise',
          icon: Icons.manage_search_rounded,
          backgroundColor: appColors.info.withValues(alpha: 0.14),
          textColor: appColors.info,
        );
      default:
        return StatusChip(
          label: 'Pendente',
          icon: Icons.schedule_rounded,
          backgroundColor: appColors.warning.withValues(alpha: 0.15),
          textColor: appColors.warning,
        );
    }
  }

  Widget _buildRevisaoActionsCell(
    BuildContext context, {
    required Map<String, dynamic> item,
    required String statusRaw,
    required bool podeEditar,
    required bool isBusy,
  }) {
    final cs = context.colorScheme;
    final appColors = context.appColors;

    if (!podeEditar) {
      return Text(
        'Somente leitura',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: cs.onSurfaceVariant,
        ),
      );
    }

    if (isBusy) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    final isPending = statusRaw == 'pendente' || statusRaw == 'em_analise';
    if (!isPending) {
      return OutlinedButton.icon(
        onPressed: () => _abrirModalCorrigir(item),
        icon: const Icon(Icons.edit_outlined, size: 15),
        label: const Text('Reclassificar'),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          visualDensity: VisualDensity.compact,
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => _aprovarRapido(item),
          icon: const Icon(Icons.check_rounded, size: 16),
          label: const Text('Confirmar'),
          style: FilledButton.styleFrom(
            backgroundColor: appColors.success.withValues(alpha: 0.15),
            foregroundColor: appColors.success,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            visualDensity: VisualDensity.compact,
          ),
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          onPressed: () => _abrirModalCorrigir(item),
          icon: const Icon(Icons.tune_rounded, size: 15),
          label: const Text('Corrigir'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            visualDensity: VisualDensity.compact,
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: 'Rejeitar sugestão',
          child: IconButton(
            onPressed: () => _abrirModalRejeitar(item),
            icon: Icon(Icons.close_rounded, size: 18, color: cs.error),
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Aba 2 — Catálogo Mestre OPME
  // ---------------------------------------------------------------------------

  Widget _buildCatalogoTab(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Padding(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacingMd),
            decoration: BoxDecoration(
              color: theme.cardTheme.color ?? cs.surfaceContainer,
              borderRadius: BorderRadius.circular(AppRadiusLg),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Wrap(
              spacing: AppSpacingMd,
              runSpacing: AppSpacingSm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _catalogoSearchController,
                    decoration: InputDecoration(
                      labelText: 'Buscar código TUSS ou descrição',
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      isDense: true,
                      suffixIcon: _catalogoSearchController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpar busca',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _catalogoSearchController.clear();
                                setState(() {});
                                _loadCatalogo(reset: true);
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) {
                      setState(() {});
                      _scheduleSearch(() => _loadCatalogo(reset: true));
                    },
                    onSubmitted: (_) => _loadCatalogo(reset: true),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: _CompactDropdownFilter<String?>(
                    label: 'Tipo no Catálogo',
                    value: _catalogoTipo,
                    items: const [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Todos os tipos'),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'opme',
                        child: Text('OPME'),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'material_comum',
                        child: Text('Material Comum'),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'medicamento',
                        child: Text('Medicamento'),
                      ),
                    ],
                    onChanged: (val) {
                      setState(() => _catalogoTipo = val);
                      _loadCatalogo(reset: true);
                    },
                  ),
                ),
                SizedBox(
                  width: 155,
                  child: _CompactDropdownFilter<bool?>(
                    label: 'Vigência / Status',
                    value: _catalogoAtivo,
                    items: const [
                      DropdownMenuItem<bool?>(
                        value: null,
                        child: Text('Todos'),
                      ),
                      DropdownMenuItem<bool?>(
                        value: true,
                        child: Text('Ativos'),
                      ),
                      DropdownMenuItem<bool?>(
                        value: false,
                        child: Text('Inativos'),
                      ),
                    ],
                    onChanged: (val) {
                      setState(() => _catalogoAtivo = val);
                      _loadCatalogo(reset: true);
                    },
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Atualizar catálogo',
                  onPressed: () => _loadCatalogo(reset: true),
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
                if (authState.podeEditar) ...[
                  OutlinedButton.icon(
                    onPressed: _reloadingCache ? null : _recarregarCacheCatalogo,
                    icon: _reloadingCache
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cached_rounded, size: 18),
                    label: const Text('Recarregar Cache'),
                  ),
                  FilledButton.icon(
                    onPressed: _abrirModalNovoCatalogo,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Novo Item OPME'),
                  ),
                ],
              ],
            ),
          ),
          if (_catalogoError != null) ...[
            const SizedBox(height: AppSpacingSm),
            _InlineErrorBanner(
              message: _catalogoError!,
              onRetry: () => _loadCatalogo(reset: true),
            ),
          ],
          const SizedBox(height: AppSpacingMd),
          Expanded(
            child: PaginatedTable<Map<String, dynamic>>(
              minWidth: 940,
              isLoading: _loadingCatalogo,
              hasMore: _catalogoNextCursor != null,
              onLoadMore: () => _loadCatalogo(reset: false),
              loadingWidget: const SingleChildScrollView(
                physics: NeverScrollableScrollPhysics(),
                child: SkeletonTable(rows: 5, columns: 6),
              ),
              emptyMessage: 'Nenhum item encontrado no Catálogo OPME',
              emptySubtitle:
                  'Cadastre códigos TUSS de referência ou ajuste os filtros de busca.',
              columns: const [
                DataColumn(label: Text('Código TUSS')),
                DataColumn(label: Text('Descrição')),
                DataColumn(label: Text('Tipo')),
                DataColumn(label: Text('Palavras-chave')),
                DataColumn(label: Text('Vigência')),
                DataColumn(label: Text('Status')),
              ],
              data: _catalogoItens,
              rowBuilder: (item, index) {
                final id = item['id']?.toString() ?? '$index';
                final codigoTuss = item['codigo_tuss']?.toString() ?? '—';
                final descricao = item['descricao']?.toString() ?? '—';
                final tipo = item['tipo']?.toString() ?? 'opme';
                final rawPalavras = item['palavras_chave'];
                final palavras = rawPalavras is List
                    ? rawPalavras
                        .map((e) => e.toString().trim())
                        .where((s) => s.isNotEmpty)
                        .toList()
                    : const <String>[];
                final vigencia =
                    item['vigencia_display']?.toString().trim().isNotEmpty ==
                            true
                        ? item['vigencia_display'].toString()
                        : DateFormatter.format(item['vigencia_inicio']);
                final ativo = item['ativo'] == true;
                final isMutating = _mutatingCatalogoIds.contains(id);

                return DataRow(
                  key: ValueKey('catalogo-$id'),
                  cells: [
                    DataCell(
                      SelectableText(
                        codigoTuss,
                        style: AppTypography.code.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Tooltip(
                          message: descricao,
                          child: Text(
                            descricao,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    DataCell(TipoItemChip(tipo: tipo)),
                    DataCell(
                      palavras.isEmpty
                          ? Text(
                              '—',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            )
                          : Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                ...palavras.take(3).map(
                                  (kw) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cs.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(
                                        AppRadiusFull,
                                      ),
                                      border: Border.all(
                                        color: cs.outlineVariant,
                                      ),
                                    ),
                                    child: Text(
                                      kw,
                                      style: AppTypography.code.copyWith(
                                        fontSize: 11,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                                if (palavras.length > 3)
                                  Text(
                                    '+${palavras.length - 3}',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    DataCell(
                      Text(
                        vigencia.isEmpty ? '—' : vigencia,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StatusChip(
                            label: ativo ? 'Ativo' : 'Inativo',
                            backgroundColor: (ativo
                                    ? appColors.success
                                    : cs.onSurfaceVariant)
                                .withValues(alpha: 0.14),
                            textColor:
                                ativo ? appColors.success : cs.onSurfaceVariant,
                          ),
                          if (authState.podeEditar) ...[
                            const SizedBox(width: 6),
                            if (isMutating)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            else
                              Tooltip(
                                message: ativo
                                    ? 'Inativar item'
                                    : 'Ativar item',
                                child: Switch(
                                  value: ativo,
                                  onChanged: (_) => _toggleCatalogoAtivo(item),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Aba 3 — Regras Determinísticas & Classificações Aprendidas
  // ---------------------------------------------------------------------------

  Widget _buildRegrasAprendizadoTab(BuildContext context, AuthState authState) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacingMd,
            runSpacing: AppSpacingSm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment<int>(
                    value: 0,
                    icon: Icon(Icons.rule_rounded, size: 18),
                    label: Text('Regras Determinísticas'),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    icon: Icon(Icons.psychology_outlined, size: 18),
                    label: Text('Classificações Aprendidas'),
                  ),
                ],
                selected: {_regrasSubView},
                onSelectionChanged: (sel) {
                  if (sel.isEmpty) return;
                  setState(() => _regrasSubView = sel.first);
                },
              ),
              if (_regrasSubView == 0 && authState.podeEditar)
                FilledButton.icon(
                  onPressed: _abrirModalNovaRegra,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Nova Regra'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacingMd),
          Expanded(
            child: _regrasSubView == 0
                ? _buildRegrasDeterministicasView(context, authState)
                : _buildClassificacoesAprendidasView(context),
          ),
        ],
      ),
    );
  }

  Widget _buildRegrasDeterministicasView(
    BuildContext context,
    AuthState authState,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacingMd),
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? cs.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadiusLg),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Wrap(
            spacing: AppSpacingMd,
            runSpacing: AppSpacingSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _regrasSearchController,
                  decoration: InputDecoration(
                    labelText: 'Buscar padrão ou descrição',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                    suffixIcon: _regrasSearchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Limpar busca',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _regrasSearchController.clear();
                              setState(() {});
                              _loadRegras(reset: true);
                            },
                          )
                        : null,
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _scheduleSearch(() => _loadRegras(reset: true));
                  },
                  onSubmitted: (_) => _loadRegras(reset: true),
                ),
              ),
              SizedBox(
                width: 225,
                child: _CompactDropdownFilter<String?>(
                  label: 'Tipo de Regra',
                  value: _regraTipoFiltro,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Todos os tipos de regra'),
                    ),
                    ..._tiposRegraOpcoes.map(
                      (opt) => DropdownMenuItem<String?>(
                        value: opt.$1,
                        child: Text(opt.$2),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() => _regraTipoFiltro = val);
                    _loadRegras(reset: true);
                  },
                ),
              ),
              SizedBox(
                width: 150,
                child: _CompactDropdownFilter<bool?>(
                  label: 'Status',
                  value: _regraAtivoFiltro,
                  items: const [
                    DropdownMenuItem<bool?>(value: null, child: Text('Todas')),
                    DropdownMenuItem<bool?>(value: true, child: Text('Ativas')),
                    DropdownMenuItem<bool?>(
                      value: false,
                      child: Text('Inativas'),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() => _regraAtivoFiltro = val);
                    _loadRegras(reset: true);
                  },
                ),
              ),
              IconButton.outlined(
                tooltip: 'Atualizar regras',
                onPressed: () => _loadRegras(reset: true),
                icon: const Icon(Icons.refresh_rounded, size: 19),
              ),
            ],
          ),
        ),
        if (_regrasError != null) ...[
          const SizedBox(height: AppSpacingSm),
          _InlineErrorBanner(
            message: _regrasError!,
            onRetry: () => _loadRegras(reset: true),
          ),
        ],
        const SizedBox(height: AppSpacingMd),
        Expanded(
          child: PaginatedTable<Map<String, dynamic>>(
            minWidth: 940,
            isLoading: _loadingRegras,
            hasMore: _regrasNextCursor != null,
            onLoadMore: () => _loadRegras(reset: false),
            loadingWidget: const SingleChildScrollView(
              physics: NeverScrollableScrollPhysics(),
              child: SkeletonTable(rows: 5, columns: 6),
            ),
            emptyMessage: 'Nenhuma regra determinística cadastrada',
            emptySubtitle:
                'Crie regras por prefixo, palavra-chave, regex ou código TUSS para automatizar a classificação.',
            columns: const [
              DataColumn(label: Text('Prioridade'), numeric: true),
              DataColumn(label: Text('Tipo de Regra')),
              DataColumn(label: Text('Padrão')),
              DataColumn(label: Text('Resultado')),
              DataColumn(label: Text('Descrição')),
              DataColumn(label: Text('Status / Ações')),
            ],
            data: _regras,
            rowBuilder: (regra, index) {
              final id = regra['id']?.toString() ?? '$index';
              final prioridade = regra['prioridade']?.toString() ?? '0';
              final tipoRegraLabel =
                  regra['tipo_regra_display']?.toString() ??
                  formatSnakeLabelSafe(regra['tipo_regra']?.toString() ?? '');
              final padrao = regra['padrao']?.toString() ?? '—';
              final tipoResultado =
                  regra['tipo_resultado']?.toString() ?? 'outro';
              final descricao = regra['descricao']?.toString().trim() ?? '';
              final ativo = regra['ativo'] == true;
              final isMutating = _mutatingRegraIds.contains(id);

              return DataRow(
                key: ValueKey('regra-$id'),
                cells: [
                  DataCell(
                    Text(
                      prioridade,
                      style: AppTypography.code.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      tipoRegraLabel,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(AppRadiusSm),
                      ),
                      child: SelectableText(
                        padrao,
                        style: AppTypography.code.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                  DataCell(TipoItemChip(tipo: tipoResultado)),
                  DataCell(
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: Text(
                        descricao.isEmpty ? '—' : descricao,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!authState.podeEditar)
                          StatusChip(
                            label: ativo ? 'Ativa' : 'Inativa',
                            backgroundColor: (ativo
                                    ? appColors.success
                                    : cs.onSurfaceVariant)
                                .withValues(alpha: 0.14),
                            textColor:
                                ativo ? appColors.success : cs.onSurfaceVariant,
                          )
                        else if (isMutating)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else ...[
                          Tooltip(
                            message: ativo ? 'Desativar regra' : 'Ativar regra',
                            child: Switch(
                              value: ativo,
                              onChanged: (_) => _toggleRegraAtiva(regra),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Excluir regra',
                            child: IconButton(
                              onPressed: () => _confirmarExclusaoRegra(regra),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                                color: cs.error,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildClassificacoesAprendidasView(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacingMd),
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? cs.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadiusLg),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Wrap(
            spacing: AppSpacingMd,
            runSpacing: AppSpacingSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _aprendidasSearchController,
                  decoration: InputDecoration(
                    labelText: 'Buscar código ou descrição normalizada',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                    suffixIcon: _aprendidasSearchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Limpar busca',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _aprendidasSearchController.clear();
                              setState(() {});
                              _loadAprendidas(reset: true);
                            },
                          )
                        : null,
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _scheduleSearch(() => _loadAprendidas(reset: true));
                  },
                  onSubmitted: (_) => _loadAprendidas(reset: true),
                ),
              ),
              SizedBox(
                width: 220,
                child: _CompactDropdownFilter<String?>(
                  label: 'Tipo de Item',
                  value: _aprendidaTipoFiltro,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Todos os tipos'),
                    ),
                    ..._tiposItemOpcoes.map(
                      (opt) => DropdownMenuItem<String?>(
                        value: opt.$1,
                        child: Text(opt.$2),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() => _aprendidaTipoFiltro = val);
                    _loadAprendidas(reset: true);
                  },
                ),
              ),
              IconButton.outlined(
                tooltip: 'Atualizar histórico aprendido',
                onPressed: () => _loadAprendidas(reset: true),
                icon: const Icon(Icons.refresh_rounded, size: 19),
              ),
            ],
          ),
        ),
        if (_aprendidasError != null) ...[
          const SizedBox(height: AppSpacingSm),
          _InlineErrorBanner(
            message: _aprendidasError!,
            onRetry: () => _loadAprendidas(reset: true),
          ),
        ],
        const SizedBox(height: AppSpacingMd),
        Expanded(
          child: PaginatedTable<Map<String, dynamic>>(
            minWidth: 900,
            isLoading: _loadingAprendidas,
            hasMore: _aprendidasNextCursor != null,
            onLoadMore: () => _loadAprendidas(reset: false),
            loadingWidget: const SingleChildScrollView(
              physics: NeverScrollableScrollPhysics(),
              child: SkeletonTable(rows: 5, columns: 6),
            ),
            emptyMessage: 'Nenhuma classificação aprendida registrada',
            emptySubtitle:
                'À medida que revisões humanas são confirmadas ou corrigidas, o aprendizado aparece aqui.',
            columns: const [
              DataColumn(label: Text('Código')),
              DataColumn(label: Text('Descrição Normalizada')),
              DataColumn(label: Text('Tipo Aprendido')),
              DataColumn(label: Text('Origem')),
              DataColumn(label: Text('Usos'), numeric: true),
              DataColumn(label: Text('Atualizado em')),
            ],
            data: _aprendidas,
            rowBuilder: (item, index) {
              final id = item['id']?.toString() ?? '$index';
              final codigo = item['codigo_item']?.toString() ?? '—';
              final descricaoNorm =
                  item['descricao_normalizada']?.toString() ?? '—';
              final tipoItem = item['tipo_item']?.toString() ?? 'outro';
              final origem = formatSnakeLabelSafe(
                item['origem']?.toString() ?? '',
                emptyFallback: 'Manual',
              );
              final usos = NumberFormatter.formatInteger(
                item['contador_usos'] ?? 0,
              );
              final atualizadoEm = DateFormatter.formatDateTime(
                item['atualizado_em'],
              );

              return DataRow(
                key: ValueKey('aprendida-$id'),
                cells: [
                  DataCell(
                    SelectableText(
                      codigo,
                      style: AppTypography.code.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  DataCell(
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: Tooltip(
                        message: descricaoNorm,
                        child: Text(
                          descricaoNorm,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  DataCell(TipoItemChip(tipo: tipoItem)),
                  DataCell(
                    Text(
                      origem,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      usos,
                      style: AppTypography.code.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      atualizadoEm.isEmpty ? '—' : atualizadoEm,
                      style: AppTypography.code.copyWith(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Widgets Auxiliares Privados (Modais & Componentes de Filtro)
// =============================================================================

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;
  final Color backgroundColor;
  final Color borderColor;

  const _StickyTabBarDelegate({
    required this.tabBar,
    required this.backgroundColor,
    required this.borderColor,
  });

  @override
  double get minExtent => tabBar.preferredSize.height + 1;

  @override
  double get maxExtent => tabBar.preferredSize.height + 1;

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
      padding: const EdgeInsets.symmetric(horizontal: AppSpacingLg),
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _StickyTabBarDelegate oldDelegate) {
    return oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.tabBar != tabBar;
  }
}

class _CompactDropdownFilter<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _CompactDropdownFilter({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _InlineErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _InlineErrorBanner({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacingMd,
        vertical: AppSpacingSm + 2,
      ),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(AppRadiusMd),
        border: Border.all(color: cs.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: cs.error, size: 20),
          const SizedBox(width: AppSpacingSm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }
}

class _CorrigirRevisaoDialog extends StatefulWidget {
  final Map<String, dynamic> item;
  final List<(String, String)> tiposOpcoes;

  const _CorrigirRevisaoDialog({
    required this.item,
    required this.tiposOpcoes,
  });

  @override
  State<_CorrigirRevisaoDialog> createState() => _CorrigirRevisaoDialogState();
}

class _CorrigirRevisaoDialogState extends State<_CorrigirRevisaoDialog> {
  late String _selectedTipo;
  late final TextEditingController _observacaoController;

  @override
  void initState() {
    super.initState();
    final confirm = widget.item['tipo_confirmado']?.toString().trim() ?? '';
    final sug = widget.item['tipo_sugerido']?.toString().trim() ?? 'opme';
    _selectedTipo = confirm.isNotEmpty ? confirm : sug;
    if (!widget.tiposOpcoes.any((e) => e.$1 == _selectedTipo)) {
      _selectedTipo = 'opme';
    }
    _observacaoController = TextEditingController(
      text: widget.item['observacao_revisor']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _observacaoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final codigo =
        widget.item['codigo_item']?.toString() ??
        widget.item['item_conta_codigo']?.toString() ??
        '—';
    final descricao = widget.item['descricao']?.toString() ?? '—';

    return AlertDialog(
      title: const Text('Corrigir / Confirmar Classificação'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacingMd),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      codigo,
                      style: AppTypography.code.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(descricao, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacingMd),
              Text(
                'Selecione o tipo definitivo do item',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacingSm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.tiposOpcoes.map((opt) {
                  final selected = _selectedTipo == opt.$1;
                  return ChoiceChip(
                    label: Text(opt.$2),
                    selected: selected,
                    onSelected: (_) => setState(() => _selectedTipo = opt.$1),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacingMd),
              TextField(
                controller: _observacaoController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Observação do revisor (opcional)',
                  hintText:
                      'Justifique a reclassificação ou cite referência técnica...',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: () {
            Navigator.of(context).pop((
              tipo: _selectedTipo,
              observacao: _observacaoController.text.trim(),
            ));
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Salvar Classificação'),
        ),
      ],
    );
  }
}

class _RejeitarRevisaoDialog extends StatefulWidget {
  final Map<String, dynamic> item;

  const _RejeitarRevisaoDialog({required this.item});

  @override
  State<_RejeitarRevisaoDialog> createState() => _RejeitarRevisaoDialogState();
}

class _RejeitarRevisaoDialogState extends State<_RejeitarRevisaoDialog> {
  final TextEditingController _obsController = TextEditingController();

  @override
  void dispose() {
    _obsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final codigo =
        widget.item['codigo_item']?.toString() ??
        widget.item['item_conta_codigo']?.toString() ??
        '—';

    return AlertDialog(
      title: const Text('Rejeitar Sugestão de Classificação'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirma a rejeição da sugestão automática para o item $codigo?',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacingMd),
            TextField(
              controller: _obsController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Observação / Motivo da rejeição',
                hintText: 'Informe o motivo para registro na trilha de auditoria...',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(_obsController.text.trim()),
          style: FilledButton.styleFrom(backgroundColor: cs.error),
          icon: const Icon(Icons.cancel_outlined, size: 18),
          label: const Text('Confirmar Rejeição'),
        ),
      ],
    );
  }
}

class _NovoCatalogoOpmeDialog extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic> payload) onSubmit;

  const _NovoCatalogoOpmeDialog({required this.onSubmit});

  @override
  State<_NovoCatalogoOpmeDialog> createState() =>
      _NovoCatalogoOpmeDialogState();
}

class _NovoCatalogoOpmeDialogState extends State<_NovoCatalogoOpmeDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _codigoTussController = TextEditingController();
  final TextEditingController _descricaoController = TextEditingController();
  final TextEditingController _palavrasController = TextEditingController();
  String _tipo = 'opme';
  DateTime _vigenciaInicio = DateTime.now();
  bool _submitting = false;
  String? _errorMsg;

  @override
  void dispose() {
    _codigoTussController.dispose();
    _descricaoController.dispose();
    _palavrasController.dispose();
    super.dispose();
  }

  Future<void> _selecionarData() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _vigenciaInicio,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _vigenciaInicio = picked);
    }
  }

  Future<void> _salvar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });

    final palavras = _palavrasController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final payload = <String, dynamic>{
      'codigo_tuss': _codigoTussController.text.trim(),
      'descricao': _descricaoController.text.trim(),
      'tipo': _tipo,
      'palavras_chave': palavras,
      'vigencia_inicio': DateFormatter.formatForApi(_vigenciaInicio),
      'ativo': true,
    };

    try {
      await widget.onSubmit(payload);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMsg = ApiClient.extractErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;

    return AlertDialog(
      title: const Text('Novo Item no Catálogo Mestre OPME'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMsg != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacingSm + 2),
                    decoration: BoxDecoration(
                      color: cs.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadiusSm),
                    ),
                    child: Text(
                      _errorMsg!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacingMd),
                ],
                TextFormField(
                  controller: _codigoTussController,
                  decoration: const InputDecoration(
                    labelText: 'Código TUSS *',
                    hintText: 'Ex.: 70010012',
                  ),
                  validator: (v) {
                    final clean = v?.trim() ?? '';
                    if (clean.isEmpty) return 'Informe o código TUSS.';
                    if (clean.length > 20) return 'Máximo de 20 caracteres.';
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _descricaoController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Descrição Técnica *',
                    hintText: 'Ex.: Prótese articular total de quadril não cimentada',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Informe a descrição do item.'
                          : null,
                ),
                const SizedBox(height: AppSpacingMd),
                _CompactDropdownFilter<String>(
                  label: 'Tipo no Catálogo',
                  value: _tipo,
                  items: const [
                    DropdownMenuItem(value: 'opme', child: Text('OPME')),
                    DropdownMenuItem(
                      value: 'material_comum',
                      child: Text('Material Comum'),
                    ),
                    DropdownMenuItem(
                      value: 'medicamento',
                      child: Text('Medicamento'),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _tipo = val);
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _palavrasController,
                  decoration: const InputDecoration(
                    labelText: 'Palavras-chave / Sinônimos (separados por vírgula)',
                    hintText: 'Ex.: protese quadril, haste femoral, acetabulo',
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                InkWell(
                  onTap: _selecionarData,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Início de Vigência',
                      suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                    child: Text(DateFormatter.format(_vigenciaInicio)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _salvar,
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: const Text('Cadastrar Item'),
        ),
      ],
    );
  }
}

class _NovaRegraDialog extends StatefulWidget {
  final List<(String, String)> tiposRegra;
  final List<(String, String)> tiposResultado;
  final Future<void> Function(Map<String, dynamic> payload) onSubmit;

  const _NovaRegraDialog({
    required this.tiposRegra,
    required this.tiposResultado,
    required this.onSubmit,
  });

  @override
  State<_NovaRegraDialog> createState() => _NovaRegraDialogState();
}

class _NovaRegraDialogState extends State<_NovaRegraDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _padraoController = TextEditingController();
  final TextEditingController _prioridadeController =
      TextEditingController(text: '10');
  final TextEditingController _descricaoController = TextEditingController();
  String _tipoRegra = 'palavra_chave';
  String _tipoResultado = 'opme';
  bool _submitting = false;
  String? _errorMsg;

  @override
  void dispose() {
    _padraoController.dispose();
    _prioridadeController.dispose();
    _descricaoController.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });

    final prioridade = int.tryParse(_prioridadeController.text.trim()) ?? 0;
    final payload = <String, dynamic>{
      'tipo_regra': _tipoRegra,
      'padrao': _padraoController.text.trim(),
      'tipo_resultado': _tipoResultado,
      'prioridade': prioridade < 0 ? 0 : prioridade,
      'descricao': _descricaoController.text.trim(),
      'ativo': true,
    };

    try {
      await widget.onSubmit(payload);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMsg = ApiClient.extractErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;

    return AlertDialog(
      title: const Text('Nova Regra Determinística'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMsg != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacingSm + 2),
                    decoration: BoxDecoration(
                      color: cs.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadiusSm),
                    ),
                    child: Text(
                      _errorMsg!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacingMd),
                ],
                _CompactDropdownFilter<String>(
                  label: 'Tipo de Regra',
                  value: _tipoRegra,
                  items: widget.tiposRegra
                      .map(
                        (opt) => DropdownMenuItem<String>(
                          value: opt.$1,
                          child: Text(opt.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _tipoRegra = val);
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _padraoController,
                  style: AppTypography.code,
                  decoration: const InputDecoration(
                    labelText: 'Padrão / Expressão *',
                    hintText: 'Ex.: ^7001|STENT|MARCAPASSO',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Informe o padrão da regra.'
                          : null,
                ),
                const SizedBox(height: AppSpacingMd),
                _CompactDropdownFilter<String>(
                  label: 'Classificar Como (Resultado)',
                  value: _tipoResultado,
                  items: widget.tiposResultado
                      .map(
                        (opt) => DropdownMenuItem<String>(
                          value: opt.$1,
                          child: Text(opt.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _tipoResultado = val);
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _prioridadeController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Prioridade (maior executa primeiro)',
                    hintText: '10',
                  ),
                  validator: (v) {
                    final parsed = int.tryParse(v?.trim() ?? '');
                    if (parsed == null || parsed < 0) {
                      return 'Informe um inteiro maior ou igual a zero.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _descricaoController,
                  decoration: const InputDecoration(
                    labelText: 'Descrição / Nota Técnica',
                    hintText: 'Ex.: Identifica próteses ortopédicas por prefixo TUSS',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _salvar,
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: const Text('Salvar Regra'),
        ),
      ],
    );
  }
}
