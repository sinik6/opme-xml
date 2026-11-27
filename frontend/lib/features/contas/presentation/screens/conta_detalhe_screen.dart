import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Tela executiva de Detalhe da Conta Médica com 4 abas integradas à API (`SPEC.md`).
class ContaDetalheScreen extends ConsumerStatefulWidget {
  final String contaId;

  const ContaDetalheScreen({
    super.key,
    required this.contaId,
  });

  @override
  ConsumerState<ContaDetalheScreen> createState() => _ContaDetalheScreenState();
}

class _ContaDetalheScreenState extends ConsumerState<ContaDetalheScreen>
    with SingleTickerProviderStateMixin {
  static const List<FilterChipOption> _tipoItemOptions = [
    FilterChipOption(
      value: 'opme',
      label: 'OPME',
      icon: Icons.medical_services_outlined,
    ),
    FilterChipOption(
      value: 'medicamento',
      label: 'Medicamento',
      icon: Icons.medication_outlined,
    ),
    FilterChipOption(
      value: 'material_comum',
      label: 'Material Comum',
      icon: Icons.inventory_2_outlined,
    ),
    FilterChipOption(
      value: 'taxa_diaria',
      label: 'Taxa / Diária',
      icon: Icons.local_hospital_outlined,
    ),
    FilterChipOption(
      value: 'agregado_mat_med_opme',
      label: 'Agregado MAT/MED/OPME',
      icon: Icons.layers_outlined,
    ),
    FilterChipOption(
      value: 'outro',
      label: 'Outro',
      icon: Icons.category_outlined,
    ),
  ];

  static const List<FilterChipOption> _glosaStatusOptions = [
    FilterChipOption(value: 'aplicada', label: 'Aplicada'),
    FilterChipOption(value: 'nao_aceita', label: 'Não Aceita'),
    FilterChipOption(value: 'em_recurso', label: 'Em Recurso'),
    FilterChipOption(value: 'recuperada_parcial', label: 'Recup. Parcial'),
    FilterChipOption(value: 'recuperada_total', label: 'Recup. Total'),
    FilterChipOption(value: 'aceita', label: 'Aceita'),
    FilterChipOption(value: 'encerrada', label: 'Encerrada'),
  ];

  late final TabController _tabController;
  int _activeTabIndex = 0;

  Map<String, dynamic>? _conta;
  Map<String, dynamic>? _resumo;
  bool _isLoadingHeader = true;
  String? _headerError;

  // Aba 2 — Itens da Conta
  List<Map<String, dynamic>> _itens = <Map<String, dynamic>>[];
  bool _isLoadingItens = false;
  String? _itensNextCursor;
  bool _itensHasMore = false;
  String? _selectedTipoItem;
  bool _onlyDuplicidade = false;
  final TextEditingController _itensSearchController = TextEditingController();
  Timer? _itensSearchDebounce;

  // Aba 3 — Glosas da Conta
  List<Map<String, dynamic>> _glosas = <Map<String, dynamic>>[];
  bool _isLoadingGlosas = false;
  String? _glosasNextCursor;
  bool _glosasHasMore = false;
  String? _selectedGlosaStatus;

  // Aba 4 — Pagamentos da Conta
  List<Map<String, dynamic>> _pagamentos = <Map<String, dynamic>>[];
  bool _isLoadingPagamentos = false;
  String? _pagamentosNextCursor;
  bool _pagamentosHasMore = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_handleTabChanged);
    _loadAll(silent: false);
  }

  @override
  void didUpdateWidget(covariant ContaDetalheScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contaId != widget.contaId) {
      _resetAllPagination();
      _loadAll(silent: false);
    }
  }

  @override
  void dispose() {
    _itensSearchDebounce?.cancel();
    _itensSearchController.dispose();
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (_activeTabIndex != _tabController.index && mounted) {
      setState(() => _activeTabIndex = _tabController.index);
    }
  }

  void _resetAllPagination() {
    _itensNextCursor = null;
    _itensHasMore = false;
    _glosasNextCursor = null;
    _glosasHasMore = false;
    _pagamentosNextCursor = null;
    _pagamentosHasMore = false;
  }

  Future<void> _loadAll({required bool silent}) async {
    if (!silent) {
      setState(() {
        _isLoadingHeader = true;
        _headerError = null;
      });
    }

    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait<Map<String, dynamic>>([
        api.getConta(widget.contaId),
        api.getContaResumo(widget.contaId),
      ]);

      if (!mounted) return;
      setState(() {
        _conta = results[0];
        _resumo = results[1];
        _isLoadingHeader = false;
        _headerError = null;
      });

      await Future.wait<void>([
        _loadItens(append: false),
        _loadGlosas(append: false),
        _loadPagamentos(append: false),
      ]);
    } catch (e) {
      final message = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar os dados desta conta médica.',
      );
      if (!mounted) return;
      setState(() {
        _isLoadingHeader = false;
        _headerError = message;
      });
    }
  }

  Future<void> _refreshHeaderAndResumoOnly() async {
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait<Map<String, dynamic>>([
        api.getConta(widget.contaId),
        api.getContaResumo(widget.contaId),
      ]);
      if (!mounted) return;
      setState(() {
        _conta = results[0];
        _resumo = results[1];
      });
    } catch (_) {
      // Mantém dados em tela caso atualização silenciosa oscile.
    }
  }

  Future<void> _loadItens({required bool append}) async {
    if (_isLoadingItens) return;
    if (append && (_itensNextCursor == null || _itensNextCursor!.isEmpty)) {
      return;
    }

    setState(() => _isLoadingItens = true);

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final search = _itensSearchController.text.trim();

      final response = await api.getItensConta(
        contaId: widget.contaId,
        cursor: append ? _itensNextCursor : null,
        pageSize: pageSize,
        tipoItem: _selectedTipoItem,
        possivelDuplicidade: _onlyDuplicidade ? true : null,
        search: search.isEmpty ? null : search,
      );

      final rawResults = response['results'] as List? ?? const [];
      final parsed = rawResults
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final nextCursor = response['next_cursor'] as String?;

      if (!mounted) return;
      setState(() {
        _itens = append ? <Map<String, dynamic>>[..._itens, ...parsed] : parsed;
        _itensNextCursor = nextCursor;
        _itensHasMore = nextCursor != null && nextCursor.isNotEmpty;
        _isLoadingItens = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingItens = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Erro ao carregar os itens da conta.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _loadGlosas({required bool append}) async {
    if (_isLoadingGlosas) return;
    if (append && (_glosasNextCursor == null || _glosasNextCursor!.isEmpty)) {
      return;
    }

    setState(() => _isLoadingGlosas = true);

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);

      final response = await api.getGlosas(
        contaId: widget.contaId,
        cursor: append ? _glosasNextCursor : null,
        pageSize: pageSize,
        status: _selectedGlosaStatus,
      );

      final rawResults = response['results'] as List? ?? const [];
      final parsed = rawResults
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final nextCursor = response['next_cursor'] as String?;

      if (!mounted) return;
      setState(() {
        _glosas =
            append ? <Map<String, dynamic>>[..._glosas, ...parsed] : parsed;
        _glosasNextCursor = nextCursor;
        _glosasHasMore = nextCursor != null && nextCursor.isNotEmpty;
        _isLoadingGlosas = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingGlosas = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Erro ao carregar as glosas da conta.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _loadPagamentos({required bool append}) async {
    if (_isLoadingPagamentos) return;
    if (append &&
        (_pagamentosNextCursor == null || _pagamentosNextCursor!.isEmpty)) {
      return;
    }

    setState(() => _isLoadingPagamentos = true);

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);

      final response = await api.getPagamentos(
        contaId: widget.contaId,
        cursor: append ? _pagamentosNextCursor : null,
        pageSize: pageSize,
      );

      final rawResults = response['results'] as List? ?? const [];
      final parsed = rawResults
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final nextCursor = response['next_cursor'] as String?;

      if (!mounted) return;
      setState(() {
        _pagamentos =
            append ? <Map<String, dynamic>>[..._pagamentos, ...parsed] : parsed;
        _pagamentosNextCursor = nextCursor;
        _pagamentosHasMore = nextCursor != null && nextCursor.isNotEmpty;
        _isLoadingPagamentos = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingPagamentos = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Erro ao carregar os pagamentos da conta.',
            ),
          ),
        ),
      );
    }
  }

  void _onItensFiltersChanged() {
    setState(() {
      _itensNextCursor = null;
      _itensHasMore = false;
    });
    _loadItens(append: false);
  }

  void _onItensSearchChanged(String _) {
    setState(() {});
    _itensSearchDebounce?.cancel();
    _itensSearchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _onItensFiltersChanged();
      }
    });
  }

  Future<void> _openReclassificarDialog(Map<String, dynamic> item) async {
    final authState = ref.read(authProvider);
    if (!authState.podeEditar) return;

    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ReclassificarItemDialog(item: item),
    );

    if (updated == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Item reclassificado com sucesso!'),
        ),
      );
      await Future.wait<void>([
        _loadItens(append: false),
        _refreshHeaderAndResumoOnly(),
      ]);
    }
  }

  /// Extrai de forma resiliente `(id, nome)` de `arquivo_importacao` quer venha `Map` ou `String` (UUID).
  static (String?, String?) _extractArquivoImportacao(Map<String, dynamic> c) {
    final rawArq = c['arquivo_importacao'];
    String? id;
    String? nome;

    if (rawArq is Map) {
      final rawId = rawArq['id']?.toString().trim();
      final rawNome = rawArq['nome_original']?.toString().trim();
      if (rawId != null && rawId.isNotEmpty) id = rawId;
      if (rawNome != null && rawNome.isNotEmpty) nome = rawNome;
    } else if (rawArq is String && rawArq.trim().isNotEmpty) {
      id = rawArq.trim();
    }

    final fallbackId = c['arquivo_importacao_id']?.toString().trim();
    if ((id == null || id.isEmpty) &&
        fallbackId != null &&
        fallbackId.isNotEmpty) {
      id = fallbackId;
    }

    final fallbackNome = c['arquivo_importacao_nome']?.toString().trim();
    if ((nome == null || nome.isEmpty) &&
        fallbackNome != null &&
        fallbackNome.isNotEmpty) {
      nome = fallbackNome;
    }

    return (id, nome);
  }

  static Decimal _computeSaldo(Map<String, dynamic> c) {
    if (c['saldo'] != null) {
      return CurrencyFormatter.toDecimal(c['saldo']);
    }
    final apresentado = CurrencyFormatter.toDecimal(c['valor_apresentado']);
    final glosado = CurrencyFormatter.toDecimal(c['valor_glosado']);
    final recuperado = CurrencyFormatter.toDecimal(c['valor_recuperado']);
    final pago = CurrencyFormatter.toDecimal(c['valor_pago']);
    return apresentado - glosado + recuperado - pago;
  }

  static (Color, IconData, String) _resolveContaStatus(
    String? rawStatus,
    BuildContext context,
  ) {
    final normalized = (rawStatus ?? '').trim().toLowerCase();
    final cs = Theme.of(context).colorScheme;
    final ext = context.appColors;

    switch (normalized) {
      case 'recebida':
        return (ext.info, Icons.inbox_outlined, 'Recebida');
      case 'processada':
        return (cs.primary, Icons.fact_check_outlined, 'Processada');
      case 'com_glosa':
        return (
          AppColors.statusGlosaAplicada,
          Icons.warning_amber_rounded,
          'Com Glosa',
        );
      case 'em_recurso':
        return (AppColors.statusEmRecurso, Icons.gavel_rounded, 'Em Recurso');
      case 'quitada':
        return (ext.success, Icons.verified_outlined, 'Quitada');
      case 'cancelada':
        return (cs.onSurfaceVariant, Icons.cancel_outlined, 'Cancelada');
      default:
        return (
          cs.onSurfaceVariant,
          Icons.receipt_long_outlined,
          formatSnakeLabelSafe(normalized, emptyFallback: 'Indefinida'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    // Reatividade automática a unidade selecionada (CONST-012) e pageSize
    ref.watch(selectedUnidadeIdProvider);
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _loadAll(silent: true);
      }
    });
    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next) {
        _loadItens(append: false);
        _loadGlosas(append: false);
        _loadPagamentos(append: false);
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _buildBody(context, authState),
    );
  }

  Widget _buildBody(BuildContext context, AuthState authState) {
    if (_isLoadingHeader && _conta == null) {
      return _buildLoadingSkeleton();
    }

    if (_headerError != null || _conta == null) {
      return _buildErrorState(context);
    }

    final c = _conta!;
    final totalItensCount = int.tryParse(
          (_resumo?['total_itens'] ?? c['total_itens'] ?? _itens.length)
              .toString(),
        ) ??
        _itens.length;

    return RefreshIndicator(
      onRefresh: () => _loadAll(silent: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FadeSlideIn(
              child: _buildHeaderCard(context, c),
            ),
            const SizedBox(height: AppSpacingMd),
            FadeSlideIn(
              delay: const Duration(milliseconds: 45),
              child: _buildTabNavigationCard(context, totalItensCount),
            ),
            const SizedBox(height: AppSpacingMd),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              child: _buildActiveTabContent(
                context,
                c: c,
                authState: authState,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SkeletonCard(height: 150),
          const SizedBox(height: AppSpacingMd),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 1000
                  ? 4
                  : (constraints.maxWidth >= 600 ? 2 : 1);
              const spacing = AppSpacingMd;
              final w = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: List.generate(
                  4,
                  (_) => SizedBox(width: w, child: const SkeletonCard()),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacingMd),
          const SkeletonTable(columns: 6, rows: 6),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingXl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Container(
            padding: const EdgeInsets.all(AppSpacingXl),
            decoration: BoxDecoration(
              color: theme.cardTheme.color ?? cs.surfaceContainer,
              borderRadius: BorderRadius.circular(AppRadiusLg),
              border: Border.all(color: cs.error.withValues(alpha: 0.4)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded, size: 46, color: cs.error),
                const SizedBox(height: AppSpacingMd),
                Text(
                  'Conta médica indisponível',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  _headerError ??
                      'Verifique se você possui permissão para esta unidade hospitalar.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacingLg),
                Wrap(
                  spacing: AppSpacingSm,
                  runSpacing: AppSpacingSm,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => context.go('/contas'),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('Voltar para Contas'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _loadAll(silent: false),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(BuildContext context, Map<String, dynamic> c) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

    final numeroConta = (c['numero_conta']?.toString() ?? '').trim();
    final numeroGuia = (c['numero_guia']?.toString() ?? '').trim();
    final unidadeNome = (c['unidade_nome']?.toString() ?? '').trim();
    final convenioNome = (c['convenio_nome']?.toString() ?? '').trim();
    final statusRaw = c['status_conta']?.toString();
    final (statusColor, statusIcon, statusLabel) =
        _resolveContaStatus(statusRaw, context);
    final saldo = _computeSaldo(c);
    final (importacaoId, importacaoNome) = _extractArquivoImportacao(c);

    return Container(
      padding: const EdgeInsets.all(AppSpacingLg),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: AppShadows.elevation1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacingMd,
            runSpacing: AppSpacingSm,
            children: [
              TextButton.icon(
                onPressed: () => context.go('/contas'),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Contas Médicas'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
              ),
              Wrap(
                spacing: AppSpacingSm,
                runSpacing: AppSpacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (importacaoId != null && importacaoId.isNotEmpty)
                    ActionChip(
                      avatar: Icon(
                        Icons.folder_open_rounded,
                        size: 16,
                        color: cs.primary,
                      ),
                      label: Text(
                        importacaoNome != null && importacaoNome.isNotEmpty
                            ? 'Origem: ${StringFormatter.truncate(importacaoNome, 28)}'
                            : 'Importação #${StringFormatter.truncate(importacaoId, 8, ellipsis: '')}',
                      ),
                      tooltip: 'Abrir lote de importação de origem',
                      onPressed: () => context.go('/importacoes/$importacaoId'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _loadAll(silent: true),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Atualizar'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacingMd),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacingLg,
            runSpacing: AppSpacingMd,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacingSm + 2,
                    runSpacing: AppSpacingXs,
                    children: [
                      Text(
                        'Conta ${numeroConta.isEmpty ? '—' : numeroConta}',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      StatusChip(
                        label:
                            c['status_display']?.toString().trim().isNotEmpty ==
                                    true
                                ? c['status_display'].toString()
                                : statusLabel,
                        backgroundColor: statusColor.withValues(alpha: 0.14),
                        textColor: statusColor,
                        icon: statusIcon,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: AppSpacingMd,
                    runSpacing: 4,
                    children: [
                      _MetaInlineBadge(
                        icon: Icons.confirmation_number_outlined,
                        label:
                            'Guia: ${numeroGuia.isEmpty ? 'Não informada' : numeroGuia}',
                      ),
                      _MetaInlineBadge(
                        icon: Icons.domain_rounded,
                        label: unidadeNome.isEmpty
                            ? 'Unidade não informada'
                            : unidadeNome,
                      ),
                      _MetaInlineBadge(
                        icon: Icons.handshake_outlined,
                        label: convenioNome.isEmpty
                            ? 'Convênio não informado'
                            : convenioNome,
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacingMd,
                  vertical: AppSpacingSm + 2,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Saldo Conciliado',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      CurrencyFormatter.format(saldo),
                      style: AppTypography.monetaryLarge.copyWith(
                        color: saldo < Decimal.zero
                            ? cs.error
                            : (saldo == Decimal.zero
                                ? ext.success
                                : ext.warning),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTabNavigationCard(BuildContext context, int totalItensCount) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: TabBar(
        controller: _tabController,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        onTap: (index) => setState(() => _activeTabIndex = index),
        tabs: [
          const Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.analytics_outlined, size: 18),
                SizedBox(width: 8),
                Text('Resumo & Composição'),
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.list_alt_rounded, size: 18),
                const SizedBox(width: 8),
                Text('Itens ($totalItensCount)'),
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.gavel_rounded, size: 18),
                const SizedBox(width: 8),
                Text('Glosas (${_glosas.length}${_glosasHasMore ? '+' : ''})'),
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.payments_outlined, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Pagamentos (${_pagamentos.length}${_pagamentosHasMore ? '+' : ''})',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTabContent(
    BuildContext context, {
    required Map<String, dynamic> c,
    required AuthState authState,
  }) {
    switch (_activeTabIndex) {
      case 0:
        return KeyedSubtree(
          key: const ValueKey<String>('tab_resumo'),
          child: _buildResumoTab(context, c),
        );
      case 1:
        return KeyedSubtree(
          key: const ValueKey<String>('tab_itens'),
          child: _buildItensTab(context, authState),
        );
      case 2:
        return KeyedSubtree(
          key: const ValueKey<String>('tab_glosas'),
          child: _buildGlosasTab(context),
        );
      case 3:
        return KeyedSubtree(
          key: const ValueKey<String>('tab_pagamentos'),
          child: _buildPagamentosTab(context, c),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  // ---------------------------------------------------------------------------
  // ABA 1: Resumo & Composição por Tipo (`getConta` + `getContaResumo`)
  // ---------------------------------------------------------------------------

  Widget _buildResumoTab(BuildContext context, Map<String, dynamic> c) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

    final valorApresentado =
        CurrencyFormatter.toDecimal(c['valor_apresentado']);
    final valorGlosado = CurrencyFormatter.toDecimal(c['valor_glosado']);
    final valorRecuperado = CurrencyFormatter.toDecimal(c['valor_recuperado']);
    final valorPago = CurrencyFormatter.toDecimal(c['valor_pago']);

    final rawPorTipo = _resumo?['por_tipo_item'];
    final porTipoList = rawPorTipo is List
        ? rawPorTipo
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final rawProcedimentos = c['procedimentos'];
    final procedimentos = rawProcedimentos is List
        ? rawProcedimentos
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final (importacaoId, importacaoNome) = _extractArquivoImportacao(c);
    final pacienteRef = (c['paciente_ref']?.toString() ?? '').trim();
    final observacoes = (c['observacoes']?.toString() ?? '').trim();

    final kpiCards = <Widget>[
      AnimatedKpiCard(
        title: 'Valor Apresentado',
        formattedValue: CurrencyFormatter.format(valorApresentado),
        numericValue: valorApresentado.toDouble(),
        isCurrency: true,
        subtitle: 'Total faturado na conta',
        icon: Icons.upload_file_outlined,
        accentColor: cs.primary,
      ),
      AnimatedKpiCard(
        title: 'Valor Glosado',
        formattedValue: CurrencyFormatter.format(valorGlosado),
        numericValue: valorGlosado.toDouble(),
        isCurrency: true,
        subtitle: 'Total retido pela operadora',
        icon: Icons.report_problem_outlined,
        accentColor: AppColors.statusGlosaAplicada,
      ),
      AnimatedKpiCard(
        title: 'Valor Recuperado',
        formattedValue: CurrencyFormatter.format(valorRecuperado),
        numericValue: valorRecuperado.toDouble(),
        isCurrency: true,
        subtitle: 'Revertido via recurso de glosa',
        icon: Icons.published_with_changes_rounded,
        accentColor: ext.success,
      ),
      AnimatedKpiCard(
        title: 'Valor Pago',
        formattedValue: CurrencyFormatter.format(valorPago),
        numericValue: valorPago.toDouble(),
        isCurrency: true,
        subtitle: 'Recebimentos baixados',
        icon: Icons.payments_outlined,
        accentColor: cs.secondary,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1060
                ? 4
                : (constraints.maxWidth >= 600 ? 2 : 1);
            const spacing = AppSpacingMd;
            final itemWidth =
                (constraints.maxWidth - (spacing * (cols - 1))) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: kpiCards
                  .map((card) => SizedBox(width: itemWidth, child: card))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: AppSpacingLg),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 960;
            final composicaoCard = _buildComposicaoTipoCard(
              context,
              porTipoList: porTipoList,
              valorApresentadoConta: valorApresentado,
            );
            final metadadosCard = _buildMetadadosContaCard(
              context,
              c: c,
              pacienteRef: pacienteRef,
              observacoes: observacoes,
              importacaoId: importacaoId,
              importacaoNome: importacaoNome,
            );

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: composicaoCard),
                  const SizedBox(width: AppSpacingLg),
                  Expanded(flex: 5, child: metadadosCard),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                composicaoCard,
                const SizedBox(height: AppSpacingLg),
                metadadosCard,
              ],
            );
          },
        ),
        if (procedimentos.isNotEmpty) ...[
          const SizedBox(height: AppSpacingLg),
          Container(
            padding: const EdgeInsets.all(AppSpacingLg),
            decoration: BoxDecoration(
              color: theme.cardTheme.color ?? cs.surfaceContainer,
              borderRadius: BorderRadius.circular(AppRadiusLg),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Procedimentos Realizados (${procedimentos.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                ...procedimentos.map((proc) {
                  final tuss = (proc['codigo_tuss']?.toString() ?? '').trim();
                  final desc = (proc['descricao']?.toString() ?? '').trim();
                  final dt = DateFormatter.format(proc['data_realizacao']);
                  final val = CurrencyFormatter.toDecimal(proc['valor']);
                  return Container(
                    margin: const EdgeInsets.only(bottom: AppSpacingSm),
                    padding: const EdgeInsets.all(AppSpacingMd),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(AppRadiusMd),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer,
                            borderRadius: BorderRadius.circular(AppRadiusSm),
                          ),
                          child: Text(
                            tuss.isEmpty ? 'TUSS' : tuss,
                            style: AppTypography.code.copyWith(
                              color: cs.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacingMd),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                desc.isEmpty ? 'Procedimento médico' : desc,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (dt.isNotEmpty)
                                Text(
                                  'Realizado em $dt',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(val),
                          style: AppTypography.monetary.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildComposicaoTipoCard(
    BuildContext context, {
    required List<Map<String, dynamic>> porTipoList,
    required Decimal valorApresentadoConta,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

    var somaTipos = Decimal.zero;
    for (final row in porTipoList) {
      somaTipos += CurrencyFormatter.toDecimal(row['total']);
    }
    final baseCalculo =
        somaTipos > Decimal.zero ? somaTipos : valorApresentadoConta;

    return Container(
      padding: const EdgeInsets.all(AppSpacingLg),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Composição Financeira por Tipo de Item',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Distribuição de OPME, medicamentos, materiais e taxas na conta.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Icon(Icons.pie_chart_outline_rounded, color: cs.primary),
            ],
          ),
          const SizedBox(height: AppSpacingMd),
          if (porTipoList.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacingXl),
              child: Center(
                child: Text(
                  'Nenhum item classificado vinculado a esta conta.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            ...porTipoList.map((row) {
              final tipo = (row['tipo_item']?.toString() ?? 'outro').trim();
              final total = CurrencyFormatter.toDecimal(row['total']);
              final glosado = CurrencyFormatter.toDecimal(row['glosado']);
              final liberado = CurrencyFormatter.toDecimal(row['liberado']);
              final recuperado = CurrencyFormatter.toDecimal(row['recuperado']);
              final qtd = CurrencyFormatter.toDecimal(row['count']);

              final shareDouble = baseCalculo > Decimal.zero
                  ? ((total / baseCalculo)
                          .toDecimal(scaleOnInfinitePrecision: 4))
                      .toDouble()
                      .clamp(0.0, 1.0)
                  : 0.0;
              final sharePercent = shareDouble * 100.0;

              final tipoColor =
                  TipoItemChip.tipoConfig[tipo.toLowerCase()]?.$1 ?? cs.primary;

              return HoverScaleCard(
                padding: const EdgeInsets.all(AppSpacingMd),
                highlightColor: tipoColor,
                onTap: () {
                  setState(() {
                    _selectedTipoItem = tipo;
                    _activeTabIndex = 1;
                  });
                  _tabController.animateTo(1);
                  _onItensFiltersChanged();
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacingSm,
                      runSpacing: AppSpacingXs,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TipoItemChip(tipo: tipo),
                            const SizedBox(width: 8),
                            Text(
                              'Qtd: ${NumberFormatter.formatDecimal(qtd)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              CurrencyFormatter.format(total),
                              style: AppTypography.monetary.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tipoColor.withValues(alpha: 0.12),
                                borderRadius:
                                    BorderRadius.circular(AppRadiusFull),
                              ),
                              child: Text(
                                NumberFormatter.formatPercent(
                                  sharePercent,
                                  decimalDigits: 1,
                                ),
                                style: AppTypography.monetarySmall.copyWith(
                                  color: tipoColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadiusFull),
                      child: LinearProgressIndicator(
                        value: shareDouble,
                        minHeight: 7,
                        backgroundColor: cs.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation<Color>(tipoColor),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: AppSpacingMd,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Liberado: ${CurrencyFormatter.format(liberado)}',
                          style: AppTypography.monetarySmall.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          'Glosado: ${CurrencyFormatter.format(glosado)}',
                          style: AppTypography.monetarySmall.copyWith(
                            color: glosado > Decimal.zero
                                ? AppColors.statusGlosaAplicada
                                : cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          'Recuperado: ${CurrencyFormatter.format(recuperado)}',
                          style: AppTypography.monetarySmall.copyWith(
                            color: recuperado > Decimal.zero
                                ? ext.success
                                : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }).expand((widget) => [widget, const SizedBox(height: AppSpacingSm)]),
        ],
      ),
    );
  }

  Widget _buildMetadadosContaCard(
    BuildContext context, {
    required Map<String, dynamic> c,
    required String pacienteRef,
    required String observacoes,
    required String? importacaoId,
    required String? importacaoNome,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    String fmtDate(dynamic val) {
      final res = DateFormatter.format(val);
      return res.isEmpty ? '—' : res;
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacingLg),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Dados de Atendimento e Rastreabilidade',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacingMd),
          _DetailInfoRow(
            label: 'Unidade Hospitalar',
            value: (c['unidade_nome']?.toString() ?? '').trim().isEmpty
                ? '—'
                : c['unidade_nome'].toString(),
          ),
          _DetailInfoRow(
            label: 'Convênio / Operadora',
            value: (c['convenio_nome']?.toString() ?? '').trim().isEmpty
                ? 'Não informado'
                : c['convenio_nome'].toString(),
          ),
          _DetailInfoRow(
            label: 'Paciente (Hash LGPD)',
            value: pacienteRef.isEmpty
                ? '—'
                : StringFormatter.truncate(pacienteRef, 24),
            monospace: true,
          ),
          _DetailInfoRow(
            label: 'Data de Atendimento',
            value: fmtDate(c['data_atendimento']),
          ),
          _DetailInfoRow(
            label: 'Data de Internação',
            value: fmtDate(c['data_internacao']),
          ),
          _DetailInfoRow(
            label: 'Data de Alta',
            value: fmtDate(c['data_alta']),
          ),
          _DetailInfoRow(
            label: 'Envio Faturamento',
            value: fmtDate(c['data_envio']),
          ),
          if (importacaoId != null && importacaoId.isNotEmpty) ...[
            const Divider(height: AppSpacingLg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Arquivo de Importação',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        importacaoNome != null && importacaoNome.isNotEmpty
                            ? importacaoNome
                            : importacaoId,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacingSm),
                FilledButton.tonalIcon(
                  onPressed: () => context.go('/importacoes/$importacaoId'),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Ver Lote'),
                ),
              ],
            ),
          ],
          if (observacoes.isNotEmpty) ...[
            const Divider(height: AppSpacingLg),
            Text(
              'Observações',
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              observacoes,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // ABA 2: Itens da Conta + Modal de Reclassificação (`reclassificarItem`)
  // ---------------------------------------------------------------------------

  Widget _buildItensTab(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;
    final canEdit = authState.podeEditar;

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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _itensSearchController,
                      onChanged: _onItensSearchChanged,
                      onSubmitted: (_) {
                        _itensSearchDebounce?.cancel();
                        _onItensFiltersChanged();
                      },
                      decoration: InputDecoration(
                        labelText: 'Filtrar itens desta conta',
                        hintText:
                            'Código TUSS/interno, descrição, registro ANVISA ou lote...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _itensSearchController.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Limpar busca',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _itensSearchDebounce?.cancel();
                                  _itensSearchController.clear();
                                  _onItensFiltersChanged();
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacingMd),
                  FilterChip(
                    avatar: Icon(
                      Icons.copy_all_rounded,
                      size: 16,
                      color: _onlyDuplicidade
                          ? ext.onWarningContainer
                          : cs.onSurfaceVariant,
                    ),
                    label: const Text('Possível Duplicidade'),
                    selected: _onlyDuplicidade,
                    selectedColor: ext.warningContainer,
                    checkmarkColor: ext.onWarningContainer,
                    onSelected: (val) {
                      setState(() => _onlyDuplicidade = val);
                      _onItensFiltersChanged();
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacingMd),
              FilterChipGroup(
                label: 'Tipo de Item',
                multiSelect: false,
                options: _tipoItemOptions,
                selectedValues: _selectedTipoItem != null
                    ? <String>{_selectedTipoItem!}
                    : const <String>{},
                onChanged: (values) {
                  setState(() {
                    _selectedTipoItem = values.isEmpty ? null : values.first;
                  });
                  _onItensFiltersChanged();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacingMd),
        PaginatedTable<Map<String, dynamic>>(
          minWidth: 1120,
          isLoading: _isLoadingItens,
          hasMore: _itensHasMore,
          onLoadMore: () => _loadItens(append: true),
          emptyMessage: 'Nenhum item encontrado nesta conta',
          emptySubtitle: (_selectedTipoItem != null ||
                  _onlyDuplicidade ||
                  _itensSearchController.text.trim().isNotEmpty)
              ? 'Limpe os filtros aplicados para visualizar todos os itens da conta.'
              : 'Esta conta não possui itens detalhados registrados.',
          columns: [
            const DataColumn(label: Text('Linha'), numeric: true),
            const DataColumn(label: Text('Código')),
            const DataColumn(label: Text('Descrição')),
            const DataColumn(label: Text('Tipo')),
            const DataColumn(label: Text('Classificação / Score')),
            const DataColumn(label: Text('Qtd'), numeric: true),
            const DataColumn(label: Text('Total'), numeric: true),
            const DataColumn(label: Text('Glosado'), numeric: true),
            const DataColumn(label: Text('Recuperado'), numeric: true),
            DataColumn(label: Text(canEdit ? 'Reclassificar' : 'Origem')),
          ],
          data: _itens,
          rowBuilder: (item, index) {
            final linha = item['linha_origem']?.toString() ?? '${index + 1}';
            final codigo = (item['codigo_item']?.toString() ?? '').trim();
            final descricao = (item['descricao']?.toString() ?? '').trim();
            final tipo = (item['tipo_item']?.toString() ?? 'outro').trim();
            final origemDisplay =
                (item['classificacao_origem_display']?.toString() ?? '').trim();
            final origemRaw =
                (item['classificacao_origem']?.toString() ?? '').trim();
            final origemLabel = origemDisplay.isNotEmpty
                ? origemDisplay
                : formatSnakeLabelSafe(origemRaw, emptyFallback: 'Automática');
            final score =
                int.tryParse((item['classificacao_score'] ?? 0).toString()) ??
                    0;
            final anvisa = (item['registro_anvisa']?.toString() ?? '').trim();
            final duplicidade = item['possivel_duplicidade'] == true;

            final qtd = CurrencyFormatter.toDecimal(item['quantidade']);
            final valorTotal = CurrencyFormatter.toDecimal(item['valor_total']);
            final valorGlosado =
                CurrencyFormatter.toDecimal(item['valor_glosado']);
            final valorRecuperado =
                CurrencyFormatter.toDecimal(item['valor_recuperado']);

            final scoreColor = score >= 85
                ? ext.success
                : (score >= 60 ? ext.warning : cs.onSurfaceVariant);

            return DataRow(
              cells: [
                DataCell(
                  Text(
                    linha,
                    style: AppTypography.code.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    codigo.isEmpty ? '—' : codigo,
                    style: AppTypography.code.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                DataCell(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 310),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          descricao.isEmpty ? '—' : descricao,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (anvisa.isNotEmpty || duplicidade)
                          Wrap(
                            spacing: 6,
                            children: [
                              if (anvisa.isNotEmpty)
                                Text(
                                  'ANVISA: $anvisa',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.primary,
                                  ),
                                ),
                              if (duplicidade)
                                Text(
                                  '• Possível duplicidade',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: ext.warning,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                DataCell(TipoItemChip(tipo: tipo)),
                DataCell(
                  Tooltip(
                    message: (item['classificacao_motivo']?.toString() ?? '')
                            .trim()
                            .isNotEmpty
                        ? item['classificacao_motivo'].toString()
                        : origemLabel,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scoreColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(AppRadiusFull),
                          ),
                          child: Text(
                            '$score%',
                            style: AppTypography.monetarySmall.copyWith(
                              color: scoreColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            origemLabel,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    NumberFormatter.formatDecimal(qtd),
                    style: AppTypography.monetarySmall.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.format(valorTotal),
                    style: AppTypography.monetary.copyWith(color: cs.onSurface),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.format(valorGlosado),
                    style: AppTypography.monetary.copyWith(
                      color: valorGlosado > Decimal.zero
                          ? AppColors.statusGlosaAplicada
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.format(valorRecuperado),
                    style: AppTypography.monetary.copyWith(
                      color: valorRecuperado > Decimal.zero
                          ? ext.success
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
                DataCell(
                  canEdit
                      ? OutlinedButton.icon(
                          onPressed: () => _openReclassificarDialog(item),
                          icon: const Icon(Icons.edit_attributes_outlined,
                              size: 16),
                          label: const Text('Reclassificar'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        )
                      : Text(
                          origemLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // ABA 3: Glosas da Conta (`getGlosas(contaId: widget.contaId)` -> `/glosas/$id`)
  // ---------------------------------------------------------------------------

  Widget _buildGlosasTab(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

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
          child: FilterChipGroup(
            label: 'Filtrar por Status da Glosa',
            multiSelect: false,
            options: _glosaStatusOptions,
            selectedValues: _selectedGlosaStatus != null
                ? <String>{_selectedGlosaStatus!}
                : const <String>{},
            onChanged: (values) {
              setState(() {
                _selectedGlosaStatus = values.isEmpty ? null : values.first;
                _glosasNextCursor = null;
                _glosasHasMore = false;
              });
              _loadGlosas(append: false);
            },
          ),
        ),
        const SizedBox(height: AppSpacingMd),
        PaginatedTable<Map<String, dynamic>>(
          minWidth: 980,
          isLoading: _isLoadingGlosas,
          hasMore: _glosasHasMore,
          onLoadMore: () => _loadGlosas(append: true),
          emptyMessage: 'Nenhuma glosa registrada para esta conta',
          emptySubtitle: _selectedGlosaStatus != null
              ? 'Não há glosas neste status para a conta selecionada.'
              : 'Todos os itens desta conta encontram-se sem contestações ativas.',
          onRowTap: (glosa) {
            final id = (glosa['id']?.toString() ?? '').trim();
            if (id.isNotEmpty) {
              context.go('/glosas/$id');
            }
          },
          columns: const [
            DataColumn(label: Text('Item Glosado')),
            DataColumn(label: Text('Motivo Operadora')),
            DataColumn(label: Text('Data Glosa')),
            DataColumn(label: Text('Status')),
            DataColumn(label: Text('Valor Glosado'), numeric: true),
            DataColumn(label: Text('Recuperado'), numeric: true),
            DataColumn(label: Text('Glosa Líquida'), numeric: true),
            DataColumn(label: Text('Recurso')),
          ],
          data: _glosas,
          rowBuilder: (glosa, index) {
            final id = (glosa['id']?.toString() ?? '').trim();
            final itemCod = (glosa['item_codigo']?.toString() ?? '').trim();
            final itemDesc = (glosa['item_descricao']?.toString() ?? '').trim();
            final codMotivo = (glosa['codigo_motivo']?.toString() ?? '').trim();
            final descMotivo =
                (glosa['descricao_motivo']?.toString() ?? '').trim();
            final dataGlosa = DateFormatter.format(glosa['data_glosa']);
            final status = glosa['status']?.toString();

            final vGlosado =
                CurrencyFormatter.toDecimal(glosa['valor_glosado']);
            final vRecuperado =
                CurrencyFormatter.toDecimal(glosa['valor_recuperado']);
            final vLiquida = glosa['glosa_liquida'] != null
                ? CurrencyFormatter.toDecimal(glosa['glosa_liquida'])
                : (vGlosado - vRecuperado);

            return DataRow(
              cells: [
                DataCell(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          itemCod.isEmpty ? 'Item da Conta' : itemCod,
                          style: AppTypography.code.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (itemDesc.isNotEmpty)
                          Text(
                            itemDesc,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                DataCell(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: Text(
                      codMotivo.isNotEmpty && descMotivo.isNotEmpty
                          ? '$codMotivo — $descMotivo'
                          : (descMotivo.isNotEmpty
                              ? descMotivo
                              : (codMotivo.isNotEmpty
                                  ? codMotivo
                                  : 'Não informado')),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    dataGlosa.isEmpty ? '—' : dataGlosa,
                    style: AppTypography.code.copyWith(fontSize: 12),
                  ),
                ),
                DataCell(GlosaStatusChips.build(status)),
                DataCell(
                  Text(
                    CurrencyFormatter.format(vGlosado),
                    style: AppTypography.monetary.copyWith(
                      color: AppColors.statusGlosaAplicada,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.format(vRecuperado),
                    style: AppTypography.monetary.copyWith(
                      color: vRecuperado > Decimal.zero
                          ? ext.success
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.format(vLiquida),
                    style: AppTypography.monetary.copyWith(
                      fontWeight: FontWeight.w700,
                      color: vLiquida > Decimal.zero ? ext.warning : ext.success,
                    ),
                  ),
                ),
                DataCell(
                  IconButton(
                    tooltip: 'Abrir tratativa da glosa',
                    icon: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: cs.primary,
                    ),
                    onPressed:
                        id.isEmpty ? null : () => context.go('/glosas/$id'),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // ABA 4: Pagamentos da Conta (`getPagamentos(contaId: widget.contaId)`)
  // ---------------------------------------------------------------------------

  Widget _buildPagamentosTab(BuildContext context, Map<String, dynamic> c) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

    var somaPagamentosListados = Decimal.zero;
    for (final p in _pagamentos) {
      somaPagamentosListados += CurrencyFormatter.toDecimal(p['valor_pago']);
    }
    final valorPagoConta = CurrencyFormatter.toDecimal(c['valor_pago']);
    final saldoConta = _computeSaldo(c);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900 ? 3 : 1;
            const spacing = AppSpacingMd;
            final w = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
            final cards = <Widget>[
              AnimatedKpiCard(
                title: 'Total Pago na Conta',
                formattedValue: CurrencyFormatter.format(valorPagoConta),
                subtitle: 'Consolidado financeiro da conta',
                icon: Icons.account_balance_outlined,
                accentColor: ext.success,
              ),
              AnimatedKpiCard(
                title: 'Lotes Listados',
                formattedValue: CurrencyFormatter.format(somaPagamentosListados),
                subtitle: '${_pagamentos.length} lançamento(s) de pagamento',
                icon: Icons.receipt_outlined,
                accentColor: cs.primary,
              ),
              AnimatedKpiCard(
                title: 'Saldo em Aberto',
                formattedValue: CurrencyFormatter.format(saldoConta),
                subtitle: 'Diferença líquida pendente de baixa',
                icon: Icons.balance_rounded,
                accentColor:
                    saldoConta > Decimal.zero ? ext.warning : ext.success,
              ),
            ];
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children:
                  cards.map((card) => SizedBox(width: w, child: card)).toList(),
            );
          },
        ),
        const SizedBox(height: AppSpacingMd),
        PaginatedTable<Map<String, dynamic>>(
          minWidth: 860,
          isLoading: _isLoadingPagamentos,
          hasMore: _pagamentosHasMore,
          onLoadMore: () => _loadPagamentos(append: true),
          emptyMessage: 'Nenhum pagamento registrado para esta conta',
          emptySubtitle:
              'Os lotes de recebimento conciliados para esta conta aparecerão aqui.',
          columns: const [
            DataColumn(label: Text('Data Pagamento')),
            DataColumn(label: Text('Referência / Lote')),
            DataColumn(label: Text('Valor Pago'), numeric: true),
            DataColumn(label: Text('Observação')),
            DataColumn(label: Text('Registrado por')),
            DataColumn(label: Text('Criado em')),
          ],
          data: _pagamentos,
          rowBuilder: (pag, index) {
            final dataPag = DateFormatter.format(pag['data_pagamento']);
            final refLote = (pag['referencia_lote']?.toString() ?? '').trim();
            final valorPago = CurrencyFormatter.toDecimal(pag['valor_pago']);
            final obs = (pag['observacao']?.toString() ?? '').trim();
            final usuarioNome = (pag['usuario_nome']?.toString() ?? '').trim();
            final criadoEm = DateFormatter.formatDateTime(pag['criado_em']);

            return DataRow(
              cells: [
                DataCell(
                  Text(
                    dataPag.isEmpty ? '—' : dataPag,
                    style: AppTypography.code.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    refLote.isEmpty ? 'Sem referência' : refLote,
                    style: AppTypography.code.copyWith(color: cs.primary),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.format(valorPago),
                    style: AppTypography.monetary.copyWith(
                      color: ext.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                DataCell(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(
                      obs.isEmpty ? '—' : obs,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                DataCell(
                  Text(usuarioNome.isEmpty ? 'Sistema' : usuarioNome),
                ),
                DataCell(
                  Text(
                    criadoEm.isEmpty ? '—' : criadoEm,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _MetaInlineBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaInlineBadge({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: cs.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
        ),
      ],
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;

  const _DetailInfoRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 155,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: monospace
                  ? AppTypography.code.copyWith(color: cs.onSurface)
                  : theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Modal executivo para reclassificação manual auditável de `ItemConta` (`PATCH /reclassificar/`).
class _ReclassificarItemDialog extends ConsumerStatefulWidget {
  final Map<String, dynamic> item;

  const _ReclassificarItemDialog({required this.item});

  @override
  ConsumerState<_ReclassificarItemDialog> createState() =>
      _ReclassificarItemDialogState();
}

class _ReclassificarItemDialogState
    extends ConsumerState<_ReclassificarItemDialog> {
  static const List<(String, String, String)> _tiposDisponiveis = [
    ('opme', 'OPME', 'Órteses, próteses e materiais especiais implantáveis'),
    ('medicamento', 'Medicamento', 'Fármacos, soluções e quimioterápicos'),
    (
      'material_comum',
      'Material Médico Comum',
      'Descartáveis hospitalares e insumos de rotina',
    ),
    ('taxa_diaria', 'Taxa / Diária', 'Taxas de sala, equipamentos e diárias'),
    (
      'agregado_mat_med_opme',
      'Agregado MAT/MED/OPME',
      'Pacotes ou códigos agrupados de materiais/medicamentos',
    ),
    ('outro', 'Outro', 'Demais lançamentos fora das categorias acima'),
  ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _motivoController;
  late String _selectedTipo;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final current =
        (widget.item['tipo_item']?.toString() ?? 'outro').trim().toLowerCase();
    final validCodes = _tiposDisponiveis.map((e) => e.$1).toSet();
    _selectedTipo = validCodes.contains(current) ? current : 'opme';
    _motivoController = TextEditingController();
  }

  @override
  void dispose() {
    _motivoController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final itemId = (widget.item['id']?.toString() ?? '').trim();
    if (itemId.isEmpty) return;

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      await api.reclassificarItem(
        itemId,
        tipoItem: _selectedTipo,
        motivo: _motivoController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorText = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível reclassificar o item.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final codigo = (widget.item['codigo_item']?.toString() ?? '').trim();
    final descricao = (widget.item['descricao']?.toString() ?? '').trim();

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.edit_attributes_rounded, color: cs.primary),
          const SizedBox(width: 10),
          const Expanded(
            child: Text('Reclassificar Item da Conta'),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacingMd),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        codigo.isEmpty ? 'Item sem código' : 'Código: $codigo',
                        style: AppTypography.code.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        descricao.isEmpty ? '—' : descricao,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                Text(
                  'Selecione a nova classificação',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacingSm),
                ..._tiposDisponiveis.map((entry) {
                  final (code, title, subtitle) = entry;
                  final isSelected = _selectedTipo == code;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadiusMd),
                      onTap: _isSubmitting
                          ? null
                          : () => setState(() => _selectedTipo = code),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacingMd,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? cs.primaryContainer.withValues(alpha: 0.45)
                              : cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(AppRadiusMd),
                          border: Border.all(
                            color: isSelected ? cs.primary : cs.outlineVariant,
                            width: isSelected ? 1.6 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSelected
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 20,
                              color:
                                  isSelected ? cs.primary : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    subtitle,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            TipoItemChip(tipo: code),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: AppSpacingSm),
                TextFormField(
                  controller: _motivoController,
                  enabled: !_isSubmitting,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Motivo da reclassificação manual *',
                    hintText:
                        'Ex.: Material implantável confirmado via registro ANVISA e nota fiscal...',
                    alignLabelWithHint: true,
                  ),
                  validator: (val) {
                    if (val == null || val.trim().length < 3) {
                      return 'Informe uma justificativa mínima (ao menos 3 caracteres).';
                    }
                    return null;
                  },
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: AppSpacingSm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacingSm + 2),
                    decoration: BoxDecoration(
                      color: cs.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadiusSm),
                    ),
                    child: Text(
                      _errorText!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed:
              _isSubmitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isSubmitting ? null : _submit,
          icon: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(_isSubmitting ? 'Salvando...' : 'Confirmar Classificação'),
        ),
      ],
    );
  }
}
