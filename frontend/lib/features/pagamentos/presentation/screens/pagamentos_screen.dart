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

/// Tela executiva de Conciliação de Pagamentos e Previsões de Recebimento (`SPEC.md`).
class PagamentosScreen extends ConsumerStatefulWidget {
  const PagamentosScreen({super.key});

  @override
  ConsumerState<PagamentosScreen> createState() => _PagamentosScreenState();
}

class _PagamentosScreenState extends ConsumerState<PagamentosScreen>
    with SingleTickerProviderStateMixin {
  static const List<FilterChipOption> _previsaoStatusOptions = [
    FilterChipOption(
      value: 'pendente',
      label: 'Pendentes',
      icon: Icons.schedule_rounded,
    ),
    FilterChipOption(
      value: 'realizada',
      label: 'Realizadas',
      icon: Icons.check_circle_outline_rounded,
    ),
  ];

  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  // Resumo & Catálogos auxiliares
  Map<String, dynamic>? _resumo;
  bool _isLoadingResumo = true;
  List<Map<String, dynamic>> _convenios = <Map<String, dynamic>>[];
  int? _selectedConvenioId;

  // Aba 1 — Pagamentos Realizados
  List<Map<String, dynamic>> _pagamentos = <Map<String, dynamic>>[];
  bool _isLoadingPagamentos = true;
  bool _pagamentosHasMore = false;
  String? _pagamentosNextCursor;
  String? _pagamentosError;
  String? _deletingPagamentoId;

  // Aba 2 — Previsões de Recebimento
  List<Map<String, dynamic>> _previsoes = <Map<String, dynamic>>[];
  bool _isLoadingPrevisoes = true;
  bool _previsoesHasMore = false;
  String? _previsoesNextCursor;
  String? _previsoesError;
  String? _filtroPrevisaoStatus; // null = todas, 'pendente', 'realizada'
  String? _updatingPrevisaoId;

  int _activeTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_handleTabChanged);
    _loadAuxiliaryConvenios();
    _reloadAll();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (_tabController.index != _activeTabIndex && mounted) {
      setState(() {
        _activeTabIndex = _tabController.index;
      });
    }
  }

  static String? _nonEmpty(dynamic raw) {
    if (raw == null) return null;
    final clean = raw.toString().trim();
    return clean.isEmpty ? null : clean;
  }

  Future<void> _loadAuxiliaryConvenios() async {
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true, pageSize: 200);
      final raw = res['results'];
      if (!mounted || raw is! List) return;
      setState(() {
        _convenios = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (_) {
      // Filtro opcional de convênio permanece resiliente se falhar
    }
  }

  Future<void> _reloadAll() async {
    await Future.wait<void>([
      _loadResumo(),
      _loadPagamentos(append: false),
      _loadPrevisoes(append: false),
    ]);
  }

  Future<void> _loadResumo() async {
    if (mounted) {
      setState(() => _isLoadingResumo = true);
    }
    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final data = await api.getPagamentosResumo(unidadeId: unidadeId);
      if (!mounted) return;
      setState(() {
        _resumo = data;
        _isLoadingResumo = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingResumo = false);
    }
  }

  Future<void> _loadPagamentos({required bool append}) async {
    if (append && (_isLoadingPagamentos || !_pagamentosHasMore)) return;

    setState(() {
      _isLoadingPagamentos = true;
      if (!append) {
        _pagamentosError = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final pageSize = ref.read(pageSizeProvider);
      final search = _searchController.text.trim();

      final res = await api.getPagamentos(
        cursor: append ? _pagamentosNextCursor : null,
        pageSize: pageSize,
        unidadeId: unidadeId,
        convenioId: _selectedConvenioId,
        search: search.isEmpty ? null : search,
      );

      final rawList = res['results'] as List? ?? const <dynamic>[];
      final parsed = rawList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = _nonEmpty(res['next_cursor']);

      if (!mounted) return;
      setState(() {
        _pagamentos = append ? <Map<String, dynamic>>[..._pagamentos, ...parsed] : parsed;
        _pagamentosNextCursor = nextCursor;
        _pagamentosHasMore = nextCursor != null;
        _isLoadingPagamentos = false;
        _pagamentosError = null;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar os pagamentos realizados.',
      );
      setState(() {
        _isLoadingPagamentos = false;
        _pagamentosError = msg;
      });
    }
  }

  Future<void> _loadPrevisoes({required bool append}) async {
    if (append && (_isLoadingPrevisoes || !_previsoesHasMore)) return;

    setState(() {
      _isLoadingPrevisoes = true;
      if (!append) {
        _previsoesError = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final pageSize = ref.read(pageSizeProvider);

      bool? realizadaParam;
      if (_filtroPrevisaoStatus == 'realizada') {
        realizadaParam = true;
      } else if (_filtroPrevisaoStatus == 'pendente') {
        realizadaParam = false;
      }

      final res = await api.getPrevisoesPagamento(
        cursor: append ? _previsoesNextCursor : null,
        pageSize: pageSize,
        unidadeId: unidadeId,
        realizada: realizadaParam,
      );

      final rawList = res['results'] as List? ?? const <dynamic>[];
      final parsed = rawList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = _nonEmpty(res['next_cursor']);

      if (!mounted) return;
      setState(() {
        _previsoes = append ? <Map<String, dynamic>>[..._previsoes, ...parsed] : parsed;
        _previsoesNextCursor = nextCursor;
        _previsoesHasMore = nextCursor != null;
        _isLoadingPrevisoes = false;
        _previsoesError = null;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar as previsões de recebimento.',
      );
      setState(() {
        _isLoadingPrevisoes = false;
        _previsoesError = msg;
      });
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        _loadPagamentos(append: false);
      }
    });
  }

  void _clearPagamentosFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _searchController.clear();
      _selectedConvenioId = null;
      _pagamentosNextCursor = null;
      _pagamentosHasMore = false;
    });
    _loadPagamentos(append: false);
  }

  Future<void> _openNovoPagamentoModal() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NovoPagamentoDialog(
        initialUnidadeId: ref.read(selectedUnidadeIdProvider),
      ),
    );
    if (created == true && mounted) {
      await Future.wait<void>([
        _loadResumo(),
        _loadPagamentos(append: false),
      ]);
    }
  }

  Future<void> _openNovaPrevisaoModal() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NovaPrevisaoDialog(
        initialUnidadeId: ref.read(selectedUnidadeIdProvider),
      ),
    );
    if (created == true && mounted) {
      await _loadPrevisoes(append: false);
    }
  }

  Future<void> _confirmDeletePagamento(Map<String, dynamic> item) async {
    final id = _nonEmpty(item['id']);
    if (id == null || _deletingPagamentoId != null) return;

    final contaLabel = _nonEmpty(item['conta_numero']) ?? 'selecionada';
    final valorFormatted = CurrencyFormatter.format(item['valor_pago']);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover Pagamento'),
        content: Text(
          'Deseja estornar o lançamento de $valorFormatted vinculado à conta $contaLabel? O saldo da conta médica será recalculado automaticamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Remover'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _deletingPagamentoId = id);
    try {
      final api = ref.read(apiClientProvider);
      await api.deletePagamento(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pagamento removido e saldo atualizado.')),
      );
      await Future.wait<void>([
        _loadResumo(),
        _loadPagamentos(append: false),
      ]);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Não foi possível remover o pagamento.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _deletingPagamentoId = null);
      }
    }
  }

  Future<void> _marcarPrevisaoRealizada(
    Map<String, dynamic> previsao, {
    required bool realizada,
  }) async {
    final id = _nonEmpty(previsao['id']);
    if (id == null || _updatingPrevisaoId != null) return;

    setState(() => _updatingPrevisaoId = id);
    try {
      final api = ref.read(apiClientProvider);
      await api.updatePrevisaoPagamento(id, <String, dynamic>{
        'realizada': realizada,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            realizada
                ? 'Previsão marcada como realizada com sucesso.'
                : 'Previsão reaberta como pendente.',
          ),
        ),
      );
      await _loadPrevisoes(append: false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Não foi possível atualizar a previsão de pagamento.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingPrevisaoId = null);
      }
    }
  }

  void _showPagamentoDetailsDialog(Map<String, dynamic> item) {
    final contaId = _nonEmpty(item['conta']);
    final contaNumero = _nonEmpty(item['conta_numero']) ?? '—';
    final contaGuia = _nonEmpty(item['conta_guia']);
    final unidadeNome = _nonEmpty(item['unidade_nome']) ?? '—';
    final convenioNome = _nonEmpty(item['convenio_nome']) ?? 'Particular / Sem convênio';
    final dataPag = DateFormatter.format(item['data_pagamento']);
    final valorPago = CurrencyFormatter.format(item['valor_pago']);
    final lote = _nonEmpty(item['referencia_lote']) ?? 'Não informado';
    final obs = _nonEmpty(item['observacao']) ?? 'Sem observações registradas.';
    final usuarioNome = _nonEmpty(item['usuario_nome']) ?? 'Sistema OPME';
    final criadoEm = DateFormatter.formatDateTime(item['criado_em']);

    showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.receipt_long_rounded, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Comprovante de Conciliação',
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacingMd),
                  decoration: BoxDecoration(
                    color: ctx.appColors.successContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                    border: Border.all(
                      color: ctx.appColors.success.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Valor Liquidado',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: ctx.appColors.onSuccessContainer,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        valorPago,
                        style: AppTypography.monetaryHero.copyWith(
                          color: ctx.appColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                _ModalInfoRow(
                  label: 'Conta / Guia',
                  value: contaGuia != null && contaGuia.isNotEmpty
                      ? '$contaNumero • Guia $contaGuia'
                      : contaNumero,
                  mono: true,
                ),
                _ModalInfoRow(label: 'Unidade', value: unidadeNome),
                _ModalInfoRow(label: 'Convênio', value: convenioNome),
                _ModalInfoRow(
                  label: 'Data do Pagamento',
                  value: dataPag.isEmpty ? '—' : dataPag,
                  mono: true,
                ),
                _ModalInfoRow(
                  label: 'Lote / Referência',
                  value: lote,
                  mono: true,
                ),
                _ModalInfoRow(label: 'Registrado por', value: usuarioNome),
                if (criadoEm.isNotEmpty)
                  _ModalInfoRow(
                    label: 'Criado em',
                    value: criadoEm,
                    mono: true,
                  ),
                const SizedBox(height: AppSpacingSm),
                Text(
                  'Observações',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacingSm + 2),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadiusSm),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Text(obs, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
          actions: [
            if (contaId != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  context.go('/contas/$contaId');
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('Abrir Conta Médica'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fechar'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final selectedUnidadeId = ref.watch(selectedUnidadeIdProvider);
    final canEdit = authState.podeEditar;

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _reloadAll();
      }
    });

    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next) {
        _loadPagamentos(append: false);
        _loadPrevisoes(append: false);
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _reloadAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacingLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeaderToolbar(
                context,
                canEdit: canEdit,
                selectedUnidadeId: selectedUnidadeId,
              ),
              const SizedBox(height: AppSpacingMd),
              FadeSlideIn(
                child: _buildKpiSection(context),
              ),
              const SizedBox(height: AppSpacingLg),
              FadeSlideIn(
                delay: const Duration(milliseconds: 60),
                child: _buildTabsCard(context, canEdit: canEdit),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderToolbar(
    BuildContext context, {
    required bool canEdit,
    required int? selectedUnidadeId,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isBusy = _isLoadingPagamentos || _isLoadingPrevisoes || _isLoadingResumo;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacingMd,
      runSpacing: AppSpacingSm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Conciliação de Pagamentos & Recebíveis',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (selectedUnidadeId != null) ...[
                  const SizedBox(width: AppSpacingSm),
                  StatusChip(
                    label: 'Unidade #$selectedUnidadeId',
                    backgroundColor: cs.primaryContainer,
                    textColor: cs.onPrimaryContainer,
                    icon: Icons.domain_rounded,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Registre repasses liquidados pelas operadoras e acompanhe previsões financeiras de contas OPME.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacingSm,
          runSpacing: AppSpacingSm,
          children: [
            OutlinedButton.icon(
              onPressed: isBusy ? null : _reloadAll,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Atualizar'),
            ),
            if (canEdit)
              FilledButton.icon(
                onPressed: _activeTabIndex == 0
                    ? _openNovoPagamentoModal
                    : _openNovaPrevisaoModal,
                icon: Icon(
                  _activeTabIndex == 0
                      ? Icons.add_card_rounded
                      : Icons.event_available_rounded,
                  size: 18,
                ),
                label: Text(
                  _activeTabIndex == 0 ? 'Novo Pagamento' : 'Nova Previsão',
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildKpiSection(BuildContext context) {
    if (_isLoadingResumo && _resumo == null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 920
              ? 3
              : (constraints.maxWidth >= 600 ? 2 : 1);
          const spacing = AppSpacingMd;
          final width = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: List.generate(
              3,
              (_) => SizedBox(
                width: width,
                child: const SkeletonCard(height: 132),
              ),
            ),
          );
        },
      );
    }

    final valorTotalDec = CurrencyFormatter.toDecimal(_resumo?['valor_total']);
    final rawTotalCount = _resumo?['total_pagamentos'];
    final totalPagamentos = rawTotalCount is int
        ? rawTotalCount
        : (int.tryParse(rawTotalCount?.toString() ?? '') ?? _pagamentos.length);

    final Decimal ticketMedioDec = totalPagamentos > 0
        ? (valorTotalDec / Decimal.fromInt(totalPagamentos))
            .toDecimal(scaleOnInfinitePrecision: 2)
        : Decimal.zero;

    final cards = <Widget>[
      AnimatedKpiCard(
        title: 'Total Recebido',
        numericValue: valorTotalDec.toDouble(),
        isCurrency: true,
        subtitle: 'Montante conciliado nas contas médicas',
        icon: Icons.payments_outlined,
        accentColor: context.appColors.success,
      ),
      AnimatedKpiCard(
        title: 'Quantidade',
        numericValue: totalPagamentos.toDouble(),
        isInteger: true,
        subtitle: 'Pagamentos registrados no escopo atual',
        icon: Icons.receipt_long_outlined,
        accentColor: context.colorScheme.primary,
      ),
      AnimatedKpiCard(
        title: 'Ticket Médio',
        numericValue: ticketMedioDec.toDouble(),
        isCurrency: true,
        badgeText: totalPagamentos > 0
            ? '${NumberFormatter.formatInteger(totalPagamentos)} lanç.'
            : null,
        subtitle: 'Valor médio por lote/repasse liquidado',
        icon: Icons.analytics_outlined,
        accentColor: context.colorScheme.secondary,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 920
            ? 3
            : (constraints.maxWidth >= 600 ? 2 : 1);
        const spacing = AppSpacingMd;
        final width = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards.map((c) => SizedBox(width: width, child: c)).toList(),
        );
      },
    );
  }

  Widget _buildTabsCard(BuildContext context, {required bool canEdit}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? cs.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadiusLg),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: TabBar(
            controller: _tabController,
            tabs: [
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_outline_rounded, size: 18),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Pagamentos Realizados',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_pagamentos.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _TabCountPill(count: _pagamentos.length),
                    ],
                  ],
                ),
              ),
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.event_note_outlined, size: 18),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Previsões de Recebimento',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_previsoes.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _TabCountPill(count: _previsoes.length),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacingMd),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          child: _activeTabIndex == 0
              ? KeyedSubtree(
                  key: const ValueKey<String>('tab_pagamentos_realizados'),
                  child: _buildPagamentosTab(context, canEdit: canEdit),
                )
              : KeyedSubtree(
                  key: const ValueKey<String>('tab_previsoes_recebimento'),
                  child: _buildPrevisoesTab(context, canEdit: canEdit),
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Aba 1: Pagamentos Realizados
  // ---------------------------------------------------------------------------

  Widget _buildPagamentosTab(BuildContext context, {required bool canEdit}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasActiveFilter =
        _searchController.text.trim().isNotEmpty || _selectedConvenioId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingMd),
            child: Wrap(
              spacing: AppSpacingMd,
              runSpacing: AppSpacingMd,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 260, maxWidth: 440),
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      labelText: 'Buscar conta, guia ou lote',
                      hintText: 'Ex.: LOTE-2026, nº da conta ou observação...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpar busca',
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged('');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
                if (_convenios.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 210, maxWidth: 290),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Convênio',
                        prefixIcon: Icon(Icons.handshake_outlined, size: 19),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: _selectedConvenioId,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('Todos os convênios'),
                            ),
                            ..._convenios.map((conv) {
                              final rawId = conv['id'];
                              final id = rawId is int
                                  ? rawId
                                  : int.tryParse(rawId?.toString() ?? '');
                              final nome =
                                  _nonEmpty(conv['nome']) ?? 'Convênio #$id';
                              return DropdownMenuItem<int?>(
                                value: id,
                                child: Text(
                                  nome,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            setState(() {
                              _selectedConvenioId = val;
                              _pagamentosNextCursor = null;
                              _pagamentosHasMore = false;
                            });
                            _loadPagamentos(append: false);
                          },
                        ),
                      ),
                    ),
                  ),
                if (hasActiveFilter)
                  TextButton.icon(
                    onPressed: _clearPagamentosFilters,
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                    label: const Text('Limpar filtros'),
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacingMd),
        if (_pagamentosError != null &&
            _pagamentos.isEmpty &&
            !_isLoadingPagamentos)
          _buildErrorCard(
            context,
            message: _pagamentosError!,
            onRetry: () => _loadPagamentos(append: false),
          )
        else
          PaginatedTable<Map<String, dynamic>>(
            minWidth: 860,
            isLoading: _isLoadingPagamentos,
            hasMore: _pagamentosHasMore,
            onLoadMore: () => _loadPagamentos(append: true),
            emptyMessage: 'Nenhum pagamento registrado para os filtros atuais',
            emptySubtitle:
                'Registre os repasses financeiros das operadoras para atualizar o saldo das contas médicas.',
            emptyAction: canEdit
                ? FilledButton.icon(
                    onPressed: _openNovoPagamentoModal,
                    icon: const Icon(Icons.add_card_rounded, size: 18),
                    label: const Text('Novo Pagamento'),
                  )
                : null,
            onRowTap: _showPagamentoDetailsDialog,
            columns: const [
              DataColumn(label: Text('Conta / Guia')),
              DataColumn(label: Text('Unidade')),
              DataColumn(label: Text('Convênio')),
              DataColumn(label: Text('Data Pagamento')),
              DataColumn(label: Text('Lote / Ref.')),
              DataColumn(label: Text('Valor Pago'), numeric: true),
              DataColumn(label: Text('Ações')),
            ],
            data: _pagamentos,
            rowBuilder: (item, _) {
              final id = _nonEmpty(item['id']) ?? '';
              final contaId = _nonEmpty(item['conta']);
              final contaNumero = _nonEmpty(item['conta_numero']) ?? '—';
              final contaGuia = _nonEmpty(item['conta_guia']);
              final unidadeNome = _nonEmpty(item['unidade_nome']) ?? '—';
              final convenioNome = _nonEmpty(item['convenio_nome']) ?? '—';
              final dataPag = DateFormatter.format(item['data_pagamento']);
              final lote = _nonEmpty(item['referencia_lote']);
              final valorFormatted =
                  CurrencyFormatter.format(item['valor_pago']);
              final isDeleting = _deletingPagamentoId == id;

              return DataRow(
                cells: [
                  DataCell(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contaNumero,
                          style: AppTypography.code.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.primary,
                          ),
                        ),
                        if (contaGuia != null && contaGuia.isNotEmpty)
                          Text(
                            'Guia $contaGuia',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  DataCell(
                    Text(
                      unidadeNome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DataCell(
                    Text(
                      convenioNome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DataCell(
                    Text(
                      dataPag.isEmpty ? '—' : dataPag,
                      style: AppTypography.code,
                    ),
                  ),
                  DataCell(
                    lote != null
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(AppRadiusSm),
                              border: Border.all(color: cs.outlineVariant),
                            ),
                            child: Text(
                              lote,
                              style: AppTypography.code.copyWith(fontSize: 11.5),
                            ),
                          )
                        : Text(
                            '—',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                  ),
                  DataCell(
                    Text(
                      valorFormatted,
                      style: AppTypography.monetary.copyWith(
                        color: context.appColors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Ver comprovante',
                          icon: const Icon(Icons.visibility_outlined, size: 19),
                          onPressed: () => _showPagamentoDetailsDialog(item),
                        ),
                        if (contaId != null)
                          IconButton(
                            tooltip: 'Abrir conta médica',
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 18,
                            ),
                            onPressed: () => context.go('/contas/$contaId'),
                          ),
                        if (canEdit)
                          IconButton(
                            tooltip: 'Remover lançamento',
                            icon: isDeleting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    Icons.delete_outline_rounded,
                                    size: 19,
                                    color: cs.error,
                                  ),
                            onPressed: isDeleting
                                ? null
                                : () => _confirmDeletePagamento(item),
                          ),
                      ],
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
  // Aba 2: Previsões de Recebimento
  // ---------------------------------------------------------------------------

  Widget _buildPrevisoesTab(BuildContext context, {required bool canEdit}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final today = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingMd),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacingMd,
              runSpacing: AppSpacingSm,
              children: [
                FilterChipGroup(
                  label: 'Status da Previsão',
                  multiSelect: false,
                  options: _previsaoStatusOptions,
                  selectedValues: _filtroPrevisaoStatus != null
                      ? <String>{_filtroPrevisaoStatus!}
                      : const <String>{},
                  onChanged: (_) {},
                  onSingleChanged: (val) {
                    setState(() {
                      _filtroPrevisaoStatus = val;
                      _previsoesNextCursor = null;
                      _previsoesHasMore = false;
                    });
                    _loadPrevisoes(append: false);
                  },
                ),
                if (canEdit)
                  OutlinedButton.icon(
                    onPressed: _openNovaPrevisaoModal,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Agendar Previsão'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacingMd),
        if (_previsoesError != null &&
            _previsoes.isEmpty &&
            !_isLoadingPrevisoes)
          _buildErrorCard(
            context,
            message: _previsoesError!,
            onRetry: () => _loadPrevisoes(append: false),
          )
        else
          PaginatedTable<Map<String, dynamic>>(
            minWidth: 860,
            isLoading: _isLoadingPrevisoes,
            hasMore: _previsoesHasMore,
            onLoadMore: () => _loadPrevisoes(append: true),
            emptyMessage: 'Nenhuma previsão de recebimento encontrada',
            emptySubtitle:
                'Cadastre previsões acordadas com convênios para projetar o fluxo de caixa hospitalar.',
            emptyAction: canEdit
                ? FilledButton.icon(
                    onPressed: _openNovaPrevisaoModal,
                    icon: const Icon(Icons.event_available_rounded, size: 18),
                    label: const Text('Nova Previsão'),
                  )
                : null,
            columns: const [
              DataColumn(label: Text('Conta / Guia')),
              DataColumn(label: Text('Unidade / Convênio')),
              DataColumn(label: Text('Data Prevista')),
              DataColumn(label: Text('Descrição')),
              DataColumn(label: Text('Valor Previsto'), numeric: true),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Ações')),
            ],
            data: _previsoes,
            rowBuilder: (item, _) {
              final id = _nonEmpty(item['id']) ?? '';
              final contaId = _nonEmpty(item['conta']);
              final contaNumero = _nonEmpty(item['conta_numero']) ?? '—';
              final contaGuia = _nonEmpty(item['conta_guia']);
              final unidadeNome = _nonEmpty(item['unidade_nome']) ?? '—';
              final convenioNome = _nonEmpty(item['convenio_nome']) ?? '—';
              final dataPrevDate =
                  DateFormatter.parse(item['data_prevista']?.toString());
              final dataPrevStr = DateFormatter.format(dataPrevDate);
              final descricao =
                  _nonEmpty(item['descricao']) ?? 'Repasse previsto';
              final valorFormatted =
                  CurrencyFormatter.format(item['valor_previsto']);
              final realizada = item['realizada'] == true;
              final isOverdue = !realizada &&
                  dataPrevDate != null &&
                  dataPrevDate.isBefore(today);
              final isUpdating = _updatingPrevisaoId == id;

              return DataRow(
                cells: [
                  DataCell(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contaNumero,
                          style: AppTypography.code.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.primary,
                          ),
                        ),
                        if (contaGuia != null && contaGuia.isNotEmpty)
                          Text(
                            'Guia $contaGuia',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  DataCell(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          unidadeNome,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          convenioNome,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  DataCell(
                    Text(
                      dataPrevStr.isEmpty ? '—' : dataPrevStr,
                      style: AppTypography.code.copyWith(
                        color: isOverdue ? cs.error : cs.onSurface,
                        fontWeight:
                            isOverdue ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                  DataCell(
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(
                        descricao,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      valorFormatted,
                      style: AppTypography.monetary.copyWith(
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  DataCell(
                    realizada
                        ? StatusPulseBadge(
                            label: 'Realizada',
                            color: context.appColors.success,
                            icon: Icons.verified_rounded,
                          )
                        : StatusPulseBadge(
                            label: isOverdue ? 'Em Atraso' : 'Pendente',
                            color: isOverdue
                                ? cs.error
                                : context.appColors.warning,
                            pulse: isOverdue,
                            icon: isOverdue
                                ? Icons.warning_amber_rounded
                                : Icons.schedule_rounded,
                          ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (canEdit && !realizada)
                          TextButton.icon(
                            onPressed: isUpdating
                                ? null
                                : () => _marcarPrevisaoRealizada(
                                      item,
                                      realizada: true,
                                    ),
                            icon: isUpdating
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    Icons.check_circle_outline_rounded,
                                    size: 17,
                                    color: context.appColors.success,
                                  ),
                            label: Text(
                              'Realizar',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: context.appColors.success,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        else if (canEdit && realizada)
                          IconButton(
                            tooltip: 'Reabrir previsão como pendente',
                            onPressed: isUpdating
                                ? null
                                : () => _marcarPrevisaoRealizada(
                                      item,
                                      realizada: false,
                                    ),
                            icon: isUpdating
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.undo_rounded, size: 18),
                          ),
                        if (contaId != null)
                          IconButton(
                            tooltip: 'Abrir conta médica',
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 18,
                            ),
                            onPressed: () => context.go('/contas/$contaId'),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _buildErrorCard(
    BuildContext context, {
    required String message,
    required VoidCallback onRetry,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 36, color: cs.error),
            const SizedBox(height: AppSpacingSm),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacingMd),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Modal: Novo Pagamento (com Seletor/Busca Real de ContaMedica via getContas)
// =============================================================================

class _NovoPagamentoDialog extends ConsumerStatefulWidget {
  final int? initialUnidadeId;

  const _NovoPagamentoDialog({this.initialUnidadeId});

  @override
  ConsumerState<_NovoPagamentoDialog> createState() =>
      _NovoPagamentoDialogState();
}

class _NovoPagamentoDialogState extends ConsumerState<_NovoPagamentoDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _valorController = TextEditingController();
  final TextEditingController _loteController = TextEditingController();
  final TextEditingController _obsController = TextEditingController();

  Map<String, dynamic>? _selectedConta;
  DateTime _dataPagamento = DateTime.now();
  bool _isSaving = false;
  String? _contaError;

  @override
  void dispose() {
    _valorController.dispose();
    _loteController.dispose();
    _obsController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dataPagamento,
      firstDate: DateTime(2018),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'Data do pagamento efetivo',
    );
    if (picked != null && mounted) {
      setState(() => _dataPagamento = picked);
    }
  }

  void _onContaSelected(Map<String, dynamic>? conta) {
    setState(() {
      _selectedConta = conta;
      _contaError = null;
      if (conta != null && _valorController.text.trim().isEmpty) {
        final saldoDec = CurrencyFormatter.toDecimal(conta['saldo']);
        if (saldoDec > Decimal.zero) {
          _valorController.text = CurrencyFormatter.formatForInput(saldoDec);
        }
      }
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;

    final contaId = _selectedConta?['id']?.toString().trim() ?? '';
    if (contaId.isEmpty) {
      setState(() {
        _contaError = 'Selecione uma conta médica válida para conciliar.';
      });
    }

    if (!(_formKey.currentState?.validate() ?? false) || contaId.isEmpty) {
      return;
    }

    final valorDec = CurrencyFormatter.parse(_valorController.text);
    if (valorDec <= Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe um valor pago maior que zero.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final api = ref.read(apiClientProvider);
      await api.createPagamento(<String, dynamic>{
        'conta': contaId,
        'data_pagamento': DateFormatter.formatForApi(_dataPagamento),
        'valor_pago': valorDec.toStringAsFixed(2),
        'referencia_lote': _loteController.text.trim(),
        'observacao': _obsController.text.trim(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pagamento registrado e conciliado com sucesso!'),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Não foi possível registrar o pagamento.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.add_card_rounded, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Registrar Novo Pagamento',
              style: theme.textTheme.titleLarge,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ContaMedicaSelectorField(
                  unidadeId: widget.initialUnidadeId,
                  selectedConta: _selectedConta,
                  errorText: _contaError,
                  enabled: !_isSaving,
                  onSelected: _onContaSelected,
                ),
                const SizedBox(height: AppSpacingMd),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final twoCols = constraints.maxWidth >= 440;
                    final fieldWidth = twoCols
                        ? (constraints.maxWidth - AppSpacingMd) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: AppSpacingMd,
                      runSpacing: AppSpacingMd,
                      children: [
                        SizedBox(
                          width: fieldWidth,
                          child: InkWell(
                            onTap: _isSaving ? null : _pickDate,
                            borderRadius: BorderRadius.circular(AppRadiusMd),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Data do Pagamento *',
                                prefixIcon:
                                    Icon(Icons.calendar_today_rounded, size: 18),
                              ),
                              child: Text(
                                DateFormatter.format(_dataPagamento),
                                style: AppTypography.code,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _valorController,
                            enabled: !_isSaving,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: AppTypography.monetary,
                            decoration: const InputDecoration(
                              labelText: 'Valor Pago *',
                              prefixText: 'R\$ ',
                              hintText: '0,00',
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Informe o valor pago.';
                              }
                              if (CurrencyFormatter.parse(val) <= Decimal.zero) {
                                return 'Deve ser maior que zero.';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _loteController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Lote / Referência Bancária',
                    hintText: 'Ex.: LOTE-TISS-2026-08',
                    prefixIcon: Icon(Icons.tag_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _obsController,
                  enabled: !_isSaving,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Observação Financeira',
                    hintText:
                        'Demonstrativo de pagamento, protocolo da operadora ou observações...',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _submit,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(_isSaving ? 'Salvando...' : 'Confirmar Pagamento'),
        ),
      ],
    );
  }
}

// =============================================================================
// Modal: Nova Previsão de Recebimento
// =============================================================================

class _NovaPrevisaoDialog extends ConsumerStatefulWidget {
  final int? initialUnidadeId;

  const _NovaPrevisaoDialog({this.initialUnidadeId});

  @override
  ConsumerState<_NovaPrevisaoDialog> createState() =>
      _NovaPrevisaoDialogState();
}

class _NovaPrevisaoDialogState extends ConsumerState<_NovaPrevisaoDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _valorController = TextEditingController();
  final TextEditingController _descricaoController = TextEditingController();

  Map<String, dynamic>? _selectedConta;
  DateTime _dataPrevista = DateTime.now().add(const Duration(days: 30));
  bool _isSaving = false;
  String? _contaError;

  @override
  void dispose() {
    _valorController.dispose();
    _descricaoController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dataPrevista,
      firstDate: DateTime(2018),
      lastDate: DateTime(now.year + 5, 12, 31),
      helpText: 'Data prevista para recebimento',
    );
    if (picked != null && mounted) {
      setState(() => _dataPrevista = picked);
    }
  }

  void _onContaSelected(Map<String, dynamic>? conta) {
    setState(() {
      _selectedConta = conta;
      _contaError = null;
      if (conta != null && _valorController.text.trim().isEmpty) {
        final saldoDec = CurrencyFormatter.toDecimal(conta['saldo']);
        if (saldoDec > Decimal.zero) {
          _valorController.text = CurrencyFormatter.formatForInput(saldoDec);
        }
      }
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;

    final contaId = _selectedConta?['id']?.toString().trim() ?? '';
    if (contaId.isEmpty) {
      setState(() {
        _contaError = 'Selecione uma conta médica para vincular a previsão.';
      });
    }

    if (!(_formKey.currentState?.validate() ?? false) || contaId.isEmpty) {
      return;
    }

    final valorDec = CurrencyFormatter.parse(_valorController.text);
    if (valorDec <= Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe um valor previsto maior que zero.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final api = ref.read(apiClientProvider);
      await api.createPrevisaoPagamento(<String, dynamic>{
        'conta': contaId,
        'data_prevista': DateFormatter.formatForApi(_dataPrevista),
        'valor_previsto': valorDec.toStringAsFixed(2),
        'descricao': _descricaoController.text.trim(),
        'realizada': false,
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Previsão de recebimento agendada com sucesso!'),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Não foi possível criar a previsão de pagamento.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.event_available_rounded, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Nova Previsão de Recebimento',
              style: theme.textTheme.titleLarge,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ContaMedicaSelectorField(
                  unidadeId: widget.initialUnidadeId,
                  selectedConta: _selectedConta,
                  errorText: _contaError,
                  enabled: !_isSaving,
                  onSelected: _onContaSelected,
                ),
                const SizedBox(height: AppSpacingMd),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final twoCols = constraints.maxWidth >= 440;
                    final fieldWidth = twoCols
                        ? (constraints.maxWidth - AppSpacingMd) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: AppSpacingMd,
                      runSpacing: AppSpacingMd,
                      children: [
                        SizedBox(
                          width: fieldWidth,
                          child: InkWell(
                            onTap: _isSaving ? null : _pickDate,
                            borderRadius: BorderRadius.circular(AppRadiusMd),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Data Prevista *',
                                prefixIcon:
                                    Icon(Icons.event_outlined, size: 18),
                              ),
                              child: Text(
                                DateFormatter.format(_dataPrevista),
                                style: AppTypography.code,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _valorController,
                            enabled: !_isSaving,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: AppTypography.monetary,
                            decoration: const InputDecoration(
                              labelText: 'Valor Previsto *',
                              prefixText: 'R\$ ',
                              hintText: '0,00',
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Informe o valor previsto.';
                              }
                              if (CurrencyFormatter.parse(val) <= Decimal.zero) {
                                return 'Deve ser maior que zero.';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _descricaoController,
                  enabled: !_isSaving,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Descrição / Acordo Operadora',
                    hintText:
                        'Ex.: Previsão de pagamento 1ª quinzena ou retorno de recurso...',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _submit,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(_isSaving ? 'Salvando...' : 'Salvar Previsão'),
        ),
      ],
    );
  }
}

// =============================================================================
// Seletor Reutilizável de ContaMedica conectado à API real (`getContas`)
// =============================================================================

class _ContaMedicaSelectorField extends ConsumerStatefulWidget {
  final int? unidadeId;
  final Map<String, dynamic>? selectedConta;
  final String? errorText;
  final bool enabled;
  final ValueChanged<Map<String, dynamic>?> onSelected;

  const _ContaMedicaSelectorField({
    required this.unidadeId,
    required this.selectedConta,
    required this.errorText,
    required this.enabled,
    required this.onSelected,
  });

  @override
  ConsumerState<_ContaMedicaSelectorField> createState() =>
      _ContaMedicaSelectorFieldState();
}

class _ContaMedicaSelectorFieldState
    extends ConsumerState<_ContaMedicaSelectorField> {
  final TextEditingController _queryController = TextEditingController();
  Timer? _debounce;

  List<Map<String, dynamic>> _contas = <Map<String, dynamic>>[];
  bool _isLoading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _fetchContas();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _fetchContas([String? query]) async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final cleanQuery = query?.trim();
      final res = await api.getContas(
        unidadeId: widget.unidadeId,
        search: (cleanQuery != null && cleanQuery.isNotEmpty) ? cleanQuery : null,
        pageSize: 25,
      );
      final raw = res['results'] as List? ?? const <dynamic>[];
      if (!mounted) return;
      setState(() {
        _contas = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Falha ao consultar contas médicas.',
        );
      });
    }
  }

  void _onQueryChanged(String val) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _fetchContas(val);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = widget.selectedConta;

    if (selected != null) {
      final numero = selected['numero_conta']?.toString() ?? '—';
      final guia = selected['numero_guia']?.toString() ?? '';
      final unidade = selected['unidade_nome']?.toString() ?? '';
      final convenio = selected['convenio_nome']?.toString() ?? 'Sem convênio';
      final saldo = CurrencyFormatter.format(selected['saldo']);

      return Container(
        padding: const EdgeInsets.all(AppSpacingMd),
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(AppRadiusMd),
          border: Border.all(color: cs.primary),
        ),
        child: Row(
          children: [
            Icon(Icons.verified_outlined, color: cs.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guia.isNotEmpty
                        ? 'Conta $numero • Guia $guia'
                        : 'Conta $numero',
                    style: AppTypography.code.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$unidade • $convenio • Saldo: $saldo',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.enabled)
              TextButton.icon(
                onPressed: () => widget.onSelected(null),
                icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                label: const Text('Trocar'),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _queryController,
          enabled: widget.enabled,
          onChanged: _onQueryChanged,
          decoration: InputDecoration(
            labelText: 'Selecionar Conta Médica *',
            hintText: 'Digite nº da conta, guia ou referência do paciente...',
            prefixIcon: const Icon(Icons.manage_search_rounded, size: 20),
            errorText: widget.errorText,
            suffixIcon: _queryController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _queryController.clear();
                      _onQueryChanged('');
                    },
                  )
                : null,
          ),
        ),
        const SizedBox(height: AppSpacingSm),
        Container(
          constraints: const BoxConstraints(maxHeight: 200),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadiusMd),
            border: Border.all(
              color: widget.errorText != null ? cs.error : cs.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: _isLoading
              ? const Padding(
                  padding: EdgeInsets.all(AppSpacingLg),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              : _loadError != null
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacingMd),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: cs.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _loadError!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.error,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                _fetchContas(_queryController.text),
                            child: const Text('Repetir'),
                          ),
                        ],
                      ),
                    )
                  : _contas.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(AppSpacingMd),
                          child: Text(
                            'Nenhuma conta médica encontrada para esta busca.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: _contas.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: cs.outlineVariant,
                          ),
                          itemBuilder: (context, idx) {
                            final c = _contas[idx];
                            final numero = c['numero_conta']?.toString() ?? '—';
                            final guia = c['numero_guia']?.toString() ?? '';
                            final unidade =
                                c['unidade_nome']?.toString() ?? '—';
                            final convenio = c['convenio_nome']?.toString() ??
                                'Sem convênio';
                            final valorAp = CurrencyFormatter.format(
                              c['valor_apresentado'],
                            );
                            final saldo = CurrencyFormatter.format(c['saldo']);

                            return ListTile(
                              dense: true,
                              enabled: widget.enabled,
                              onTap: () => widget.onSelected(c),
                              title: Text(
                                guia.isNotEmpty
                                    ? 'Conta $numero • Guia $guia'
                                    : 'Conta $numero',
                                style: AppTypography.code.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '$unidade • $convenio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'Saldo: $saldo',
                                    style: AppTypography.monetarySmall.copyWith(
                                      color: cs.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Apres.: $valorAp',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

class _TabCountPill extends StatelessWidget {
  final int count;

  const _TabCountPill({required this.count});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadiusFull),
      ),
      child: Text(
        NumberFormatter.formatInteger(count),
        style: AppTypography.monetarySmall.copyWith(
          color: cs.primary,
          fontWeight: FontWeight.w700,
          fontSize: 11,
        ),
      ),
    );
  }
}

class _ModalInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;

  const _ModalInfoRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? AppTypography.code.copyWith(color: cs.onSurface)
                  : theme.textTheme.bodyMedium?.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
